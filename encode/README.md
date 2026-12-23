# Re-encode a patched block into a flashable update

`repack.py` turns a patched decoded block back into an Olympus **OE** container
update image. The transform is a byte-exact inverse of the decode step
(manifest `roundtrip_identical: true`).

> ⚠️ **This writes update-image bytes, nothing else — it never flashes.**
> Flashing a bad main image can hang the camera. Our updates hold only the main
> firmware and never write the bootloader's part of the flash
> ([`notes/11`](../notes/11-updater-erase-scope.md)), and every step in the
> [flash ladder](../docs/TECHNICAL.md#4-flash-ladder) was flashed this way. But
> recovery from a main image that doesn't start (hold **OK** while switching on, with the
> file in `DCOLYMP`) has not been proven on a camera ([`notes/50`](https://github.com/yogihybo/Olympus-EM5ii-Firmware/blob/release-1.2/notes/50-bootloader-load-addresses.md)).
> Only flash an image that has passed every check.

## Files
| file | purpose |
|---|---|
| `repack.py` | puts a patched block back into an update file, and checks the round trip |
| `extract.py` | the other way: decodes every block of an official update file (needed once before building, see [Prerequisites](../docs/TECHNICAL.md#prerequisites)) |
| `build_variants.py`, `verify_variants.py` | the empty-space test images of [`notes/34`](../notes/34-empty-space-load-test-plan.md), and their safety checks. That question is closed; not used in the build |

## Verify (writes nothing)
```
python -I encode/repack.py \
  --image   firmware/OLY_E_118_4100_0000_0000.BIN \
  --patched cc_profiles/build/00_0100_40300020.cc.patched.bin \
  --block 0
```
Prints: original round-trip OK, the block map, how many payload bytes changed,
that all encoded changes are localized to block 0, the checksum before/after,
and the SHA-256 of the main-only and full images.

## Produce an update image (opt-in)
```
python -I encode/repack.py \
  --image firmware/OLY_E_118_4100_0000_0000.BIN \
  --patched cc_profiles/build/00_0100_40300020.cc.patched.bin \
  --out-main encode/build/E118_main.bin \
  --i-understand-brick-risk
```
- `--out-main` = **block 0 only** (~21.4 MB); smallest change, touches only the
  main component. `--out-full` = all 4 blocks (89.5 MB).
- Nothing is written without `--i-understand-brick-risk`.

## Put it on the card (camera-tested, notes/23)
- Folder **`DCOLYMP`**, file **`E1184100.BIN`**, the only `E118*.BIN` there. The E-M5 II accepts a
  main-only (block 0) package.
- Battery fully charged, camera off: **hold OK and switch on**. The light stays steady for about 20 s while
  the update is written, then blinks about twice a second when it is done.

## How it works
`parse()` splits the container, de-scrambles and checksum-verifies each block.
`replace_payload()` swaps a same-sized payload and recomputes the additive
`sum32` checksum into the trailer. `reconstruct()` re-scrambles and concatenates.
The container transform/checksum is a minimal re-implementation of
`oly_fw_analysis/tools/oly_container.py` (Copyright 2026 fishku, Apache-2.0;
transform credited to Altsoph & mx3, CHDK thread 2471), vendored with
attribution so this tool is self-contained.

## Where it is used
[`cc_profiles/flash_ladder.py`](../cc_profiles/flash_ladder.py) wraps each ladder step's patched block with
these functions (and checks it with the camera's own updater in the emulator),
[`cc_profiles/ext/preflash.py`](../cc_profiles/ext/preflash.py) does the same for the current build, and
[`em5ii_patch.py`](../em5ii_patch.py) uses them to build the user's update file.
