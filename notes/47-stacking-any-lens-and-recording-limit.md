# 47 — Focus stacking with any lens, and recording past 29 minutes (L6x)

**Replaced by the Custom Features menu (L7a, 1.2.0-alpha.1, [notes/49](49-custom-features-menu.md)):** both are now rows there, off by default, made with hooks instead of the 6 bytes below. L6x was never flashed; its
build script changes and its test `stacktest.mjs` were not kept. This note stays for what was found about the lens check, the recording limits and heat. Camera results are in notes/49.

Date: 2026-12-20. **Built as L6x (= L6w + these 6 bytes), checked in om-emu; not flashed.** Background: notes/25 (B1, B2, "Suggested order").
D = read in the code or bytes, R = reported by others, X = run in om-emu, I = inferred.

## The edits (stock 4.1, main block; base `0x60021020`)

| # | Address | Stock | New | What it does |
|---|---|---|---|---|
| 1 | `0x60413af5` | `c8 07` | `cb cb` | focus stacking: removes `beq 0x60413afc`, which refuses a lens that isn't on the list at `0x605e3c30` |
| 2 | `0x60555886` | `cc 06` | `90 7e` | recording types 3 and 6: 1740 s -> 32400 s |
| 3 | `0x6055588c` | `20 1c` | `90 7e` | recording type 4: 7200 s -> 32400 s |

6 bytes, no code space, no hook. L6w holds the stock bytes at all three places and no edit of ours touches them (D).

**Evidence.** Found in the code first; then the 4.1 file from the mu-43 thread
[Modified firmware, looking for users](https://www.mu-43.com/threads/modified-firmware-looking-for-users.99804/) (SHA-256 `f07cd122c7273d46…`) was compared with stock as data.
Its only differences are these 6 bytes and the block checksum (D). The thread reports stacking working on E-M5 IIs with the modified firmware (R).
That file is not used, kept in the repository or flashed: it lacks everything of ours.

## Focus stacking

- `0x60413a8e` (`fcs_check_focus_stacking_enable`): first `0x604138f8`, then the lens's 4 identity bytes (record +576) against the list.
  `0x604138f8` wants a lens that is present, has electronic focus and isn't an adapted Four Thirds one (`0x6015267a`), with a lens flag clear (`0x6014d76a`, its meaning not decoded), and that
  `0x6014d59b` doesn't exclude: by identity it excludes the Panasonic 3D 12.5mm (`2 11 10`) and one lens of maker 6 (`6 01 10`), and any lens while `0xa1c0037a` is 1 (not decoded).
  Edit 1 keeps the first test and drops the second. Its only caller `0x602eb0ce` serves all three users (`0x606ecc31`, `0x6076f020`, `0x60772043`) (D).
- **Focus bracketing asks the same `0x604138f8`** (`0x602e9407`, `Get_Focus_Bracket_Set_State`) (D). So a lens that offers Focus BKT on stock should offer stacking after the edit (I):
  this can be checked on the camera before any flash.
- Reported (R, pages 1-5 of 39): Olympus 45mm F1.8 (body not stated), Panasonic 20mm F1.7 I and 14-45 (E-M1 Mark I), Olympus 12-50 (E-M5 II) work. Panasonic 14-42 and Olympus 12mm not mentioned.
  Four Thirds lenses on an adapter stay greyed out; an adapted Canon EF lens on an E-M1 Mark II got as far as "error at combine".
- Open: how well the focus steps suit a lens that isn't on the list; what stacking does when started in P-MF (P-MF's own code holds the focus; not traced).

## Recording

- `0x60555875` returns the time by type; reached from `0x60555855` and `0x605541c3` (D). Which menu settings types 3, 4 and 6 are isn't traced.
- **Not 9 hours.** A recording is split into files of at most 4 GB and stops after 5 of them; the thread's file leaves that alone. Full HD there (R, E-M5 II):
  All-Intra 36 min, Super Fine 54 min, Fine 1 h 34 min, Normal 2 h 39 min (the last two estimated).
- **Heat.** The firmware has temperature events of its own, apart from the recording time: `OLY_TEMPERATURE_UP`, `OLY_TEMPERATURE_HIGH`, `OLY_CCD_TEMPERATURE_OVER`, `getTemperatureState`,
  `warningTemperatureHigh`, and the message "Internal camera temperature is too high. Please wait for cooling before camera use." (D). So heat is watched separately, not by the 29 minutes (I).
  That it ends a recording in time isn't traced: attend the first long one.

## Build and checks (2026-12-20, X unless tagged)

- `cc_profiles/ext/make_ext.py` `EDITS`, step **L6x**. Image `0a99ec6145ce786a…`, update `5bfe2beb88dc6fd3…`.
- `preflash.py`: all pass. Outside the feature block only these 6 bytes differ from L6w, and the block is L6w's.
- `cc_profiles/premf/stacktest.mjs`, stock bytes and ours in turn: stock offers stacking only with the listed lenses; ours with every lens that offers focus bracketing (an unlisted Olympus,
  the Panasonic 12-32, 14-42 II and 20mm by identity). Both refuse the 3D lens, an adapted Four Thirds lens and no lens. Recording time for types 3, 4, 6: 1740, 7200, 1740 -> 32400 for all.
- P-MF tests: `postest`, `followtest`, `taketest`, `lensdroptest`, `touchtest`, `touchshoottest`, `levertest`: all pass.
- **What this doesn't show:** no stack was taken or combined and no movie recorded: om-emu has neither focus nor sensor. Only the camera can show those.
- The recipe goes to `patch/` once flashed and passed. Kept out of 1.1.2 while the Panasonic 12-32mm is being tested (issue 4).

## Camera tests

1. **Before flashing:** is Focus BKT offered with each lens (Panasonic 14-42 and 20mm, Olympus 45mm and 12mm)? Is Focus Stacking greyed out?
2. Stacking with each lens: a composite JPEG is saved, and it is sharper front to back than a single frame. Note the step setting, and any error text.
3. Stacking started from S-AF and from P-MF; afterwards P-MF, the distance bar and the looks still work.
4. Recording past 29 minutes, indoors, attended, on a full battery: note the quality, the time it stopped, any warning, and whether the files play and join up.

**Going back:** flash L6w again ("back to" folder), or stock.
