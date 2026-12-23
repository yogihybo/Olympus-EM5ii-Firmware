# `cc_profiles/` — firmware source, build and checks

The source of the E-M5 Mark II Caduceus port and the tools that build, check and camera-test it. For how the
port works, see [docs/TECHNICAL.md](../docs/TECHNICAL.md); to install it, see the [README](../README.md).

## Build and check (host only, never flashes)

```bash
bash cc_profiles/build.sh                 # assemble, patch, run every emulator check
python -I cc_profiles/flash_ladder.py     # verify every flash-ladder step
```

Prerequisites are listed in [docs/TECHNICAL.md › Prerequisites](../docs/TECHNICAL.md#prerequisites).

## Files

| File | Role |
| --- | --- |
| `cc_stub.s` | All added code: half-press loader, look engine hooks, entry stubs, pool gate, `ap_post`, `fw_val`, plugin layer (parked) |
| `em5ii_cc.ld` | Linker script: where each section goes, and the firmware addresses the code calls |
| `build_and_patch.py` | Copies the PEN-F builder into place and patches the hook sites into a copy of the main image, per feature group |
| `build.sh` | One-command build plus every emulator check |
| `flash_ladder.py` | Builds and checks each ladder step; writes an update file only with `--emit Lk --i-understand-brick-risk` |
| `make_patch.py` | Turns a camera-tested ladder step into the user recipe `patch/<step>.json` |
| `verify_om_emu.mjs` | Real-ISA emulator checks of the looks pipeline (141 cases, image read-only, PEN-F parity) |
| `verify_stubs.mjs`, `verify_pool_hook.mjs` | Entry stubs and pool gate against stock |
| `verify_fwver.mjs` | The `4.1 CC` Firmware screen value |
| `verify_plugin.mjs`, `plugin_ram_check.py` | The parked plugin layer (L7) |
| `ext/` | The feature block. First part (L6o): `block.s` (header, entries, tables), `stubs.s` (what the image keeps), `block2_load.s` (loads the second). Second part (L10a): `block2.s`, `lookinfo.s` (look info panel, dial names), `edit.s` and `grain.s` (changing a look), `ring.s` (grey wheel). Build and checks: `make_ext.py`, `preflash.py` (update file and all pre-flash checks), `emuload.mjs`, `ram_copy.s`, `session.py` (RAM tests), and the om-emu tests `editcheck`, `tonecheck`, `graincheck`, `dialcheck`, `lookinfocheck`, `holdcheck` (`.mjs`) |
| `premf/` | Preset MF ([README](premf/README.md)) |
| `flash_ext_loader.s`, `verify_flash_ext.mjs` | The block's loader and its emulator checks |
| `verify_updater.mjs` | Runs the camera's own updater check on an update file |
| `make_ram_test_files.py` | Stages zero-flash RAM test files for the SD card |
| `probe_pbcaller.s`, `make_pb_probe.py`, `verify_pb_probe.mjs` | RAM-only probe (never flashed) that shows a label's caller chain on screen; found the playback look-name site (notes/26) |
| `shot_bmp.s`, `shot_bmp_test.s`, `shot_try.s`, `build_shot.sh`, `verify_shot_bmp.mjs`, `make_shot_ram_test.py` | Screenshot to `SHOTnnnn.BMP` (live view + OSD), not yet in the flash build; emulator check over real camera memory; RAM test 1 build (Fn2 set to Off, notes/27 §6a) |
| `probe_guievt.s`, `verify_guievt_probe.mjs`, `make_guievt_probe.py`, `evprobe_session.py`, `read_evprobe.py` | RAM-only probe (never flashed) that logs every GUI event, to find a periodic driver for live readouts (notes/25 I) |
| `ushell.py` | Guarded client for the camera's Wi-Fi debug shell |
| `osd_screenshot.py` | Screenshots over Wi-Fi: dumps the OSD and live-view frames (`--capture`) and decodes them into PNGs |
| `find_lv_frames.py` | Finds live-view frames (YCbCr 4:2:2, 3,840 B rows) in a memory scan; found the frame addresses (notes/25) |
