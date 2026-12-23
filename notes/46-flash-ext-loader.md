# 46 — Self-contained Flash-to-Heap Extension Loader (`BML_NormalRead` + `E11X`)

Date: 2026-12-18, revised 2026-12-19 (last section) · Branch: `flash-ext-loader`, now on `premf-loader` · Status: **static trace + `om-emu`
24/24 PASS; the read-only probe passed on the camera; nothing flashed**. Where the sections below differ from "Revision", the revision holds.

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
  - `0xa1c18afa` (1 B): `BSS_EXT_LATCH` (0 at boot → 1 once attempted). **Dropped:** Preset MF uses this byte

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

## Revision: review fixes and the camera probe (2026-12-19; om-emu = X, code = D)

**Fixed in the loader** (now 372 B, test address `0x603fc000`; `0x60d94af0` is the flashed distance bar's hook):

- **One state word, no latch byte.** `0xa1c18af4` is 0 (not tried), 1 (tried, not loaded) or the cached `B`. `0xa1c18afa`
  belongs to Preset MF. No literal in the L6n image on either alias names `0xa1c18af4..af7`; it read 0 on the camera after boot
  (dump of 2026-12-05). It is not a lock: one task calls the loader.
- **Relocations of two kinds** (bit 15 of a table entry): an address inside the blob gets `+= B`, a PC-relative call or jump
  out to stock gets `-= B`. Before, direct calls to stock went wrong without a word from the packer.
- **Cache check.** After the relocations the loader compares the whole blob through the cached and the uncached alias, and
  gives up if they differ (a stale or dirty line from the block's last owner). This covers the data cache; the instruction
  cache only holds old code if code ran at that address before, and only our own blocks do that and are never freed. Run-time
  state in the blob must be read **and** written through `B_uncached`, as the compare has cached every line.

**Fixed in the packer.** It reads the ELF itself. Stock addresses (`--defsym`) stay as they are (before, they were
shifted with the blob); what can't work is refused: a blob address in a 16-bit field, a short branch to stock, an
undefined symbol. `test_pack_flash_ext.py` covers each case.

**The verifier** runs the real `sub_60073bd2` and its read dispatcher, with stubs only below them; its write (`0x6011dad3`)
and erase (`0x6011dced`) branches are faults, and two checks with the mode constant changed show that they are caught. It
also checks the bytes next to the state word, a stale cached alias, and that a failed load is not tried again.

**The read-only probe** (`flash_ext_probe.s`, `flash_probe_session.py`). A RAM test, two slices: `NP` (loader + probe, 540 B,
in the gap) and `NH` (the sector of `hls_exit`, whose jmp goes to the probe). On the first half-press, in the task that reads
`LOOKS.BIN`, it reads five 2 KiB pages into a heap block and runs the real `ext_load`, which must refuse the blank tail:

| Page | Expected |
|---|---|
| `0x40300000`, `0x40b00000` | container header + the flashed code |
| `0x41410800`, `0x41418000` | blank (over a 0xa5 fill) |
| `0x4175f800` | blank, then the 32-byte trailer: data from beyond the target |

The session then dumps the large heap (`0xa140c800..0xa14b9600`) to the card, and `check` finds the block by its magic and
compares the pages with the flashed build. X: the hook is reached at the half-press in the whole system with mode 0x101;
om-emu stops there, as it models no NAND outside the file system's area.

**Camera result (2026-12-19): PASS.** One half-press, no freeze or restart. All five reads returned 0 and every page matches the
flashed L6n build byte for byte, the blank ones included (over the 0xa5 fill). The last page ends in the 32-byte trailer
(`4f451180 ... babe8d65`), so logical flash past the target holds what the updater wrote. The real `ext_load` ran, refused
the blank tail (result 1, state 1) and the camera went on as stock.

**Still open.** Whether data the updater writes in the middle of the tail
comes back (the first flash with a block in it; notes/34 §12 says it is written); the loader's place in the boot-loaded image
(372 B: the distance bar's area, once the bar is in the block; notes/31).

**Flashed (2026-12-19): PASS.** In L6o the loader reads its block from the tail at `0x41418000`, written by the stock SD updater, and loads
it by itself once live view is up (notes/31). This was the last unproven step of the method.

## More than one block: room in the heap (2026-12-22, om-emu only)

- **One allocation can't exceed 16,384 B:** `scheap_phyalloc(16385)` returns 0. More room means more blocks.
- **Free slots (X):** with L7a loaded, menu open, `scheap_phyalloc(16384)` succeeded 38 times before returning 0 (43 slots; all freed again).
  L7a holds three: the feature block, the `LOOKS.BIN` buffer (8,192 B asked) and the second block (`BIG_SIZE` = 8,304 B asked).
  A slot is 16,384 B whatever is asked for, so the second block has about 8,000 B unused.
  (Branch `look-info`: tables moved there, 10,204 B asked, 2,212 B free in the feature block: notes/51.)
- **Not measured on the camera:** its own use of these slots, above all in bursts, movies, stacking, High Res Shot, playback and Wi-Fi.
- **Not built:** loading a second block of code. The loader reads one blob of at most 16 KiB from `0x41418000`; relocations are relative to one
  base (15-bit offsets), so calls between two blocks need a table of entry addresses or a new relocation kind.
- **Flash for more blocks (D, stock 4.1 image, 2026-12-23):** Olympus has 4,014 B of its own data (it looks like code) at `0x4141d800..0x4141e7f3`, 6 KiB past our
  block's 16 KiB. Not blank, and nothing of ours may go there. From `0x41420000` (32 KiB-aligned) to about `0x4175ffe0` everything is 0xFF: some 3.4 MB.
- **Measuring the heap on the camera:** the slots' bitmap is two words at `0xa1c15c3c` (bits 0..42; X), so a read-only `file memdump` of that sector, taken in a burst,
  a movie, playback and Wi-Fi, gives the camera's own use.

## Contiguous room: 32 KB and more (2026-12-23; D = disassembly, X = om-emu)

- **Neighbouring slots are contiguous (D):** a slot is base + n x 16,448 B: 16,384 B to use and 64 B of spacing that nothing writes or checks. Allocating sets a bit in a bitmap;
  freeing (`0x6002393c`) checks only that the address is on a slot and its bit is set. So k neighbours are one run of k x 16,448 B, each freed by its own address.
- **They usually come in a row (D, X):** the search `0x60023b21` starts at a cursor (`0xa1c15a40`, shared by all the pools) that moves on by one each time. Eight allocations
  after live view: steps 16,448 five times, then 32,896 and 49,344 (used slots skipped). A loader must check, and try again or decline if it does not get neighbours.
- **32 KB fits today's block format:** its relocations are 15-bit offsets (bit 15 is the kind), so one blob can be up to 32,768 B. Beyond that it needs another format.
- **The pools (D; use in om-emu with alpha 2, after live view, menu, playback and two shots: the same each time, X):**

| Pool | Bitmap | Slots | Used | Longest free run |
|---|---|---|---|---|
| `scheap_phyalloc` (uncached; ours) | `0xa1c15c3c` | 43 | 5 | 21 (345 KB) |
| `scheap_alloc`, bank 0 / 1 / 2 (cached; the bank by the word at `0x8050`) | `0xa1c15c2c`, `c34`, `c38` | 64 / 32 / 32 | 0 | all |

- **On the camera (2026-12-23, L7b over Wi-Fi, X; `cc_profiles/heap_session.py`, 100 reads in 203 s):** `scheap_phyalloc` 21 of 43 in every read, the same 21 slots (our two
  among them), through live view, bursts and what else the user did; longest free run 9 slots (148 KB). So block 2's two neighbours are there with room to spare. Cached banks: 21-27 of 64, 0 of
  32, 6-10 of 32. Not covered: a movie (no file was made), and the moment at start-up when the loader runs.
- All four bitmaps are in one 512 B sector, `0xa1c15c00`. The cached pools need the care of notes/18 (stale lines); ours is proven.
  om-emu cannot record a movie: the REC button stops it on stock firmware too (`GDB m434e455f,1: E14`).
- **Flash:** 32 KB does not fit between our block and Olympus's data at `0x4141d800`; `0x41420000` on is one blank run of about 3.4 MB.

## The second block (2026-12-23, branch `ext-block2`; om-emu only, not flashed)

One run of up to 32 KiB, for everything new. `ext/block2.s` (header `E11Y`, init, two entries) and `ext/lookinfo.s` (the look info panel, moved here
unchanged but for where its data is); `ext/block2_load.s`, in the first block, loads it at the end of `ext_init`.

- **Where:** flash `0x41420000`; two neighbouring slots in RAM. Up to 8 slots are asked for until two are neighbours; the others go back at once.
- **Checks, as the first loader's:** two 16 KiB reads (the size proven on the camera), magic, size, CRC-32, relocation offsets, the cached alias against the uncached.
- **If anything is wrong:** both slots back, state `0x0202` stays stock (no panel, INFO closes the wheel), and Preset MF, the bar and Custom Features load as ever.
- **Independence:** it refers to nothing in the first block. The first takes the entry addresses from the header (+20 enter hook, +24 key handler) and puts them in its
  copies of the state tables, only after the block has loaded.
- **The image:** nothing outside the two blocks changes against L7b, so neither the loader nor any hook in the boot-loaded part does.

| | Alpha 2 (L7b) | Now |
|---|---|---|
| first block | 120 B left | 2,312 B left |
| second block | - | 2,760 B stored, 4,248 B at run time, **25,704 B left** |
| heap slots of ours | 3 | 5 |

**Tests:** `verify_flash_ext.mjs` 57/57 (13 new: blank, a wrong bit in the code, the last byte and the entry table, a size too large, each read failing, neighbours late, in either order
and never, one slot or none left); `preflash.py` ALL PASS (Olympus's data between the blocks untouched; the updater rejects a wrong bit there too); in om-emu
`lookinfocheck`, `levertest`, `taketest`, `followtest` ALL PASS, and with the second block wiped `levertest` passes and the wheel is stock.

**Before a flash:** the camera's own use of the slots. A plan for later (the user, 2026-12-23: code in blocks rather than in caves and reclaimed debug text): new
features here; then the screenshot code, the UP shortcut and arrow, the playback names; the look engine last, if at all. The loader, the hooks' stubs
and whatever runs at start-up must stay in the image.
