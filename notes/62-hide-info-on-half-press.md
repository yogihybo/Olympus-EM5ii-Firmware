# 62. Hide Info on Half-Press: what live view shows while the shutter button is half-pressed (L17b)

**Status:** 2026-12-31, all om-emu tests and the pre-flash checks pass for L17c, which is on 1.4 (L17a) and has not been on a camera. L17b, which differs only in keeping the distance bar in MF and Preset MF, was flashed 2026-12-31 on an E-M5 Mark II (test build): seems to work; which steps were tried is not recorded.

First built on 1.3.0 as *Info by half-pressing* with the values Normal, Off (now On) and No change (the INFO screen as it was; dropped): L15g, tested on an E-M5 Mark II, and L15n, with the exposure after a dial turn, not flashed. The bit for Off was the same; No change was `0x40`, which now reads as Off.

> **Since L17g (2027-01-02) the row has three choices: Off, In Image Only, In All Screens** (bits `0x20` / `0x40` = values 0, 1, 2). LocalToasty, on PR 13: sets up with the exposure or the level gauge on screen, then half-presses for a clear view to compose, so wants every screen cleared;
> the user wants Image Only alone. In Image Only is L17f's On. In All Screens is L17e's On: `ext_half` goes on without looking at INFO, picks layout 0 itself in state 3, and `half_bar` (back again) hides the distance bar on the standard screen. The Preset MF screen keeps its scale.
> The wording: "Image Only" alone could be read as "show only the image", so each choice starts with "In"; "Image Only Screen" is cut off in the picker and the row (some 14 letters fit). Help: "Half-press to hide info. / Hold and turn a dial / to see the exposure.", 66 letters (user: it must be clear on the feature and on the dial).
> Bit `0x40`, No change in the L15 test builds, now reads as In All Screens. On the camera since 2027-01-02 (below).

> **L17f (2027-01-01): On affects Image Only alone.** The user, after testing L17e: the fault is that information comes back on a screen meant to be clean; the other screens were chosen for their information and stay stock.
> `ext_half` leaves everything to stock unless the builder's own INFO value (`(4,sp)`, 3 = Image Only, which stock compares next) is Image Only. It no longer picks the layout itself. `half_bar` is gone: since L17e the bar isn't on Image Only (notes/29),
> and on the standard screen it stays during a half-press, as with Off. The dial's second of exposure is kept, on Image Only. Flashed 2027-01-01 and tested on the camera: works (lens not stated). Where the text below says every INFO screen, or that our bar hides, it is about L17b to L17e.

## What changes for the user

A new row in Custom Features, above Firmware: Off (default, stock) or On. With On every INFO screen looks like a clean Image Only while the shutter is half-pressed, without our distance bar, and the screen's own
information is back at once after the release. In stock, most of the readout stays on Image Only for 5 s.

- The focus frame and focus mark still appear with On.
- The distance bar goes in every focus mode. Up to L17b it stayed in MF and Preset MF.
- The camera counts as half-pressed all through the self timer's countdown and hides its own information; On hides our bar with it, until the picture.
- P, A, S, M, iAUTO, ART and SCN follow the setting. Movie and Photo Story have layouts of their own that never reach the hook, and stay stock.

## The setting

Id 2317 (`CF_HALF`), bit `0x20` of property `0x9192`. 2293-2297 are rows of Olympus's own menus (`verify_flash_ext.mjs` now checks our ids against them).
2298 and bit `0x10` are Reduce AF Hunting (notes/61).

## How stock does it

A half-press sets the app's state (`(0x615e78dc)` = its data, on the heap; state at +48) to 3 and, on release, to 4 for 5 s. Live view's builder `0x60ca0a39` (a3 = its object) works on a copy
made for each build: object + 1296, state at +24. From it the builder sets +936 (half-pressed) and +940 (the 5 s). It picks the layout (+1908) from the INFO setting, 0 = Image Only, and layout 0
shows the exposure only with one of the two flags.

## The hook

`0x60ca0e41` (5 bytes; `t_half` → entry 24, `ext_half`), where the layout is picked. With On, in state 3 or 4, the copy's state and +936 become 0. Then:

- In state 3 layout 0 as well; not in state 4: in the 5 s of state 4 the user may have gone to another screen.

Only the copy changes, so the camera's own state is stock and the dials work while half-pressed. `hud_dof.s` asks `half_bar` whether to hide our distance bar.

## A dial while half-pressed

The dials work while half-pressed, but with On nothing showed it. Now a click brings up stock's own half-press readout of Image Only for about a second.

- Every click reaches the half-press task's hook as an event, `0x02031902` (main) or `0x02031903` (sub), in both directions (om-emu). `ext_hls` sets `half_left` to 6. Values that change with the light send none.
- `ext_half` runs at each redraw, about every 0.2 s in om-emu, also while held. In state 3 it counts `half_left` down and leaves the state and +936 as stock has them, with layout 0. In any other state it clears it.
- A press clears it too, in `ext_hls`: a click made long before must not show the line, and om-emu does not redraw live view when idle.
- Two tasks use the word, so it is read and written uncached.
- 6 redraws are 1.0 to 1.1 s in om-emu. Not measured on the camera; its live-view tick runs at 6.6 Hz (notes/29), which would make it 0.9 s.

## Room

- **The first block:** `ext_init`'s copies into the second heap block are a table now (`copies`), the rows' texts and choices one packed list (`cf_rows`), and the two halves of `ext_subitems` one. 476 B are left; L17a left 28 B.
- **The stubs' cave** (`0x60d94ae8`) had no room for `t_half`. It and `t_sym` are in the bar's old fourth cave, `0x6064af00` (sec2, loaded before the hooks' sec4); 81 B are left there.
- **The menu tab** can draw seven rows. The cursor goes on to a second page, but the tab makes its rows once and puts the eighth on the first one's place (om-emu: *Firmware* over *Distance Bar*).
  Stock has no tab with more: Custom Menu's 11 are drawn by code of its own. So Looks Pack moved to the page Extra Look Packs, as *Slot 1* (notes/56).

`movhu (a2),a0` assembles without an error and is wrong on this CPU; `retfcheck.py` finds it.

## Tests

- `halfinfomenu.mjs`: the row, by the keys, and what it stores.
- `halfinfocheck.mjs`: Off and On on Image Only, basic, histogram and level, as whole frames: before, held, 1 s and 7 s after; the bar in each AF mode. L15g with Normal gave the same frames as L15f.
- `halfinfoops.mjs`: a series, the 12 s self timer, MENU while held (stock ignores it) and just after, INFO just after a half-press, the Fn lever.
- `halfinfodial.mjs`: a dial while half-pressed, on each INFO screen; how long, more clicks, the release, a click before the half-press, a change of light.
- `packsmenu.mjs`: the switches by the keys and the page with Slot 1. `verify_flash_ext.mjs` checks the seven rows' names and order.
- `verify_flash_ext.mjs` 63/63 and `preflash.py` pass; `retfcheck.py` as on L17a.
- The looks, My Looks, Film, list and P-MF tests beside L17a, in om-emu on Linux: the same results. Where a test fails, it fails on L17a too: `editcheck`, `listedit`, `savepacks`, `packnone` (they want other files on the card), `fixtest`, `previewtest`, `postest`, `landtest` (timing; not in every run).
- `sweeprun.mjs` was not run: it needs readings that are not in the repository. `focus.s` is unchanged.

**`halfinfocheck.mjs` and `halfinfodial.mjs` need a change to om-emu.** At `c679f51` a half-press on the E-M5 II doesn't open the picture sequence, so the exposure never shows on Image Only. The tests ran with the change on
[this branch](https://github.com/LocalToasty/om-emu/tree/e118-half-press-picture):
START_SHOOTING_PICTURE at S1, and END_SHOOTING_PICTURE at its release if no picture was taken.

To set the drive in a test, use the menu (Shooting Menu 1, last row): setting 2075 is only the list's group and always reads 0. 912 = 1 is a series, 0 = 1 with 87 = 12 the 12 s timer.

## On the camera

L15g, 2026-12-29, with On (then called Off): the focus frame and focus mark appear, the viewfinder follows the setting, the touch shutter takes a picture and the information comes back, Bulb, Live Time, HDR, High Res Shot and magnified view work, and the value is
kept after switching off and on.

**L17b**, 2026-12-31: seems to work. Not recorded: the exposure line after a dial, a power cycle.

**L17d** (L17c as 1.4.0-alpha.3), flashed 2027-01-01 by the maintainer: "generally ok"; which steps and lenses were tried is not recorded. Found: the distance bar doesn't follow INFO, an old fault of the bar (notes/29), fixed in L17e.

**L17g** (1.4.0-alpha.3), flashed 2027-01-02 by the maintainer, Panasonic 20 mm: In All Screens works with the histogram and the level gauge, Image Only is clean, a dial while half-pressed shows the exposure, the choice is kept after a power cycle.
First reported as a bug, the information not coming back after the release: INFO was on Image Only, where there is none. While half-pressed all screens look alike with In All Screens, so the README says to press INFO.
Not reported: the distance bar on the standard screen.

**Not recorded as tried:** a half-press with AF-ON; On together with Reduce AF Hunting.
