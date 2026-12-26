# 57. A screen of our own for the looks, instead of the wheel (2026-12-26, prototype question only)

Why: the user wants a list of names (list left, settings right) in place of the Color Creator ring. Two ways: hide the ring on the wheel's screen, or a
new screen, as the Preset MF one (state `0x0205`, panel 240; notes/45 §14-18). D = read in the code, X = seen in om-emu (build L11b), ? = open.

## Result: a new screen can do it
- **The wheel does nothing special with a dial (X):** one write of setting 617 or 618 (`0x602a6050`, two property writes behind it), the name, and one draw of the ring
  (`0x602e119a`).
- **The same write from state `0x0205` gives the same (X):** 617 / 618 = 9 / 0, then 4 / -1; the properties the picture side reads (59633, 59657) follow each time, the
  screen stays, MENU goes back to live view and the choice stays. The ring's start, draw and end are never called there, so there is nothing to hide.
- **Keys (D):** both dials, the arrows, OK, MENU and INFO are among parent 2's 35 codes. The bin (`0x9016`) and OK held (`0x903e`) are not, so the wheel never gets them;
  codes can be added to our copy of the table, as three were for Preset MF.
- **Free panel slots (D):** about 100 (notes/45 §15).

Hiding the ring was not tried further. It would be: transparent instead of grey in `ring.s`, but the marker and the dots (`0xb3`, `0xb4`) are shared with slot 0.

## Open (?)
- Live view following the choice, and how fast: only the camera can show it (om-emu does not render looks).
- How the screen opens: UP in the picture mode bar is ours; the Multi Function button opens the stock wheel, and also switches the picture mode to Color Creator.
- Slot 0: stock Color Creator still needs its wheel, e.g. as the list's first entry.
- In the test the picture mode setting (`0x6f`) read 9 on the wheel although 21 was set before; not followed up. On our screen it was set to 21 by hand.
