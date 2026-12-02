# Re-encode a patched block into a flashable update

`repack.py` turns a patched decoded block back into an Olympus **OE** container
update image. The transform is a byte-exact inverse of the decode step
(manifest `roundtrip_identical: true`).

> ⚠️ **This writes update-image bytes, nothing else — it never flashes.**
> Flashing a bad main image can hang the camera. Recovery (hold **OK** while
> booting, with the file in `DCOLYMP`) depends on the **bootloader being intact**
> and is not established by this repo. The update contains no bootloader block,
> so a main flash *should* leave the bootloader alone — confirm the updater's
> erase scope first. Review independently before ever flashing. See
> `../notes/09-encode-and-flashing.md`.

## Verify (writes nothing)
```
python -I encode/repack.py \
  --image   firmware/OLY_E_118_4100_0000_0000.BIN \
  --patched stub/build/00_0100_40300020.decoded.patched.bin \
  --block 0
```
Prints: original round-trip OK, the block map, how many payload bytes changed,
that all encoded changes are localized to block 0, the checksum before/after,
and the SHA-256 of the main-only and full images.

## Produce an update image (opt-in)
```
python -I encode/repack.py \
  --image firmware/OLY_E_118_4100_0000_0000.BIN \
  --patched stub/build/00_0100_40300020.decoded.patched.bin \
  --out-main encode/build/E118_main.bin \
  --i-understand-brick-risk
```
- `--out-main` = **block 0 only** (~21.4 MB); smallest change, touches only the
  main component. `--out-full` = all 4 blocks (89.5 MB).
- Nothing is written without `--i-understand-brick-risk`.

## Put it on the card (from the firmware's own strings)
- Folder **`DCOLYMP`**, filename pattern **`E118????.BIN`** (e.g. `E1184100.BIN`
  for v4.1 — confirm the digits against a real OM-System E-M5 II SD update).
- Copy the file into `DCOLYMP`, insert the card, **boot while holding OK**; the
  AF-assist LED lights when the install begins.

## How it works
`parse()` splits the container, de-scrambles and checksum-verifies each block.
`replace_payload()` swaps a same-sized payload and recomputes the additive
`sum32` checksum into the trailer. `reconstruct()` re-scrambles and concatenates.
The container transform/checksum is a minimal re-implementation of
`oly_fw_analysis/tools/oly_container.py` (Copyright 2026 fishku, Apache-2.0;
transform credited to Altsoph & mx3, CHDK thread 2471), vendored with
attribution so this tool is self-contained.

## Full pipeline
```
stub/build.sh        # patch block 0 with the loader stub
plugin/build.sh      # build + package PLUGIN.BIN for the card's DCOLYMP? no:
                     #   PLUGIN.BIN goes in C:\E118MOD\ (loader path), the
                     #   UPDATE image goes in DCOLYMP\ (flasher path)
encode/repack.py …   # re-encode the patched block -> update image
```
