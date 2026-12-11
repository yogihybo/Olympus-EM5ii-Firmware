# 38 — `firmup` built-in recovery/update subsystem, traced in the bootloader dump

Date: 2026-12-11 · Status: **static finding only; nothing run on the camera** · Follows notes/36
(`flash p dump` route), notes/37 (dump path verified in om-emu — peer worktree), notes/17
(`flash` banned in U_SHELL), notes/11 (partitions), notes/34 §13 (H2/H3 recovery questions)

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

**Partly established; one link open.**

- firmup-top (`0x60045d18`) is called **unconditionally** from the boot orchestrator — no flag test
  precedes `call 0x60045d18` at `0x6005099f`. So *entering* the update subsystem does not depend on
  a flag.
- firmup-top is a `jmp (a0)` jump table (index 0–18) over update actions. The index comes from
  `0x6004ef0b`, which reads a **hardware/status register `(0x8050)`** plus stack buffers — not an
  obvious main-firmware-only RAM flag. SYSTEM vs USER is tied to the logged `RebootFlag`.
- **Open:** whether a *useful* index (one that proceeds to mount + flash) can be produced when the
  main firmware is dead. If `(0x8050)` encodes a hardware condition (strap / button / card-detect)
  or the code falls through to a card scan → recovery is main-firmware-independent (true anti-brick
  path). If it needs a `RebootFlag` only healthy main firmware sets → it only helps a working camera.
  **Resolving this needs decoding `(0x8050)` and `RebootFlag` persistence — likely an on-device
  observation (peer's camera track), not the dump alone.** This is the piece that settles notes/34
  H2/H3.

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
prevent the updater from writing the boot/system region — which is why a bad `TYPE_FIRMUP_SYS` image
is still dangerous. A separate `EXT_WP` (external hardware write-protect) string exists but is not
yet decoded; it may add a hardware gate.

Underlying NAND driver (`[FLASH]` / BML = Block Management Layer): `BML_NormalWrite`,
`BML_AdwordWrite`, `BML_Erase`, with bad-block management (`BBM Table`, `Bad Block Hassei`),
ECC/spare handling (`SPARE ERROR`, `Read Disturb`), and the access guard above.

## Net / implications for recovery

- The bootloader **unconditionally enters** a guarded, card-driven reflash path (`firmup` + FAT +
  BML). The machinery for card-based recovery clearly exists — this nuances the standing
  "bricking has no known recovery" note (see memory `no-cpu-stores-into-image-ram` / the project
  recovery questions).
- The write guard bounds targets to the flashrom window (canonical `0x40000000`+, partitioned at
  `0x41000000`/`0x60000000`/`0x80000000`); it is addressing/alignment protection, not boot-block
  protection.
- **Whether this is a real anti-brick safety net reduces to one fact: what `(0x8050)` encodes and
  whether firmup runs a SYS/USR write when the main firmware is dead.** That is the only remaining
  unknown and it is an on-device question.

## Open items

1. Decode MMIO `(0x8050)` and `RebootFlag` persistence (does firmup scan the card main-fw-
   independently?). — on-device / peer track.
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
