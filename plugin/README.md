# Test plugin + packager

A minimal position-independent plugin for the E-M5 II SD loader (`../stub/`) and
the packager that wraps any plugin into a loader-accepted `PLUGIN.BIN`.

## Files
| file | purpose |
|---|---|
| `test_plugin.s` | PIC proof-of-life plugin: writes `C:\E118MOD\RAN.TXT` + a trace line |
| `plugin.ld` | links at 0x20 so `label == file offset` (runtime addr = `B + label`) |
| `pack.py` | prepend the 32-byte header, compute CRC-32, run the loader's checks |
| `build.sh` | assemble → link → assert PIC (no relocations) → objcopy → package |

## Build
```
bash plugin/build.sh        # -> plugin/build/PLUGIN.BIN  (gitignored)
```
Copy `PLUGIN.BIN` to `C:\E118MOD\PLUGIN.BIN` on the card. Needs the mn10300-elf
toolchain (notes/07). The built plugin is 136 B of code → **168 B** `PLUGIN.BIN`.

## How the plugin works
Entered by the loader as `init(a0 = api_table, d0 = B)` via `calls`. It is pure
PIC:
- **Own data** (path/mode/message strings) is reached as `B + label` (`d0` is
  the uncached block base). Linking at 0x20 makes `label` equal the file offset.
- **Firmware** is reached only through the api-table helper thunks: it reads a
  pointer at `(offset, a0)` and calls it with a bare `calls`. No absolute
  self-references, so `build.sh` asserts the ELF has **zero relocations**.

On run it calls `api_trace` (debug buffer, always safe), then
`api_fopen("C:\E118MOD\RAN.TXT","wd")` → `api_fwrite("E118 plugin ran\n")` →
`api_fclose`, and returns `d0 = 0` (accept). **Proof of life** = the file
`RAN.TXT` appears on the card after the first half-press.

## PLUGIN.BIN format
See `../stub/README.md` ("Plugin binary format"). `pack.py` fills magic `"E118"`,
`fwid = 0x11800401`, `size`, and the zlib CRC-32 over `[8..size)`, then re-runs
the loader's exact validation as a self-test (`loader self-check: PASS`).

## Writing your own plugin
Keep it PIC (data via `B`, firmware via the api thunks only), ≤ 16 KB incl. the
32-B header, enter at `init(a0=api, d0=B)`, return with `rets` and `d0 = 0` to be
accepted. Assemble/link exactly like `test_plugin.s`, then
`python plugin/pack.py --code <raw.bin> --out PLUGIN.BIN`.

> ⚠️ Running a plugin still requires the patched firmware on the camera, which
> is a separate, un-performed, bricking-risk step (see `../stub/README.md`).

## COLOR plugin — multi-profile picture-mode looks (notes/12, notes/15)
The real feature plugin: several named COLOR profiles selected from the native
picture-mode menu, driven by an **SD-editable profile pack** (edit profiles, no
firmware rebuild).

| file | purpose |
|---|---|
| `color_plugin.s` | the plugin: selector hook (`0x604df2b6`) + string-getter hook (`0x60c012cb`); walks the pack |
| `profiles.json` | **edit this** — the profiles (name, carrier mode, label id, 12 saturation values) |
| `profile_pack.py` | the `PCPK` pack format (`build_pack`/`parse_pack`) |
| `pack_color.py` | injects the PEN-F builder locally + appends the pack + writes the loader header |
| `color_build.sh` | assemble → assert PIC → objcopy → pack (`-> build/COLOR_PLUGIN.BIN`) |

```
bash plugin/color_build.sh                 # needs your decoded PEN-F 3.1 main
python -I emulate/color_install_test.py    # install-safety emulation (27/27)
```
PEN-F builder bytes are injected locally and never committed; `profiles.json`
(names + saturation) is ordinary committed data. Still un-flashed.
