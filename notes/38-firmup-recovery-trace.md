# 38 — `firmup` built-in recovery/update subsystem + boot recovery gate, traced in the bootloader dump

Date: 2026-12-11 · Status: **static finding only; nothing run on the camera** · Follows notes/36
(`flash p dump` route), notes/37 (dump path verified in om-emu — peer worktree), notes/17
(`flash` banned in U_SHELL), notes/11 (partitions), notes/34 §13 (H2/H3 recovery questions)

> **Merge note (2026-12-11):** this note merges two parallel traces that were both
> committed as `notes/38` on 2026-12-11: the `firmup` subsystem trace (this file) and
> `38-boot-recovery-gate-trace.md` (the stage-1 trigger decode, now the "Stage-1 recovery
> gate" and "Key register trace" sections below). The gate decode answers the firmup
> note's Trace 1 open question: the trigger is hardware state sampled by the bootloader,
> and the `[firmup]RebootFlag` string is dead. Open items are consolidated at the end.

## Source artifact

An initial on-device bootloader dump (produced on the peer's `flash p dump` track, 192 × 2 KiB
NAND main-area pages = 393,216 B) was handed to this thread for offline analysis. Two local,
gitignored copies under `firmware/` (never committed — firmware blob rule):

- `firmware/em5ii_bootloader.byteswap.bin` — the dump **with a 16-bit within-word byte-swap
  applied** (see below).
- `firmware/em5ii_bootloader.byteswap.asm` — full `mn10300-elf-objdump` disassembly at the
  recovered load VMA (280,511 lines).

### Reassembly byte-order bug (fix upstream in the parser)

The raw reassembly from `flash p dump` has every 16-bit word byte-swapped: `flash p dump` prints
`%04X` 16-bit words and the parser packed them in the opposite byte order. As delivered, strings are
gibberish (`OBTO`, `sifelf`) and the reset vector decodes to nonsense (`ret` inside the vector).
Swapping the two bytes of every 16-bit word yields the true image: clean `BOOT` tag, readable
symbols (`imgpro`, `recipe`, `dosfat.c`), and a sane reset vector. **The parser should swap each
word on pack**; then no post-processing is needed.

Reproduce the swap:
```sh
py -c "import sys;b=open(sys.argv[1],'rb').read();sw=bytearray(len(b));sw[0::2]=b[1::2];sw[1::2]=b[0::2];open(sys.argv[2],'wb').write(sw)" IN.bin OUT.bin
```

## Identity and layout (corrected image)

- **393,216 B = 192 × 2048** — exactly the predicted `flash p dump` geometry (main area only, spare
  stripped). Confirms the read-path address math end-to-end on real hardware.
- **Load VMA = `0x60010000`** (recovered from the dump's own pointers: 90/105 `firmup` strings
  resolve to exact 32-bit pointers at `addr = 0x60010000 + fileoffset`).
- Reset vector at file 0: `mov 0x47001010,a0 ; jmp (a0)`, followed by clock/MMIO register init.
- Footer at file `0x5ffe0`: literal `BOOT` tag + body id `0x1180` (E-M5 II) + `0x6003xxxx` pointers.
- Content regions (58% content, 42% erased `0xFF`), on NAND page/block boundaries:

  | file range | size | role |
  |---|---:|---|
  | `0x00000–0x00c43` | 3.1 KB | boot stage 1 (reset vector + HW init) |
  | `0x01000–0x0520f` | 16.9 KB | boot stage 2 (structured code; AM33 `call …,[regs],frame`) |
  | `0x20000–0x53a12` | 206 KB | main boot payload — code + FAT driver + `firmup` + `[FLASH]`/BML + string tables |
  | `0x5ffe0–0x5ffff` | 32 B | footer / `BOOT` signature |

- Program scale: 4,646 `call`/`calls`, 1,801 returns, 827 `jmp`. Internal branch targets resolve
  cleanly, independently confirming correct byte order.
- Contains a **FAT filesystem driver** (`dosfat.c`, `FAT12/16/32`, `S_MEDIA%02d`) — the bootloader
  can read the SD card.

## The `firmup` subsystem (built-in card updater / recovery)

Debug strings at file `0x44c00–0x453d0` (VMA `0x60054c00–0x600553d0`) describe a complete
firmware-update subsystem, tagged `[firmup]`. Dispatcher code at `0x600458xx–0x60046180`.

- **Flow:** `file_mount` → open **`DCOLYMP`** (SD dir; matches the stock
  `..._from_SD_card_DCOLYMP.BIN`) → `...Binary file Hakken !!!!!` (発見 = found) → `read file_size`
  → `ld_img_st` → checksum (`usr_checksum_error`) → write → reboot
  (`REBOOT SYSTEM UPDATE` / `REBOOT USER UPDATE`, `RebootFlag = 0x…`) → `UPDATE SUCCESS` /
  `UPDATE FAIL` / `UPDATE OPERATION WAS NOT PERFORMED`.
- **Two top modes:** `TYPE_FIRMUP_SYS` (system; has `FIRMUP_SYS_REFORMAT_ERROR`) vs
  `TYPE_FIRMUP_USR` (user). Many component types follow: `LENS, STB, LANG, SOUND, C3D, PIC, GPS,
  PSES, GPSMOD, DATE, CHECK, USBUP`.
- **Two phases:** a search/validate phase (`…USR Gets`, `OSD Gets`, …) and a write phase
  (`TYPE_FIRMUP_WRITE_{FLASH,USR,OSD,PIC,LENS,…}`, `write_flash_error`).
- Log helpers: `0x6004e197` = log(str), `0x6004e1e9` = log(fmt,arg).

Key VMAs:

| symbol | VMA | note |
|---|---|---|
| firmup-top (called from boot) | `0x60045d18` | jump-table dispatch, index 0–18 |
| boot orchestrator (caller) | `0x60050960` | calls firmup-top at `0x6005099f` **unconditionally** |
| read-and-log helper | `0x6004ef0b` | reads MMIO `(0x8050)` + buffer, returns dispatch value |
| mount/DCOLYMP worker | `~0x600458xx` | `DCOLYMP` ptr loaded at `0x60045af9` |
| flash access guard A | `0x60047bc9` | top-nibble window check |
| flash access guard B / fmem exchange | `0x60048bf9` | range checks + canonicalization |

## Trace 1 — Trigger: is the card checked independently of main firmware?

**Resolved by the stage-1 gate decode below: the trigger is hardware state sampled by the
bootloader at power-on; there is no software RebootFlag.** (Original finding kept for the record.)

- firmup-top (`0x60045d18`) is called **unconditionally** from the boot orchestrator — no flag test
  precedes `call 0x60045d18` at `0x6005099f`. So *entering* the update subsystem does not depend on
  a flag.
- firmup-top is a `jmp (a0)` jump table (index 0–18) over update actions. The index comes from
  `0x6004ef0b`, which reads a **hardware/status register `(0x8050)`** plus stack buffers — not an
  obvious main-firmware-only RAM flag. SYSTEM vs USER is tied to the logged `RebootFlag`.
- The `[firmup]RebootFlag = 0x` string (0x40044DE3) is **dead — no code references it** (gate
  trace, below). The real "flag" is the power/key hardware block state sampled at power-on.

## Trace 2 — Flash Access Guard: allowed write ranges

**Decoded.** The guard is an address-window validator + SDRAM→flashrom translator.

- Guard A (`0x60047bc9`): masks the target with `0xF0000000` and accepts only the flashrom window
  family — high nibble `0x4`, `0x5`, `0x8`, `0x9` (`0x40000000 / 0x50000000 / 0x80000000 /
  0x90000000`, mirror views of flash). Others fall through to a translation table / are rejected
  (`[fmem]can't exchange sdram --> flashrom address.`).
- Guard B (`0x60048bf9`): canonicalizes any accepted address to the base window
  `addr = (addr & 0x3FFFFFFF) | 0x40000000` — the same `0x80000000→0x40000000` normalization the
  read path uses — with tiered partition bounds at `0x41000000`, `0x60000000`, `0x80000000`
  (first 16 MB region = `0x40000000–0x41000000`).
- NAND-controller base conversion `add 0x08000000` at `0x6001144d` matches `flash p dump`'s
  page→controller addressing (notes/36).

**Nuance:** this is a *validity/alignment* guard (blocks stray SDRAM/invalid targets, enforces
`ROM PAGE` / `RAM 16Byte` alignment), **not a per-partition write-lock**. It does not by itself
prevent the updater from writing the boot/system region — which is why a bad `TYPE_FIRMUP_SYS`
image is still dangerous. A separate `EXT_WP` (external hardware write-protect) string exists but
is not yet decoded; it may add a hardware gate.

Underlying NAND driver (`[FLASH]` / BML = Block Management Layer): `BML_NormalWrite`,
`BML_AdwordWrite`, `BML_Erase`, with bad-block management (`BBM Table`, `Bad Block Hassei`),
ECC/spare handling (`SPARE ERROR`, `Read Disturb`), and the access guard above.

## Stage-1 recovery gate (fully decoded)

Goal (from the RebootFlag investigation): validate the recovery process — what actually triggers
the bootloader's firmware-update path at power-on.

**Answer: a hardware trigger read by the bootloader itself, before any main firmware runs. There
is no software RebootFlag.** The `[firmup]RebootFlag = 0x` string (0x40044DE3) is dead — no code
references it. The real "flag" is the power/key hardware block state sampled at power-on.

Image: `firmware/em5ii_bootloader.bin`. ISA per `om-emu/emu/fwmap/isa.mjs` and
`om-emu/emu/src/core/interp.mjs` (MN103/AM33-family core).

### The gate

```
0x400021F3  FC A8 18 06 B3 A1    d0 = ld8(0xA1B30618)   ; LDABS, byte load
0x400021F9  FC A9 19 06 B3 A1    d1 = ld8(0xA1B30619)
0x400021FF  A0 00                CMP d0, #0             ; op 0xA0: src=dst=0 → CMPI_D
0x40002201  C8 05                BCC cond8 (+5) → 0x40002206   ; cond8 = Z (d0 == 0)
0x40002203  DF F0 2C             ret                    ; d0 != 0 → normal boot
```

Condition codes (`ccEval`, src/core/cpu.mjs): 0 lt, 1 !lt&&!z, 2 !lt, 3 lt||z,
4 C, 5 !C&&!z, 6 !C, 7 C||z, **8 Z**, **9 !Z**, 10 !V, 11 V, 12 !N, 13 N.

So recovery evaluation is entered **only when byte[0xA1B30618] == 0**; otherwise the function
returns and the camera boots normally.

### The cause-code cascade (on the recovery path)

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

- 0x4000228A path: writes/reads RAM scratchpad 0x60003F64, two calls to 0x4004EFC0, then ret —
  a status/error report path.
- 0x400022A7 path: proceeds into **sd_mount (0x40033297)** — the SD card is mounted, then the
  firmup module takes over.

### The firmup module strings at the gate (region 0x40035800–0x40035E00)

| Address | String |
|---|---|
| 0x40035942 | `[firmup]Un Mount Err:` |
| 0x40035968 | `[firmup]Mount Err:` |
| 0x400359C4 | `[firmup]ld_img_st` |
| 0x400359E2 | `[firmup]...read file_size =` |
| 0x40035AB0 | `[firmup] Time` |
| 0x40035AF9 | (code) loads **`DCOLYMP`** (string @ 0x40044DFB, 8-byte fixed field) |
| 0x40035DF3 | `[firmup]...FIRMUP_CARD_USR_ERROR` |

Flow: mount SD → open `DCOLYMP` folder → read update file → log size → flash. `UPDATE` string @
0x40044DBD; `sd_mount` driver refs 0x40032E4D–0x40033562.

### The 0xA1B306xx block = power/key block

- Boot driver cluster at 0x4003E0C9+ accesses block offsets 0x5FC, 0x600, 0x604, 0x608, 0x60C,
  0x610, 0x614 (and more); the gate reads 0x618/0x619.
- Debug strings in BOTH images name this block's registers: `poweron factor` (0x400469AB),
  `powerof factor` (0x400469BA), `PKEY0`–`PKEY4` (0x400469D0–0x400469E8). Dead in the boot image
  (dumper not linked), **live in the main firmware**: dumper at 0x600805A6 (`poweron factor`),
  0x60080625 (`PKEY0`); the PKEY helper (0x600800D0) reads key state from **0x98E00054**.
- Main firmware has **zero** references to 0xA1B306xx (dword + fc-d scan): the boot window is
  boot-only; the same physical block appears at 0x98E000xx once the main firmware runs.

## Key register trace (main firmware side)

**Main-fw key register: `0x98E00054`, SCPU window, 32-bit, one bit per key.** All four references
in the main image:

- `0x60080088` / `0x600800B8` — SCPU write-helper pattern: store reg, `MOV d0, 0x20041001`
  (the commit trigger, per om-emu docs/hle-gaps/4.7.md: writes commit via `+0xf4` + poll),
  CMP/BCC poll.
- `0x600800D2` — PKEY dumper helper: `d1 = ld32[0x98E00054]`.
- `0x6019879A` — `a0 = ld32[0x98E00054]` then bit-test chains: bit 0 (`MOVI d1,#1; AND d1,d0;
  CMP d1,#1; BCC`), bit 2 (`ANDI d1,#4; CMP d1,#4; BCC`), bit 31 (`MOV d0,#0x80000000; AND; CMP;
  BCC`). Composite condition checks, not the full bit→keycode map (no `0x0200xxxx` keycodes in
  `0x60198780–0x60198C00`).

**ISA idioms decoded (om-emu src/core/interp.mjs is the authority):**

- `0xF2` p: AND/OR/XOR/NOT (p>>4 = 0/1/2/3), SHIFTR (9/10/11)
- `0xF8` p 0xe0–e3 = ANDI_D, e4–e7 = ORI_D, ec–ef = BTSTI; e8–eb = BCC cond 10–13
- `0x80–0xBF`: CMP family (src==dst → immediate form); `0xC0–0xC9`: BCC cond 0–9
- ccEval: 8 = Z, 9 = !Z, 4 = C, 6 = !C, 1 = !lt&&!z, 0 = lt …

**Key event codes** (hle-gaps 4.1): `0x0200xxxx` press / `0x0201xxxx` release; S1 =
`0x02000100`, REC = `0x0200120a`.

**Boot-gate bytes are NOT the runtime key register.** The gate reads `0xA1B30618/19` (boot-only
window; main fw has zero refs to `0xA1B306xx`). The runtime key register is `0x98E00054`. The
gate's expected values (0x00 / 0x42) therefore describe boot power-block registers —
`poweron factor` / `powerof factor` / latched PKEY states — not the runtime scan register's bit
layout.

## Conclusions

1. The recovery trigger is **hardware state sampled by the bootloader at power-on** — consistent
   with the documented "hold OK while powering on" procedure (encode/README.md). The main
   firmware is not involved; that is why recovery survives a bricked main image.
2. Gate condition: `byte[0xA1B30618] == 0` → recovery evaluation; else normal boot. Cause byte
   `0xA1B30619` is compared against `0` and `0x42` (and signed/unsigned flag states) to select
   between the SD-recovery path (sd_mount → DCOLYMP → firmup) and an error/status path.
3. `[firmup]RebootFlag = 0x` is a dead debug remnant of the same `[firmup]` log family — there
   is no software flag to validate.
4. The bootloader **unconditionally enters** a guarded, card-driven reflash path (`firmup` + FAT +
   BML) once the gate opens. The machinery for card-based recovery clearly exists — this nuances
   the standing "bricking has no known recovery" note (see memory `no-cpu-stores-into-image-ram`
   / the project recovery questions).
5. The write guard bounds targets to the flashrom window (canonical `0x40000000`+, partitioned at
   `0x41000000`/`0x60000000`/`0x80000000`); it is addressing/alignment protection, not
   boot-block protection.

## Open items

1. ~~Decode MMIO `(0x8050)` and `RebootFlag` persistence~~ — **resolved by the gate decode**:
   trigger is the hardware power/key block (`0xA1B30618/19`), `RebootFlag` is dead. Remaining:
   (a) which bit/field of the boot block = OK, and whether `0xA1B30619 == 0x42` is a key-scan
   pattern (bits 1+6) or a poweron-factor cause code — needs the module mapping key-register bits
   → keycodes `0x0200xxxx` plus the keycode→name DB, or boot-block register docs in the SoC
   family refs; (b) what `(0x8050)` feeds the firmup-top dispatch index (still unread).
2. Decode `EXT_WP` hardware write-protect gating.
3. Fix the `flash p dump` parser to emit byte-correct images (swap each `%04X` word on pack).
4. Set true load VMAs per stage for absolute-ref resolution (stage-1 base from reset vector; main
   payload trampoline `jmp 0x6004f970`).

## Reproduction

```sh
MN=/c/msys64/opt/mn10300/bin                       # toolchain from notes/32
"$MN/mn10300-elf-objdump" -D -b binary -m am33-2 --adjust-vma=0x60010000 \
    firmware/em5ii_bootloader.byteswap.bin > firmware/em5ii_bootloader.byteswap.asm
```
Base recovery, string/ref scans and call-graph scripts used for this note live in the session
scratchpad (`fu_base2.py`, `fu_refs.py`, `fu_callgraph.py`); re-derivable from the `.asm` + `.bin`.
