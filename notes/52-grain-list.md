# 52. Grain for one look, from the look info panel (2026-12-23)

Branch `ext-block2`, step L8a (1.3.0-dev). **Flashed 2026-12-23 (update `e7bd96625ed78107...`): the list changes the grain of photos** (below). `Default` is taken and kept in the menu (U; no photo yet). Not yet seen on the camera: B&W, bloom looks, the grey wait.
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
(8 in pool mode 1, 3 in mode 2). No photo in work = **no bit in use at all**, which is also stock's own condition for changing the pool (`0x605322c6`, `0x60533407`: free count
against total).

**On the camera (2026-12-23, L7b, Panasonic 20/1.7, RAW+JPEG, X):** 100 reads in 203 s (`cc_profiles/heap_session.py`; the files in build/heap_2026-12-23). At rest the word was 0 in all
87 idle reads, so live view holds nothing. In the bursts 1 or 2 units, back to 0 within about 14 s. +0x40 was `0xff0` throughout: a fixed mask, not a
count. One read in a burst was `0xff3`: photos do take the effects' 8 units too. The first version ignored those 8 and could have called that moment idle had the photo's own unit been
given back first; now any unit counts as busy.

**If the test is wrong on the camera** (say live view holds a unit), the choice stays grey and grain does not change. Nothing else happens.

## Tests (om-emu)

`ext/graincheck.mjs` ALL PASS: the keys, every way out of the list, only that slot's byte written, the next slot untouched, a photo in work (the pool's bits set by hand): grey and waiting,
still waiting with only the effects' 8 units in use, written from live view once every unit is free; Default restores the pack byte for byte; B&W; slots without a look; the panel hidden. `lookinfocheck`, `levertest`, `taketest`, `followtest` ALL
PASS; `verify_flash_ext.mjs` 57/57; `preflash.py` ALL PASS (update `e7bd96625ed78107...`).

## To see on the camera

1. (done) The pool's words during a movie: below.
2. The grain of a photo with Off, Fine, Film and Default on one look (the flat-tile measure of notes/24), one with bloom among them, and a B&W stock.
3. A choice made right after a burst: grey, then yellow.

## Movies: heap and buffers (2026-12-23, L7b, Panasonic 20/1.7, X)

100 reads in 244 s, none failed, while three clips were recorded (PC230171-173.MOV) and one played back (build/heap_movie_2026-12-23).
- **Heap:** 21 of 43 slots at rest, 22 while recording, 24 at two moments. The longest free run was 7, and 6 around the playback; block 2 needs 2.
- **Image pool:** in-use word 0 in all 100 reads, so recording takes no unit and the test above does not see it. A grain choice made or still waiting during a recording would be written then.
  Whether a movie reads the grain byte is not known: do not change grain while recording until that is checked.

## Camera: the grain of photos (2026-12-23, L8a, Panasonic 20/1.7, X)

Three RAW+JPEG shots of one scene on one look, a different grain for each, f/2, 1/80 s; ISO 200, 200, 250 (the framing moved a little). Grain = RMS of
(pixel - its 9x9 mean) in luma, the median over the same 372 flat 64 px tiles. Not the same filter as notes/24, so not comparable with its numbers.

| Photo | Grain | p10-p90 |
|---|---|---|
| PC230174 | 10.15 | 10.04-10.22 |
| PC230175 | 5.51 | 5.31-6.22 |
| PC230176 | 0.78 | 0.42-2.00 |

By the pictures: Film, Fine, Off, in that order; the user has not said which was which.

**While photos are still being written (U):** OK in the SCP does not open the Color Creator wheel until the camera has finished. The user saw the same with the picture mode submenu on
alpha 2 and remembers it from stock; not traced in the code. So the grey wait will seldom be seen; it stays as a guard.

## The wheel closed on the first RIGHT: its own timer (L8b, 2026-12-23)

**Camera (U, L8a):** the first RIGHT for the Grain list went back to live view, later ones worked; the user confirmed it is the panel's timer.

**Cause (X, D):** GUI timer 500, 8000 ms, closes the wheel. Stock starts it again on every key or dial its handler gets (`0x60c99bd1`, `0x60c99c52` -> `0x60cedbb0(id, ms)`)
and on event `0x9749`, which comes about a second after the wheel opens. INFO and the list's keys never reach that handler, so the 8 s ran on while the panel was read. L7b (alpha 2) has
the same limit for reading the panel. The GUI timers: 10 of 28 B at `0x615e833c` (+0 in use, +4 start, +20 u16 id, +24 period).

**Now (`li_hold`, `li_stay` in `ext/lookinfo.s`):** while the panel shows, 60 s from the last key or dial, and from opening; with it hidden, on a slot without a look, and on the other
Multifunction screens, the stock 8 s. Closing the wheel stops the timer, as in stock. `0x60cedbb0` uses d2 and d3: call it with `[d2,d3],12` (without them the handler returned a wrong
state and om-emu stopped on the next dial turn; never on a card).

**Tests (X):** new `ext/holdcheck.mjs` ALL PASS (the timer's period after every key; 8.4 s hidden and 61 s showing waited out; 20 s of reading, then RIGHT opens the list); `graincheck` 28,
`lookinfocheck` 12, `levertest`, `taketest`, `followtest`, `preflash.py` (57/57) ALL PASS. Update `c8999b93405de53b...`. **Flashed 2026-12-23: RIGHT opens the list, and the wheel stays open past 8 s with the panel showing (U).**
