# 55. Every setting of a look can be changed on the look info panel (2026-12-23)

Branch `look-edit`, step L10a (1.2.0-alpha.3). **Flashed 2026-12-23: the user reports that the editing works well and that all settings seem to take effect in live view.** Photos PC230191-198 (01: Velvia, Panasonic 20mm f/1.7 at f/2, ISO 200) show changed values reach the JPEG: 192 has a glow around the lamp that 191 has not (its edge is the sharper of the two, so not focus), and 194-198 are nearly without colour against 193 (mean saturation 47-60 against 182 of 255). Velvia's own record has no glow. The exact settings of each photo were not noted. **The user reports the rest went well too:** grey then yellow after a burst, the file's values after a power cycle, another look unchanged, the menu, P-MF. L10a has passed. Update file `4f317dd6fcc56c69...`; way back = L9d `a4dc1d1a69c9d870...`.
Tags: X = seen in om-emu, D = from the code, U = the user's decision.

**Decision (U):** all five settings that were left (WB shift, both tints, glow, B&W filter, saturation) go into alpha 3. As before: per slot, lost at power off, `LOOKS.BIN` never written.

## What it does (`ext/edit.s`, was `tone.s`; keys and grain list in `ext/grain.s`)

UP / DOWN move the bar over all rows (9 for a colour look, 7 for B&W; it starts on the first). RIGHT opens the row. OK keeps; LEFT, MENU, INFO or a dial put the old value back.

| Row | UP / DOWN | Second part (RIGHT, LEFT goes back) |
|---|---|---|
| Saturation | all 12 colours by one, each stopping at -5 / +5; the row shows the average, the bars all of them | - |
| Glow (colour) | Off, Bloom, Halation, Clarity | strength 1..5; from Off it starts at 3 |
| WB shift (colour) | A-B -7..7 | G-M -7..7 |
| Highlights, Midtones, Shadows | -7..7 | - |
| Highlight / Shadow tint | Off and the 12 colours, round and round | strength -5..5 without 0 |
| Filter (B&W) | None, Yellow, Green, Red: the four mixes the built-in stocks use | - |

- Saturation is a shift from the look's own values, so stepping back gives exactly those again, also after some colours have stopped at the end.
- A glow of another kind than the look's own is plain: a red halation, a neutral bloom. The look's own kind keeps its tint (byte 47).
- Rows with two parts show the look's own value on a line of its own under the value: beside it there is no room.
- Grain set to the look's own value is no change any more (no `*`), as the tones.

## How

- `own_rec` and `want_rec`: two copies of all 39 records in the block's own memory (2 x 2,496 B). The panel shows `want_rec`; `gr_apply` writes from there to the pack the words that differ, only
  while no photo is in work. This replaces the override tables of notes 52 and 53. What a value is worth is read in one place, by the same checks as the engine's.
- A value that reads as the look's own is put back byte for byte.
- All of it in the second block: 6,788 B stored + 10,692 B at run time, 15,228 B left. No new hook, no new stub, no cave.

## Live view

| Setting | Follows? |
|---|---|
| Saturation, tints, B&W filter | yes: each pass makes them from the record. Three new checks in `verify_om_emu.mjs` run the camera's own stage list with nothing marked dirty (X). `FUN_6049d252` copies the 12 colours to the chip's list on every pass (D) |
| Tones | yes, on the camera (notes/53) |
| WB shift | expected: the camera's WB loop `FUN_605219e9` calls the hooked `0x604e3a24` in some states only (D); on the camera it follows (user, 2026-12-23) |
| Glow | no: photos only, as grain |

## Tests (X)

`editcheck` (new) 60, `tonecheck` 33, `graincheck` 29, `dialcheck` 21, `lookinfocheck`, `holdcheck`, `levertest`, `taketest`, `followtest`: ALL PASS. `verify_om_emu` 141/141, `verify_flash_ext` 65/65, `preflash.py` ALL PASS.
om-emu makes no photos: that glow, saturation, WB, tints and filter reach a photo is known for records from the file, not yet for changed ones.

## On the camera

1. Starts; the wheel opens without a wait; the panel on 04: Classic Neg.
2. Saturation all the way up and down: live view follows. The same for WB shift (A-B, then G-M), both tints, and on B&W the filter.
3. Glow Bloom 5 on a look without glow: a photo with lights in it, and one without the glow.
4. A photo with changed saturation and tint, against one with the look's own.
5. Several photos in a row, then a change at once: the value is grey until they are done, then yellow.
6. Another slot is as it was; power off and on: all as in the file. Menu and P-MF.
