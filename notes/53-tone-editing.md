# 53. Highlights, midtones and shadows for one look, from the look info panel (2026-12-23)

Branch `look-edit` (from `ext-block2`), step L9c (1.3.0-dev; L9a and L9b are its first two builds, never flashed). **Works in om-emu; not flashed.** Whether live view follows on the camera is not seen: om-emu draws no live view picture.
Tags: X = seen in om-emu, D = from the code, U = the user's decision.

**Decision (U):** make the panel's other fields editable, tones first. Changes are lost at power off, as grain's (notes/52); `LOOKS.BIN` is never written.

## What it does (`ext/tone.s`, with `ext/grain.s`)

- UP / DOWN move the bar between the rows that can be changed: Grain, Highlights, Midtones, Shadows (colour and B&W). The row is kept when the wheel closes.
- RIGHT opens the row. Grain: its list, as before. A tone: a box with the value, an arrow above and below. UP / DOWN change it by 1 within -7..+7, **each step written at once**.
- OK keeps the value. LEFT, MENU, INFO or a dial put back the value there was. A changed value has a `*`; set to the look's own value, it is no change and the `*` goes.
- No key repeat: one press, one step.
- While a photo is in work the change waits, grey, as grain's. A record without tones (byte 32 not 1, old v3 packs, whose saturation lies in those bytes) does not open.

## Live view (D, X)

The tone hook (`cc_stub.s` `cc_tone_tier1`) runs on every live view pass and rebuilds the curve only if stock asks for it or its key (`P + 3084`, hue and Vivid) changed. After writing bytes
35..37, `tn_apply` sets the key to -1: the next pass builds the curve from the new bytes. No code in the image changed. Without the -1 the old curve stays (test pass 5).

## Tests

- `ext/tonecheck.mjs` 33 ALL PASS (X): rows, limits, every way out, only the bytes meant, waiting, B&W, an old record, the pack byte for byte as loaded at the end.
- `verify_om_emu.mjs` 138/138: four new checks run the real tone code on the edited record, bit-exact. It needs `cc_profiles/build`'s image and manifest, `penf_3.1` and `caduceus-ep7` in the worktree.
- `graincheck` 28, `lookinfocheck` 12, `holdcheck`, `levertest`, `taketest`, `followtest`, `preflash.py` (57/57) ALL PASS. Update of L9a `e9a8eab69ab0b2de...`, of L9c `e29f6304eb170447...`.
- Room: second block 5,526 B stored, 21,292 B left (L9c).

## The look's own value (U: shown, no button to reset)

The tone box shows it once another value is set: `+6 (+4)`. The grain list's first entry names it: `Default (Fine)`. RIGHT as a reset was turned down (U); holding OK would be stock's own way, not built.

**Grain stays per look (U, 2026-12-23):** issue 5 asked for one choice for all looks until power-off; turned down.

## The dials' words (U: "to suit"; the dials' icons stay)

| | front dial | rear dial |
|---|---|---|
| a look, Vivid -3..+3 | Look | Color and the number (it changes nothing on a look) |
| Vivid -4 | Look | B&W -4 |
| slot 0, or no pack | stock: Color, its swatch | stock: Vivid, sign, figure |

- Stock's words are pictures: children 0x909 (Color), 0x7d0 (swatch), 0x90b (Vivid), 0x90c (sign), 0x90d (figure) of panel 129; the dial icons are 0x908 and 0x90a, not touched (X).
  With a look the five are hidden and two labels of ours (`W_DF`, `W_DR`) stand there (`li_dials`).
- The panel shows swatch, sign and figure again on every message 179 from the wheel's model (`*(0x615f7724)` +4; the panel's handler `0x60c05ec4` copies 82 B to panel + 848; bytes 0..2 =
  picture + 1, 0 = hide) (D, X). The model fills that message with a list of three functions in RAM (+4..+12, then 0). `li_msg` stands in for the last: it calls it, then clears the three
  bytes if the wheel is on a look. The model is made anew each time the wheel opens, so this is done at each opening, and only if the list is as in stock.
- The label font has no plus-minus sign.
- `ext/dialcheck.mjs` 21 ALL PASS.
- If the rear dial gets the strength variants (issue 5: -1 = 75 %, -2 = 50 %), its word should become Strength.

## To see on the camera

1. Live view while Highlights goes from -7 to +7: does the picture follow, and how fast.
2. A photo with a changed tone against one without, and one after LEFT.
3. Two or three tones and the grain together on one look; the next look unchanged; all gone after a power cycle.
4. The dials' words over live view: readable, no flicker of the stock pictures on fast turns; slot 0 as stock.
