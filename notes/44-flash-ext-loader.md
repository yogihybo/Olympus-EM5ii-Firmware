# 44 — Self-contained Flash-to-Heap Extension Loader (`BML_NormalRead` + `E11X`)

Date: 2026-12-18 · Branch: `flash-ext-loader` (from `main` / L6j) · Status: **static trace + `om-emu` 14/14 PASS; nothing run on camera or flashed**

Follows notes/22 (heap execution via cached alias), notes/28 (debug-shell help string caves), notes/33–34 (block-0 tail written to flash by updater, skipped by boot copier), and notes/36 (`sub_60073bd2` / `BML_NormalRead`).

## Why

The boot-loaded caves in block 0 are nearly exhausted (~70 fragments of 60–121 B left), and we want more contiguous code/data space **without** a separate `PLUGIN.BIN` file on the SD card and **without** modifying boot tables or the bootloader.

Two space routes were audited against `em5ii_4.1/00_0100_40300020.decoded.bin` and `disasm/em5ii.db`:

1. **U_SHELL command handlers (boot-loaded, alternative):** 59 top-level commands in 3 identical tables (`0x601b6368`, `0x601b71d8`, `0x60db27dc`); 52 have zero direct callers and zero non-table function pointers. Excluding 8 kept commands (`shell`, `echo`, `help`, `prm`, `flash`, `file`, `buff`, `sdk`), single-function handlers >= 500 B total **25.2 KB** (e.g., `bc` 2,465 B in `sec0`, `stbd` 5,597 B in `sec1`, `olis`/`sdet`/`rec` 3,604 B in `sec2`, `spc` 3,269 B in `sec4`), and direct-call exclusive subtrees total **175.3 KB** across contiguous spans >= 500 B. Parked in favour of option 2 for long-term scalability.
2. **Flash-to-heap loader from block-0 tail (chosen):** The updater writes the full 21,364,736 B block-0 container—including the **3.3 MB `0xFF` tail**—to logical NAND at `usr_addr` (`0x40300000`, notes/34 §12). Although boot does not copy the tail into image RAM, the firmware's own logical NAND reader **`sub_60073bd2` (`BML_NormalRead`, mode `0x101`)** can read it directly into a `scheap_phyalloc` heap block at runtime.

## Static trace (`disasm/em5ii.db`)

- **Stock boot already reads the block-0 tail via `sub_60073bd2`:**
  `0x60197aa5..0x60197ab6` (in `sub_6019749a`) calls `sub_60073bd2(a0=0x6113f000, a1=0x4175ffe0, d0=32, d1=0x101)` to read the 32-byte trailer at the very end of `usr_addr`. `UserSub_FlashReadErr` (`0x600421cd`) likewise calls `sub_60073bd2(..., d1=0x101)` to read sections from `usr_addr`.
- **Call chain:** `sub_60073bd2` (mutex `0x60040eba`, 26 callers, `ret [d2,d3,a2,a3],20`) → `0x6011da4b` (`d1 == 0x101`) → `0x60072c8c` → `0x600224fb` (splits unaligned head/tail and 128 KB blocks) → `0x600219cf` (BML logical→physical page map `0x600218b7` + NAND DMA `0x98d01800`).
- **Address constraints:**
  - `0x60022174` (RAM dst `a0`): accepts uncached `0xA...` or cached `0x6...`, requires **16-byte alignment** (`btst 15, d1 == 0`).
  - `0x60022217` (flash src `a1`): accepts `0x40xxxxxx..0x41xxxxxx` or `0x80xxxxxx..0x81xxxxxx` and strips the top bit; **2048-byte alignment** (`btst 2047, d2 == 0`) takes the direct DMA path.
- **Heap allocator (`SCHEAP_PHYALLOC`, `0x60023452`):**
  - Tiers: `<= 128 B`, `<= 2048 B`, `<= 16384 B` (`large_heap2` at `0xA140C940`, 43 slots × 16,448 B; returns `0` above 16,384 B).
  - Uncached `0xA...` address, 64-byte aligned, proven executable via cached alias `B - 0x40000000` on real silicon (notes/22).
- **Verified zero-reference `.bss` slots** (scanned against full block-0 image on both aliases and DB immediates):
  - `0xa1c18af4` (4 B): `BSS_EXT_BASE` (0 = not loaded; else cached `B`)
  - `0xa1c18afa` (1 B): `BSS_EXT_LATCH` (0 at boot → 1 once attempted)

## Architecture & `E11X` format

- **Flash location:** `0x41418000` (payload offset `0x1117FE0`, 32 KiB-aligned inside the pure-`0xFF` tail past sec7/8 slots at `0x41411000`/`0x41415000`; > 3.2 MB free before the non-FF tail end at `0x4175F000+`).
- **32-byte header:**
  - `+0` u32 `magic` (`"E11X"`, `0x58313145`)
  - `+4` u32 `used_size` (`32..16384`)
  - `+8` u16 `reloc_off`, `+10` u16 `reloc_cnt` (table of u16 offsets for `R_MN10300_32` words)
  - `+12` u32 `crc32` (IEEE 802.3 CRC-32 over `[16..used_size)`)
  - `+16` u32 `entry_init`, `+20` u32 `entry_fn1`, `+24` u32 `entry_fn2`, `+28` u32 reserved
- **Relocation:** Extension is linked at `0x0` with `--emit-relocs`. After `BML_NormalRead` fills `B_uncached`, the loader applies byte-wise (alignment-safe, handling unaligned 32-bit instruction immediates) `+= B_cached` fixups via `B_uncached` **before** any instruction fetch from `B_cached`. Heap code can call stock firmware routines directly via a relocated return label without firmware thunks.

## Build & `om-emu` verification (14/14 PASS)

Files:
- `cc_profiles/flash_ext_loader.s` — **340 B** assembled (`ext_load` + `ext_call_fn1`, tested at `0x60d94af0`)
- `cc_profiles/flash_ext_test.s` — **190 B** packed test payload (7 `R_MN10300_32` relocations, CRC `0x99db3bc1`)
- `cc_profiles/pack_flash_ext.py` — ELF relocation extractor + header/CRC packer
- `cc_profiles/verify_flash_ext.mjs` — real-ISA `om-emu` verifier (`K_ROM` read-only on both `0x6...` and `0xA...` aliases)
- `cc_profiles/build_flash_ext.sh` — one-command assemble, pack, and verify script

Bugs caught and fixed by `om-emu` during bring-up:
1. `.equ` firmware symbols assembled as relative offsets instead of linker symbols (`--defsym` required for PC-relative `call`).
2. `xor a3,d0` emitted AM33-2 extended opcode `f9 29 bc`; replaced with standard `xor CRC_POLY,d0`.
3. `R_MN10300_32` inside instruction immediates can be unaligned (e.g., `0x29`, `0x53`); switched the relocation loop to byte-wise LE read/add/write.

Checks (**14/14 PASS**):
- Stock block-0 tail at `0x41418000` (16 KiB) is 100% `0xFF`.
- Unloaded trampoline returns `-1` with zero heap/flash calls.
- Happy path: `ext_load` returns `0`, registers/SP intact, `BML_NormalRead` alignment/range/mode all met, 0 uncached instruction fetches, 0 image-RAM stores, `BSS_EXT_BASE` and latch published, `ext_init` calls stock `PROP_GET` and dereferences relocated pointers (`"FEXT"`).
- Idempotency: second `ext_load` performs 0 calls and returns `0`.
- Feature dispatch: `ext_call_fn1(0..3)` reads relocated 4-entry LUT cleanly.
- Negative controls (all fail closed, free heap block, leave `BSS_EXT_BASE = 0`, latch = `1`): OOM, `BML_NormalRead` error (`0x3105`), blank `0xFF` tail, size > 16384, 1-bit payload corruption (CRC-32 mismatch).

## Next step

Zero-flash Wi-Fi RAM test on real hardware: a read-only U_SHELL `memload` probe that calls `sub_60073bd2(..., d1=0x101)` to read 2 KB each from `0x40300000` (known container header), `0x41418000` (target tail), and `0x4175f800` (known tail end + trailer) into a `scheap_phyalloc` buffer and dumps them back for byte-for-byte verification.
