# `cc_profiles/` — firmware source, build and checks

The source of the E-M5 Mark II Caduceus port and the tools that build, check and camera-test it. For how the
port works, see [docs/TECHNICAL.md](../docs/TECHNICAL.md); to install it, see the [README](../README.md).

The firmware is built in layers, each on top of the last:

1. **The look engine** (up to L6h): `cc_stub.s`, built by `build.sh` and checked step by step by `flash_ladder.py`.
2. **Small steps** (L6i1 to L6n): the distance bar, white balance, UP on Color Creator and the wheel's MENU, one `make_*.py` each.
3. **The feature block** (L6o to now, L11b): [`ext/`](#the-feature-block-ext) and [`premf/`](premf/README.md), built by `ext/make_ext.py` on the L6n recipe.

## Build and check (host only, never flashes)

```bash
bash cc_profiles/build.sh                     # the look engine: assemble, patch, run its emulator checks
python -I cc_profiles/flash_ladder.py         # verify every flash-ladder step up to L6i1

python -I cc_profiles/ext/make_ext.py         # the current build: both blocks, the image and its recipe, into build/ext/
node cc_profiles/verify_flash_ext.mjs         # the blocks' loader
python -I cc_profiles/ext/preflash.py         # the update file, the ways back, and all pre-flash checks
```

Prerequisites are in [docs/TECHNICAL.md › Prerequisites](../docs/TECHNICAL.md#prerequisites); the steps in between are in
[Assemble, Patch & Verify Offline](../docs/TECHNICAL.md#assemble-patch--verify-offline). Every step that was flashed is in the [flash ladder](../docs/TECHNICAL.md#4-flash-ladder).

## The feature block (`ext/`)

Code that stays in the camera's own flash and is read into memory once live view is up ([The Feature Block](../docs/TECHNICAL.md#the-feature-block-l6o)). New code goes into the second part.

| File | Role |
| --- | --- |
| `block.s` | First part: header, entries and tables, the Custom Features menu; built together with the distance bar (`hud_dof.s`) and Preset MF (`premf/`) |
| `stubs.s` | What stays in the firmware image: a short jump into the block for each hook |
| `block2_load.s` | In the first part: loads the second |
| `block2.s` | Second part (L10a): header and entries |
| `lookinfo.s` | The look info panel, and the dials' names on the wheel |
| `edit.s`, `grain.s` | Changing a look's settings on the panel; the grain list |
| `ring.s` | The grey wheel on a look |
| `packs.s`, `packpage.s` | Extra look packs on the rear dial (L11b): loading and choosing; their menu page |
| `cf_icon.inc` | The Custom Features tab icon, our own drawing (`tools/make_cf_icon.py`) |
| `make_ext.py` | Builds both parts, the image and the recipe |
| `preflash.py` | Writes the update file and the ways back, and runs every pre-flash check |
| `ram_copy.s`, `session.py` | RAM test on the camera: stands in for the flash read; loads the test over U_SHELL |
| `emuload.mjs` | Loads the block into a running om-emu |

Emulator tests. They need a running om-emu (`<test> TOKEN BASE`, its token and address):

| File | Checks |
| --- | --- |
| `editcheck.mjs` | Changing every setting on the panel |
| `packscheck.mjs`, `packnone.mjs`, `packsmenu.mjs`, `packspanel.mjs` | Extra look packs: choosing and loading, no files, the menu page, the panel (`packcards.mjs` makes the test cards) |
| `tonecheck.mjs`, `graincheck.mjs` | Highlights, midtones and shadows; the grain list |
| `lookinfocheck.mjs` | The panel's values for every colour look and B&W stock, against `LOOKS.BIN` |
| `dialcheck.mjs` | The dials' names |
| `holdcheck.mjs` | How long the wheel stays open |
| `lookinfotest.mjs`, `wheelkeys.mjs` | Helpers: run a list of key presses on the wheel with screenshots; show what each key does there |

## The look engine

| File | Role |
| --- | --- |
| `cc_stub.s` | Half-press loader, look engine hooks, entry stubs, pool gate, `ap_post`, `fw_val`, plugin layer (parked) |
| `em5ii_cc.ld` | Linker script: where each section goes, and the firmware addresses the code calls |
| `build_and_patch.py` | Copies the PEN-F builder into place and patches the hook sites into a copy of the main image, per feature group |
| `build.sh` | One-command build plus the look engine's emulator checks |
| `verify_om_emu.mjs` | Emulator checks of the looks pipeline on the camera's real code (141 cases, image read-only, PEN-F parity) |
| `verify_stubs.mjs`, `verify_pool_hook.mjs` | Entry stubs and pool gate against stock |
| `verify_fwver.mjs` | The `4.1 CC` Firmware screen value |
| `verify_plugin.mjs`, `plugin_ram_check.py` | The parked plugin layer |

## The steps on top

| File | Role |
| --- | --- |
| `hud_dof.s`, `hud_bar_data.inc`, `build_hud_dof.py`, `verify_hud_dof.mjs` | The live-view distance bar (L6i1; in the feature block since L6o) and its emulator check |
| `make_wb_unlock.py`, `verify_wb_cc_rule.mjs`, `trace_wb_cc.mjs` | White balance in Color Creator (L6j): build, check, and the trace that found the lock |
| `make_l6k.py`, `l6k_up.S`, `l6k_hint.S` | UP opens the Color Creator wheel (L6k) |
| `make_l6l.py`, `l6l_arrow.S` | The arrow above the Color Creator icon (L6l) |
| `make_l6m.py`, `l6m_wheel.S` | MENU on the wheel keeps Color Creator (L6m) |
| `make_l6n.py`, `verify_rawedit_wb_rule.mjs` | White balance in RAW Data Edit's Color Creator (L6n) |
| `shot_bmp.s`, `shot_try.s`, `shot_img2.s` | Screenshot to `SHOTnnnn.BMP`, on a button set to *Screenshot* (in the build since L6h) |
| `build_shot.sh`, `verify_shot_bmp.mjs`, `shot_bmp_test.s`, `make_shot_ram_test.py` | The screenshot's build, its emulator check over real camera memory, and its RAM tests (notes/27) |

## Flashing, loader and recipe

| File | Role |
| --- | --- |
| `flash_ladder.py` | Builds and checks each step up to L6i1; writes an update file only with `--emit Lk --i-understand-brick-risk` |
| `make_patch.py` | Turns a camera-tested `flash_ladder.py` step into a user recipe, `patch/<step>.json`; later steps' build scripts write their own |
| `verify_updater.mjs`, `verify_updater_write.mjs` | Run the camera's own updater check on an update file; show what the updater would write |
| `flash_ext_loader.s`, `verify_flash_ext.mjs` | The feature block's loader and its emulator checks |
| `pack_flash_ext.py`, `test_pack_flash_ext.py` | Pack a block: header, relocations, CRC-32; its test |
| `build_flash_ext.sh`, `flash_ext_test.s` | The loader on its own with a small test block |
| `verify_bootloader.mjs`, `boot_choice.mjs` | Read-only analysis: which sections the camera loads at boot (notes/34), and what the bootloader starts (notes/50). Need your own dumps |

## Camera tests and research (RAM only or read-only, never flashed)

| File | Role |
| --- | --- |
| `ushell.py` | Guarded client for the camera's Wi-Fi debug shell |
| `make_ram_test_files.py` | Stages RAM test files for the SD card |
| `osd_screenshot.py`, `find_lv_frames.py` | Screenshots over Wi-Fi: dump and decode the OSD and live-view frames; find those frames in a memory scan (notes/25) |
| `hud_session.py`, `hud_read.py` | The distance bar's RAM test, and reading its results (notes/29) |
| `heap_session.py` | How much of its heap slots and image buffers the camera uses (notes/46, 52) |
| `flash_ext_probe.s`, `flash_probe_session.py` | Reads the camera's flash the way the block's loader does (notes/46) |
| `marker_check.py` | Reads back test markers in empty flash areas (notes/34) |
| `probe_pbcaller.s`, `make_pb_probe.py`, `verify_pb_probe.mjs` | Shows a label's caller chain on screen; found the playback look-name site (notes/26) |
| `probe_guievt.s`, `make_guievt_probe.py`, `verify_guievt_probe.mjs`, `evprobe_session.py`, `read_evprobe.py` | Logs every GUI event, to find a steady one that can drive live readouts (notes/25 I) |
| `gui_font.py`, `gui_images.py`, `lv_text.py` | Decode the camera's UI font and pictures from your own files; draw text in the live-view style (notes/29, 30) |
