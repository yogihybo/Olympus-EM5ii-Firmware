# Boot recovery gate — full trace (stage-1 trigger decoded)

Goal (from the RebootFlag investigation): validate the recovery process — what
actually triggers the bootloader's firmware-update path at power-on.

**Answer: a hardware trigger read by the bootloader itself, before any main
firmware runs. There is no software RebootFlag.** The `[firmup]RebootFlag = 0x`
string (0x40044DE3) is dead — no code references it. The real "flag" is the
power/key hardware block state sampled at power-on.

## The gate (stage 1, fully decoded)

Image: `firmware/em5ii_bootloader.bin`. ISA per `om-emu/emu/fwmap/isa.mjs` and
`om-emu/emu/src/core/interp.mjs` (MN103/AM33-family core).

```
0x400021F3  FC A8 18 06 B3 A1    d0 = ld8(0xA1B30618)   ; LDABS, byte load
0x400021F9  FC A9 19 06 B3 A1    d1 = ld8(0xA1B30619)
0x400021FF  A0 00                CMP d0, #0             ; op 0xA0: src=dst=0 → CMPI_D
0x40002201  C8 05                BCC cond8 (+5) → 0x40002206   ; cond8 = Z (d0 == 0)
0x40002203  DF F0 2C             ret                    ; d0 != 0 → normal boot
```

Condition codes (`ccEval`, src/core/cpu.mjs): 0 lt, 1 !lt&&!z, 2 !lt, 3 lt||z,
4 C, 5 !C&&!z, 6 !C, 7 C||z, **8 Z**, **9 !Z**, 10 !V, 11 V, 12 !N, 13 N.

So recovery evaluation is entered **only when byte[0xA1B30618] == 0**;
otherwise the function returns and the camera boots normally.

## The cause-code cascade (on the recovery path)

d1 = byte[0xA1B30619] is then compared against constants, selecting sub-paths:

```
0x40002206  11                  EXTB d1 (sign-extend byte)
0x40002207  A5 00               CMP d1, #0
0x40002209  C9 71               BCC cond9 (!Z) → 0x4000227A
0x40002210  A5 42               CMP d1, #0x42
0x40002212  C6 78               BCC cond6 (!C) → 0x4000228A   ; error/status path
0x40002215  ...                 a0 = 0x60003F64; call 0x4004EFC0 (service)
0x4000227A  A5 00               CMP d1, #0        (further checks)
0x40002288  C4 1F               BCC cond4 (C)  → 0x400022A7
0x400022A7  ...  FC C1 64 3F 00 60 (add32 0x60003F64) ...
0x400022B5  DD ...              call 0x40033297   ; = sd_mount driver ('sd_mount.c')
```

- 0x4000228A path: writes/reads RAM scratchpad 0x60003F64, two calls to
  0x4004EFC0, then ret — a status/error report path.
- 0x400022A7 path: proceeds into **sd_mount (0x40033297)** — the SD card is
  mounted, then the firmup module takes over.

## firmup module (the actual updater)

Region 0x40035800–0x40035E00, live string refs:

| Address | String |
|---|---|
| 0x40035942 | `[firmup]Un Mount Err:` |
| 0x40035968 | `[firmup]Mount Err:` |
| 0x400359C4 | `[firmup]ld_img_st` |
| 0x400359E2 | `[firmup]...read file_size =` |
| 0x40035AB0 | `[firmup] Time` |
| 0x40035AF9 | (code) loads **`DCOLYMP`** (string @ 0x40044DFB, 8-byte fixed field) |
| 0x40035DF3 | `[firmup]...FIRMUP_CARD_USR_ERROR` |

Flow: mount SD → open `DCOLYMP` folder → read update file → log size → flash.
`UPDATE` string @ 0x40044DBD; `sd_mount` driver refs 0x40032E4D–0x40033562.

## The 0xA1B306xx block = power/key block

- Boot driver cluster at 0x4003E0C9+ accesses block offsets 0x5FC, 0x600,
  0x604, 0x608, 0x60C, 0x610, 0x614 (and more); the gate reads 0x618/0x619.
- Debug strings in BOTH images name this block's registers:
  `poweron factor` (0x400469AB), `powerof factor` (0x400469BA),
  `PKEY0`–`PKEY4` (0x400469D0–0x400469E8). Dead in the boot image (dumper not
  linked), **live in the main firmware**: dumper at 0x600805A6 (`poweron
  factor`), 0x60080625 (`PKEY0`); the PKEY helper (0x600800D0) reads key state
  from **0x98E00054**.
- Main firmware has **zero** references to 0xA1B306xx (dword + fc-d scan):
  the boot window is boot-only; the same physical block appears at 0x98E000xx
  once the main firmware runs.

## Conclusions

1. The recovery trigger is **hardware state sampled by the bootloader at
   power-on** — consistent with the documented "hold OK while powering on"
   procedure (encode/README.md). The main firmware is not involved; that is
   why recovery survives a bricked main image.
2. Gate condition: `byte[0xA1B30618] == 0` → recovery evaluation; else normal
   boot. Cause byte `0xA1B30619` is compared against `0` and `0x42` (and
   signed/unsigned flag states) to select between the SD-recovery path
   (sd_mount → DCOLYMP → firmup) and an error/status path.
3. `[firmup]RebootFlag = 0x` is a dead debug remnant of the same `[firmup]`
   log family — there is no software flag to validate.

## Remaining open item

The exact bit/field meaning of 0xA1B30618/0xA1B30619 (which PKEY is OK, and
whether 0x42 is a key-scan pattern or a poweron-factor code). Next step: map
the main-firmware key scan (0x98E00054 bits → key IDs, via the button-function
DB tables) onto the block, or find the boot block's register documentation in
the SoC family refs. Until then the gate's expected values (0 and 0x42) are
known exactly, but the physical key ↔ bit mapping is inferred, not proven.

## Part 2 — key register trace (last sub-item)

**Main-fw key register: `0x98E00054`, SCPU window, 32-bit, one bit per key.**
All four references in the main image:
- `0x60080088` / `0x600800B8` — SCPU write-helper pattern: store reg, `MOV d0, 0x20041001`
  (the commit trigger, per om-emu docs/hle-gaps/4.7.md: writes commit via `+0xf4` + poll), CMP/BCC poll.
- `0x600800D2` — PKEY dumper helper: `d1 = ld32[0x98E00054]`.
- `0x6019879A` — `a0 = ld32[0x98E00054]` then bit-test chains: bit 0
  (`MOVI d1,#1; AND d1,d0; CMP d1,#1; BCC`), bit 2 (`ANDI d1,#4; CMP d1,#4; BCC`),
  bit 31 (`MOV d0,#0x80000000; AND; CMP; BCC`). Composite condition checks, not the
  full bit→keycode map (no `0x0200xxxx` keycodes in `0x60198780–0x60198C00`).

**ISA idioms decoded (om-emu src/core/interp.mjs is the authority):**
- `0xF2` p: AND/OR/XOR/NOT (p>>4 = 0/1/2/3), SHIFTR (9/10/11)
- `0xF8` p 0xe0–e3 = ANDI_D, e4–e7 = ORI_D, ec–ef = BTSTI; e8–eb = BCC cond 10–13
- `0x80–0xBF`: CMP family (src==dst → immediate form); `0xC0–0xC9`: BCC cond 0–9
- ccEval: 8 = Z, 9 = !Z, 4 = C, 6 = !C, 1 = !lt&&!z, 0 = lt …

**Key event codes** (hle-gaps 4.1): `0x0200xxxx` press / `0x0201xxxx` release;
S1 = `0x02000100`, REC = `0x0200120a`.

**Boot-gate bytes are NOT the runtime key register.** The gate reads `0xA1B30618/19`
(boot-only window; main fw has zero refs to `0xA1B306xx`). The runtime key register is
`0x98E00054`. The gate's expected values (0x00 / 0x42) therefore describe boot power-block
registers — `poweron factor` / `powerof factor` / latched PKEY states — not the runtime
scan register's bit layout.

**Still open:** (1) which bit = OK — needs the module mapping key-register bits →
keycodes `0x0200xxxx` (elsewhere than 0x601987xx; likely a key-scan task) plus the
keycode→name DB; (2) whether boot `0xA1B30619 == 0x42` is a key pattern (bits 1+6) or
a poweron-factor cause code. om-emu docs/hle-gaps/4.7.md documents the SCPU window
register-by-register — first place to check for the `+0x54` bit map.
