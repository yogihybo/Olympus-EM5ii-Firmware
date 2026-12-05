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
these functions (and checks it with the camera's own updater in the emulator), and
[`em5ii_patch.py`](../em5ii_patch.py) uses them to build the user's update file.
