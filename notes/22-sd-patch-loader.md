# Note 22 — Track E: SD Loader for the E-M5 II Port (upstream plugin model)

**Body:** Olympus E-M5 Mark II (`0x1180`), firmware 4.1. "Caduceus" in this repo means **our
E-M5 II port** of the upstream E-P7 project, never E-P7 firmware.
**Branch:** developed on `sd-patch-loader`, merged into `main` 2026-12-05 (archived as `archive/sd-patch-loader`) · **Status:** plugin layer om-emu verified (port 120/120, plugin
layer 24/24) **and run live on the E-M5 II in volatile RAM (2026-12-04, all checks PASS)**.
Nothing flashable emitted.

## Decision: follow upstream's model, no runtime code patching

Upstream caduceus-ep7 (E-P7) loads from the SD card like this (`patches/plugin_loader/pl.s.in`,
`docs/PLUGINS.md`, `docs/FIRMWARE_GUIDE.md` §2, §8, §10):
- **Static code only.** Hooks, card loaders and the plugin loader are in the flashed image.
  Nothing is ever written into code at runtime.
- **Trigger:** the first shutter half-press, in the HLS_EVENT task. Nothing is read at boot.
- **Data from the card** (`LOOKS.BIN`, bundles) goes into malloc'd heap blocks, range- and CRC-checked.
- **Optional code from the card** (`PLUGIN.BIN`) is read into a heap block, header/CRC-checked,
  and `init(a0 = api, d0 = B)` is called through the cached alias `B − 0x40000000 + 32`. The
  block is never freed after that. Plugins reach firmware only through an API table.
- **State lives in .bss or the heap, never in image RAM.** Upstream's test 7a: one byte store
  into section-3 RAM crashed the E-P7 on the first half-press; the same store into .bss passed
  (probe P2). Stock firmware makes zero stores into the loaded image (0 of 32,217).

## Why the earlier runtime `PATCH.BIN` loader was dropped

The first attempt (commits `09aee87`, `3544935`, files removed in this change) wrote all of
Caduceus into the image at runtime from `E118MOD\PATCH.BIN`. Live test 1 (v1, 2026-12-04): the
three `memload`s succeeded in the Menu; the **first half-press froze and rebooted** the camera,
with no crash log. Its first store after the half-press check was a one-shot latch byte
**inside image RAM** (`0xa03f83fa`), exactly upstream's test 7a pattern. Other suspects at the
time (rewriting CPU2 pipeline hooks under Live View; executing from the uncached alias; a 16 KiB
allocation) remain unproven. v2 was never run: it still stored its state byte and every patch
byte into image RAM. Runtime code patching is incompatible with the "no stores into the image"
rule, so this branch now implements upstream's plugin layer instead.

## What is implemented

| File | Role |
|---|---|
| [`cc_profiles/cc_stub.s`](../cc_profiles/cc_stub.s) `.plug` | `pl_post`, `pl_load_plugin`, `pl_api`, `api_prop_get` (388 B) |
| [`cc_profiles/em5ii_cc.ld`](../cc_profiles/em5ii_cc.ld) | `.plug` at `0x60404010`, claim `0x60404000..0x60404400` with 16-B guards |
| [`cc_profiles/build_and_patch.py`](../cc_profiles/build_and_patch.py) | places `.plug`; asserts the claim is erased and unreferenced |
| [`cc_profiles/verify_plugin.mjs`](../cc_profiles/verify_plugin.mjs) | om-emu, image **read-only**: 24/24 |
| [`plugin/test_plugin.s`](../plugin/test_plugin.s), [`plugin/pack.py`](../plugin/pack.py) | "hello" plugin (100 B code, 132 B file) + packer |
| [`cc_profiles/make_ram_test_files.py`](../cc_profiles/make_ram_test_files.py) | adds slice `RY` (gap) and stages `PLUGIN.BIN` |

**Flow.** The port's `hls_hook` exit (`jmp HLS_RESUME`) now jumps to `pl_post`; same 5-byte
instruction, so sec1 does not grow. `pl_post` runs on every HLS event, but only acts on a
half-press when the LOOKS pack `P` is published and `P+8160 != 'E11T'`. It then writes `'E11T'`
(heap store) and calls `pl_load_plugin`:
`fsize` (34..8192 B) → `scheap_phyalloc(8192)` → `fopen/fread/fclose` → magic `E118`,
`u16 abi = 1 / u16 flags = 0`, fw id `0x11800401`, size field, zlib CRC-32 of `[8..size)` →
`calls (B − 0x40000000 + 32)` with `a0 = pl_api`, `d0 = B` → on `d0 == 0`: `P+8164 = B`, then
`P+8168 = 'E11K'` (ready, written last). Any failure before `init` frees B. A declined or
accepted plugin keeps B forever (it has been code). Then `jmp HLS_RESUME` with `d0` = event.

**State** lives only in `P` (the LOOKS heap block, 8192 B, bytes 7040.. unused by the port).
Consequence, same as upstream: no `LOOKS.BIN` → no plugin.

**Plugin ABI v1** (`PLUGIN.BIN`, LE): `+0 "E118"`, `+4 crc32 [8..size)`, `+8 u16 abi 1`,
`+10 u16 flags 0`, `+12 fwid 0x11800401`, `+16 size`, `+20` 8 B reserved, `+28` hook word (0,
reserved), `+32 init`. API table `pl_api`: `+0 u16 abi 1, u16 count 2`, `+4` ASCII build tag,
`+8 api_prop_get(d0 key, d1 index) → d0`. Plugins follow upstream's author rules
(`docs/PLUGINS.md` §4): position-independent, firmware only through the table, no
file/flash/settings writes, keep `d2,d3,a2,a3`, small stack.

**Thunk fix.** MN103 `call` stores its return PC at `(sp)`. A thunk entered by `calls` must
reserve stack before calling firmware, or it overwrites its own return slot. The legacy
`stub/hls_loader.s` thunks (`call FILEIF_FOPEN,[],4; rets`) had this bug (never camera-run);
`api_prop_get` reserves 8 B.

**Gap claim — NOT boot-loaded (corrected 2026-12-04, notes/23 L1b).** The sec1→sec2 gap
`0x603f8800..0x60411000` is erased (`0xFF`) in the image, but a flashed marker there never
reaches RAM: boot loads the section ranges (with their free tails), not the gaps. `.plug` here
works only when `memload`ed (live test 2) and must move into boot-loaded space before it can be
flashed. Original reasoning (now known wrong): "RAM-resident via the single boot DMA
(`0x60130000 → 0x61136000`, notes/06)". Decoded instruction operands
reference only the `0x603f8800` section-end constant. The build re-scans every 4-aligned word
of the stock image on both aliases; eight aligned coincidences in the 1 KiB claim were checked
in the disassembly (instruction bytes or a byte LUT) and are pinned in `build_and_patch.py`.
Upstream's caveat applies: static scans cannot exclude computed or DMA access.

## Verification (offline)

- `verify_om_emu.mjs` **120/120**. That harness also maps the image read-only, so the whole port
  plus the plugin probe make no image stores. Two expectations were updated for the new plugin
  probe after the LOOKS load.
- `verify_plugin.mjs` **24/24**, image read-only on both aliases (a CPU store there faults;
  checked with a RAM control). Covers: happy path (call order, `init` via the cached alias with
  the right `a0`/`d0`, thunk args and clean `rets`, plugin result `RAN1` + PictureMode 9, state
  in P only, no uncached instruction fetch), second half-press, 12 rejections (missing, CRC,
  magic, ABI, flags, fw id, size field, too small, too big, fopen fail, short read, OOM), a
  declining plugin, a plugin that clobbers `a2`, no LOOKS.BIN, non-half-press event.
- `encode/repack.py` dry run: round-trip OK, changes localized to block 0; checksum
  `a7d3bc58 → 2bd86118`, main-only SHA-256 `fb908ee6…`.

## Live RAM test 2 — plugin layer ran on the camera (2026-12-04)

Method as notes/19: fresh power-on, Wi-Fi `U_SHELL`, Menu open, one session. 24 memloads from
`make_ram_test_files.py`, `RY` (gap) first and `RH` (HLS trigger) last: all `status = 0x0000`
(`RM` needed one retry). Card: `E118MOD\LOOKS.BIN` (v0.36.1), `E118MOD\PLUGIN.BIN` (hello, 132 B).
Left the Menu, half-pressed once: **no crash; Color Creator looks worked as before.** Read-back
in the same session (`plugin_ram_check.py --commands`): `ZZ` (.bss), `I` and `0` (phyalloc
pools). `plugin_ram_check.py --dumps D:\` — **all PASS**:

| Check | Live value |
|---|---|
| port latch / LOOKS pack P | `1` / `0xa1470b80` (large pool) |
| `P+8160` attempted | `E11T` |
| `P+8168` accepted | `E11K` |
| plugin block B (header == PLUGIN.BIN) | `0xa1478c00` |
| `B+0x74` init ran | `RAN1` |
| `api_prop_get` → live PictureMode | `9` (Color Creator) |
| plugin saw `pl_api` / ABI word | `0x60404160` / `0x00020001` |

This is the first execution of code in the sec1→sec2 gap claim, of heap code run through the
cached alias, and of the `api_prop_get` thunk on this body. All runtime state stayed in the
heap; nothing was stored into image RAM.

## Remaining risks

- The gap claim is new code space: unreferenced statically, never yet executed on the camera.
  The RAM test is its first execution; a flash comes only after that and through the notes/21
  Track C ladder.
- `fread` into the heap from HLS_EVENT is the same path the LOOKS loader already uses live.
- Plugins are unrestricted code: CRC is integrity, not authenticity. Treat `PLUGIN.BIN` as a
  developer feature, like upstream (which shelved its own plugin UI work, not the loader).
