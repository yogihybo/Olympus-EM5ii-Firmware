# 52. Grain for one look, from the look info panel (2026-12-23)

Branch `ext-block2`, step L8a (1.3.0-dev). **Works in om-emu; not flashed. Whether a photo gets the grain has not been seen**: om-emu runs no image processing.
Tags: X = seen in om-emu, D = from the disassembly, U = the user's decision.

**Decision (U):** grain may be overridden if it is done from our own panel, with the arrow keys and a small menu. Not on the rear dial.

## What it does (`ext/grain.s`, in the second block)

With the panel showing, the Grain row has a bar and an arrow. RIGHT opens a list: Default, Off, Fine, Film. UP / DOWN choose, OK takes it, LEFT, MENU or INFO leave
it. A dial leaves it and turns the wheel. With the panel showing the arrows no longer turn the wheel (the dials do); with it hidden, or on a slot without a look, they do.

- Per slot, colour and B&W, until the camera is turned off. A choice shows with a `*`, as upstream marks a changed look; "Default" takes it back.
- The choice is written to byte 24 of the look's record in the loader's heap copy of `LOOKS.BIN` (B&W: the stock's record beside it). Every place in the engine that asks for grain
  reads it there: allocation, work list, combiner, and the noise filter (Fine -> Low, Film -> Off). **The file is never written**, and no code in the image changed.
- The wheel takes the release of a press we took (`gr_eat`), so the OK that closes the list does not close the wheel.

## Only while no photo is in work

One photo's processing reads that byte at several points (D). Off after the work list was made but before the allocation, which follows it at once, would leave the grain step
with no tile (`0x604b0968` does not check for 0). Any change in between could put two kinds of grain in one photo. So a choice waits (`gr_pend`, tried again on every GUI
message, from live view too) and shows grey until it is written.

**The test:** the image buffer pool `rec_main_buff_pool` at `0xa1c2916c` (D): 12 units of 24.6 MB; +4 = a bit per unit in use, +0x40 = the units kept for the effects' memory
(8 in pool mode 1, 3 in mode 2). No photo in work = no bit in use but those kept. Stock refuses to change the pool on the same condition (`0x605322c6`, `0x60533407`: free count
against total). In om-emu in Color Creator the kept bits read `0xff0`, as worked out (X).

**If the test is wrong on the camera** (say live view holds a unit), the choice stays grey and grain does not change. Nothing else happens.

## Tests (om-emu)

`ext/graincheck.mjs` ALL PASS: the keys, every way out of the list, only that slot's byte written, the next slot untouched, a photo in work (the pool's bits set by hand): grey and waiting,
written from live view once it is done; Default restores the pack byte for byte; B&W; slots without a look; the panel hidden. `lookinfocheck`, `levertest`, `taketest`, `followtest` ALL
PASS; `verify_flash_ext.mjs` 57/57; `preflash.py` ALL PASS (update `4e745b9b862e7a98...`).

## To see on the camera

1. The pool's words at rest in live view and during a burst (`file memdump` of the sector `0xa1c29000`), with the heap's (`0xa1c15c00`, notes/46).
2. The grain of a photo with Off, Fine, Film and Default on one look (the flat-tile measure of notes/24), one with bloom among them, and a B&W stock.
3. A choice made right after a burst: grey, then yellow.
