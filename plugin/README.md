# E-M5 II plugins (`PLUGIN.BIN`)

> **Not in the released firmware.** The plugin layer was tested in the camera's memory only and has been parked since
> 2026-12-05 (step L7 in [`notes/23`](../notes/23-flash-ladder.md)). A `PLUGIN.BIN` on the card does nothing: the firmware runs no code from the card.
> New features go into the [feature block](../docs/TECHNICAL.md#the-feature-block-l6o) instead.

Test plugin and packager for the E-M5 II (`0x1180`, fw 4.1) port's SD plugin layer
(`cc_profiles/cc_stub.s` section `.plug`; design and ABI in
[`notes/22-sd-patch-loader.md`](../notes/22-sd-patch-loader.md)). The layer follows upstream
caduceus-ep7's E-P7 plugin loader. With the layer in memory, on the first half-press after `LOOKS.BIN` loads, the port
reads `C:\E118MOD\PLUGIN.BIN` into an 8 KiB heap block, checks it, and calls `init` through the
block's cached alias. Nothing is written into the firmware image.

## Files
| file | purpose |
|---|---|
| `test_plugin.s` | "hello" plugin: checks the ABI, reads PictureMode via `api_prop_get`, writes `RAN1` + results into its own block |
| `plugin.ld` | links at 0x20 so `label == file offset` (runtime address = `B + label`) |
| `pack.py` | prepends the 32-byte header (`E118`, CRC-32, ABI 1, fw id `0x11800401`, size) and runs the loader's checks |
| `build.sh` | assemble → link → assert no relocations → objcopy → pack |

The earlier colour-plugin experiment (old, never-run ABI) is on the `archive/legacy-plugin-master` branch.

## Build
```
bash plugin/build.sh        # -> plugin/build/PLUGIN.BIN (gitignored), 132 B
```
`cc_profiles/build.sh` runs this and then `cc_profiles/verify_plugin.mjs` (om-emu, image
mapped read-only). `cc_profiles/make_ram_test_files.py` stages it as `E118MOD/PLUGIN.BIN`.

## Rules for plugin code (from upstream `docs/PLUGINS.md` §4)
- Position-independent: reach your own data through `d0 = B` only.
- Firmware only through the API table in `a0` (`calls`), after checking ABI and count.
- No file, flash, settings or updater calls. Keep `d2, d3, a2, a3` and the stack; return quickly.
- Never store into the firmware image. Keep state inside `B`.
