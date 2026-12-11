# Note 39 — Boot recovery investigation: full write-up (2026-12-11)

The complete record of the RebootFlag / recovery-trigger investigation, from the
first flash dump to the final key-register sub-item. Consolidates notes 36–38;
all addresses verified against the project's own disassembly and
`om-emu/emu/fwmap/isa.mjs` + `src/core/interp.mjs` (the MN103/AM33-family ISA
authorities).

---

## 0. TL;DR

**The camera's recovery/updater path is triggered by hardware state — the
power/key block sampled by the bootloader itself at power-on — not by any
software flag.** The documented "hold OK while powering on" procedure is the
physical way to set that state. The main firmware is never involved, which is
why recovery survives a bricked main image.

- Gate condition (proven at instruction level): recovery evaluation is entered
  **only when `byte[0xA1B30618] == 0`**; the cause byte `byte[0xA1B30619]`
  (expected patterns `0x00` and `0x42`) then selects between the SD-recovery
  path (sd_mount → `DCOLYMP` folder → firmup flash) and an error/status path.
- The string `[firmup]RebootFlag = 0x` (0x40044DE3) is a **dead debug remnant**
  — no code references it. There is no software RebootFlag to validate.
- The runtime key register is `0x98E00054` (SCPU window, 32-bit, one bit per
  key); the boot gate reads a **different, boot-only window** (`0xA1B306xx`),
  i.e. latched power/key state, not the live scan register.
- Still open: the exact key↔bit map (which bit is OK) and whether `0x42` is a
  key-scan pattern (bits 1+6) or a poweron-factor cause code. See §7.

---

## 1. Part A — Getting the dump out, and the byte-order bug

The camera was connected and the bootloader's `flash p dump` route was used
(notes 36–37): the U_SHELL `flash` group's read routes, with
`flash p dump <addr>` the only dump candidate (its sibling `write` at
`0x60074852` is dangerous and was never touched). The handler prints `"%08X :
%04X" ×8` lines from a 2 KB page read (`sub_600219cf`, page size 2048), with
the line-address register loaded from immediate `0xa1c5cb40`.

**One real finding from reassembly:** the dump prints **16-bit words as `%04X`**,
and the first parser packed each word in the opposite byte order, producing an
image with a **within-word byte swap**. Symptoms as delivered: strings read as
gibberish (`OBTO`, `sifelf`) and the reset vector was transposed. Swapping the
two bytes of every 16-bit word yields the true image (`BOOT`, `imgpro`, a sane
reset vector). So the delivered `.bin` is **not directly disassemblable** — it
needs a within-word swap first (fix the parser's pack order, or post-swap the
file). Functionally the dump was complete and correct; it was purely a
byte-ordering bug in reassembly.

With the swap applied, the boot image disassembles cleanly and everything
below follows from it.

---

## 2. Part B — The bootloader's built-in updater

Yes — the boot image contains a complete firmware updater (`firmup` module,
region 0x40035800–0x40035E00), with live string references:

| Address | String |
|---|---|
| 0x40035942 | `[firmup]Un Mount Err:` |
| 0x40035968 | `[firmup]Mount Err:` |
| 0x400359C4 | `[firmup]ld_img_st` |
| 0x400359E2 | `[firmup]...read file_size =` |
| 0x40035AB0 | `[firmup] Time` |
| 0x40035AF9 | (code) loads **`DCOLYMP`** (string @ 0x40044DFB, 8-byte fixed field) |
| 0x40035DF3 | `[firmup]...FIRMUP_CARD_USR_ERROR` |

Flow: mount SD → open the `DCOLYMP` folder → read the update file → log its
size → flash. The `sd_mount` driver is referenced at 0x40032E4D–0x40033562;
`UPDATE` string @ 0x40044DBD.

**How it is triggered** — that was the next question, and it became Part C.

---

## 3. Part C — The recovery gate, instruction-level (stage 1)

```
0x400021F3  FC A8 18 06 B3 A1    d0 = ld8(0xA1B30618)   ; LDABS, byte load
0x400021F9  FC A9 19 06 B3 A1    d1 = ld8(0xA1B30619)
0x400021FF  A0 00                CMP d0, #0             ; op 0xA0 → CMPI_D
0x40002201  C8 05                BCC cond8 → 0x40002206 ; cond8 = Z
0x40002203  DF F0 2C             ret                    ; d0 != 0 → normal boot
```

Condition codes (`ccEval`): 0 lt, 1 !lt&&!z, 2 !lt, 3 lt||z, 4 C, 5 !C&&!z,
6 !C, 7 C||z, **8 Z**, **9 !Z**, 10 !V, 11 V, 12 !N, 13 N.

So recovery evaluation is entered **only when `byte[0xA1B30618] == 0`**;
otherwise the camera boots normally.

### The cause-code cascade (on the recovery path)

`d1 = byte[0xA1B30619]` is compared against constants, selecting sub-paths:

```
0x40002206  11                  EXTB d1 (sign-extend byte)
0x40002207  A5 00               CMP d1, #0
0x40002209  C9 71               BCC cond9 (!Z) → 0x4000227A
0x40002210  A5 42               CMP d1, #0x42
0x40002212  C6 78               BCC cond6 (!C) → 0x4000228A   ; error/status path
0x40002215  ...                 a0 = 0x60003F64; call 0x4004EFC0 (service)
0x4000227A  A5 00               CMP d1, #0        (further checks)
0x40002288  C4 1F               BCC cond4 (C)  → 0x400022A7
0x400022A7  ...                 add32 0x60003F64 ...
0x400022B5  DD ...              call 0x40033297   ; = sd_mount driver
```

- **0x4000228A path**: RAM scratchpad 0x60003F64 + two calls to service
  0x4004EFC0, then ret — a status/error report path.
- **0x400022A7 path**: proceeds into **sd_mount (0x40033297)** → the firmup
  module (Part B) takes over.

Expected patterns are therefore exact: **gate byte 0x00, cause byte 0x00 or
0x42** select between SD recovery and the error path.

---

## 4. Part D — Identifying the 0xA1B306xx block

- The boot driver cluster at 0x4003E0C9+ accesses block offsets 0x5FC, 0x600,
  0x604, 0x608, 0x60C, 0x610, 0x614 — the gate reads 0x618/0x619, just past
  them. Same physical block.
- Debug strings in **both** images name its registers: `poweron factor`
  (0x400469AB), `powerof factor` (0x400469BA), `PKEY0`–`PKEY4`
  (0x400469D0–0x400469E8). Dead in the boot image (dumper not linked);
  **live in the main firmware**: dumper at 0x600805A6 (`poweron factor`),
  0x60080625 (`PKEY0`), with the PKEY helper (0x600800D0) reading key state
  from **0x98E00054**.
- The main firmware has **zero** references to 0xA1B306xx (dword + FC-d scan):
  the boot window is boot-only; the same physical block appears at 0x98E000xx
  once the main firmware runs (the SCPU window, per `om-emu docs/hle-gaps/4.7.md`).

---

## 5. Part E — The runtime key register (0x98E00054)

All four references in the main image:

| Site | Role |
|---|---|
| 0x60080088 / 0x600800B8 | SCPU **write-helper** pattern: store reg → `MOV d0, 0x20041001` (commit trigger, per hle-gaps 4.7: writes commit via `+0xf4` + poll) → CMP/BCC poll |
| 0x600800D2 | PKEY dumper helper: `d1 = ld32[0x98E00054]` |
| 0x6019879A | `a0 = ld32[0x98E00054]`, then bit-test chains: bit 0 (`MOVI d1,#1; AND; CMP #1; BCC`), bit 2 (`ANDI d1,#4; CMP #4; BCC`), bit 31 (`MOV d0,#0x80000000; AND; CMP; BCC`) — composite condition checks, not the full bit→keycode map (no `0x0200xxxx` keycodes in 0x60198780–0x60198C00) |

### ISA idioms decoded (interp.mjs is the authority)

- `0xF2` p: AND/OR/XOR/NOT (p>>4 = 0/1/2/3), SHIFTR (9/10/11)
- `0xF8` p 0xE0–E3 = **ANDI_D**, E4–E7 = ORI_D, EC–EF = **BTSTI**; E8–EB = BCC cond 10–13
- `0x80–0xBF`: CMP family (src==dst → immediate form); `0xC0–0xC9`: BCC cond 0–9
- Key event codes (hle-gaps 4.1): `0x0200xxxx` press / `0x0201xxxx` release;
  S1 = `0x02000100`, REC = `0x0200120a`

### The critical distinction

**The boot gate does NOT read the runtime key register.** The gate reads
`0xA1B30618/19` (boot-only window); the runtime scan register is
`0x98E00054` (SCPU window). The gate's expected values (0x00 / 0x42)
therefore describe **boot power-block registers** — `poweron factor` /
`powerof factor` / PKEY states latched at power-on — not the live scan
register's bit layout. This is consistent with the recovery design: the SCPU
is not alive that early, so boot samples raw power/key state directly.

---

## 6. Answers to the questions that drove the investigation

1. **"Is it a button press trigger?"** — Yes and no, precisely: the *physical*
   trigger is a button/state condition (hold OK while powering on), but the
   *mechanism* is the bootloader sampling the power/key hardware block at
   power-on. No firmware code decides it; the main firmware is not involved.
   That is exactly why recovery works with a corrupted main image.
2. **"Does the bootloader have a built-in updater?"** — Yes: the `firmup`
   module (Part B), reached via sd_mount once the gate opens, flashing from
   the `DCOLYMP` folder on the SD card.
3. **"Trace the reboot flag"** — There is no software reboot flag.
   `[firmup]RebootFlag = 0x` is dead (no references) — a stripped debug
   remnant of the same `[firmup]` log family (its neighbors `Mount Err:`,
   `read file_size =`, `FIRMUP_CARD_USR_ERROR` are all live). The hardware
   register state **is** the flag.

---

## 7. Remaining open items

1. **Which PKEY bit is OK.** The runtime scanner's composite checks (bits
   0/2/31) are not the full map; the bit→keycode module and the
   keycode→name DB still need locating. First place to check:
   `om-emu/docs/hle-gaps/4.7.md` (SCPU window register-by-register) for the
   `+0x54` entry.
2. **What `0xA1B30619 == 0x42` means.** A key-scan pattern (0b0100_0010 =
   bits 1+6) or a `poweron factor` cause code (66)? The gate's expected values
   are proven; the interpretation is not.
3. **Byte-swap fix upstream.** The reassembly parser's 16-bit pack order
   should be fixed at the source (note 37's tooling) so future dumps don't
   need the post-hoc swap.

---

## 8. Method / tooling notes

- Boot image: `firmware/em5ii_bootloader.bin` (0x40000000 base, after
  within-word byte-swap of the raw `flash p dump` reassembly).
- Main image: `em5ii_4.1/00_0100_40300020.decoded.bin` (runtime base
  0x60021020).
- ISA authority: `om-emu/emu/fwmap/isa.mjs` (decode/lengths/operands) +
  `om-emu/emu/src/core/interp.mjs` (executors, condition codes). Ad-hoc
  disassemblers written for this work: `om-emu/emu/fwdis.mjs` (main-fw base),
  plus the equivalent boot-base pass for note 38.
- Companion notes: 36 (flash dump routes), 37 (`flash p dump` static trace),
  38 (gate trace + key register, Parts 1–2).
