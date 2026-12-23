# 53. Highlights, midtones and shadows for one look, from the look info panel (2026-12-23)

Branch `look-edit` (from `ext-block2`), step L9c (1.3.0-dev; L9a and L9b are its first two builds, never flashed). **Flashed and working on the camera (2026-12-23), live view included.**
Tags: X = seen in om-emu, D = from the code, U = the user's decision.

**Decision (U):** make the panel's other fields editable, tones first. Changes are lost at power off, as grain's (notes/52); `LOOKS.BIN` is never written.

**Since L10a all rows can be changed: `ext/tone.s` is now `ext/edit.s`, and its tables are gone (notes/55).**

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

## On the camera (L9c, 2026-12-23, Panasonic 20 mm, f/2)

**Live view follows the Highlights change (user).** SHOT0120-0122: slot 0 with stock's Color / Vivid; 01 Velvia "Look", "Color 0"; BW 01 Acros "Look", "B&W -4"; the dial icons there, readable over live view.

Photos PC230178-0189 (EXIF: Velvia, Velvia, .. Acros). The settings used were not written down; what is in brackets is read from the pictures. Grain = the residual's RMS in the flattest tenth
of 64 px tiles.

| Photo | ISO | Grain | |
|---|---|---|---|
| 178, 179, 182 Velvia | 1000, 1600, 1600 | 1.39, 1.33, 1.33 | (Default or Off: the look's own is Off) |
| 180 Velvia | 1250 | 6.33 | (Fine) |
| 181 Velvia | 1250 | 10.93 | (Film) |
| 186 Acros | 400 | 5.06 | (Default: Fine) |
| 187 Acros | 320 | 0.62 | (Off) |
| 188 Acros | 250 | 5.16 | (Fine) |
| 189 Acros | 250 | 9.72 | (Film) |

| Photo | 1/60 or 1/80, ISO | brightness at 40 / 50 / 60 / 70 / 80 / 90 / 97 % | clipped | |
|---|---|---|---|---|
| 183 | 1/60, 200 | 3 / 9 / 33 / 141 / 182 / 234 / 254 | 3.2 % | (Highlights raised) |
| 184 | 1/60, 200 | 3 / 10 / 35 / 139 / 167 / 207 / 237 | 0 | same exposure as 183, the dark half the same |
| 185 | 1/80, 250 | 2 / 5 / 29 / 143 / 176 / 212 / 238 | 0 | (Shadows lowered) |

So the tone changes reach photos as well as live view. Hand-held, framing differs a little: no exact curve can be read from these.
**User, 2026-12-23:** no flicker of stock's pictures; after a power cycle the looks have their own settings again.
LEFT puts live view back with the value (user).
Changes stay with their look, the next slot has its own values (user).
P-MF and Custom Features work (user): every check passed. A short movie was recorded (PC230177).

## What the other settings would need (read in `cc_stub.s`, 2026-12-23; built since, notes/55)
All go in the second block (21 KB free), as grain and tones: no new hook, no new cave. The record's bytes are read by the look engine as it works.

| Setting | Record | Editor | Live view |
|---|---|---|---|
| WB shift | flags 25 (bit 0 on), A-B 26, G-M 27, -7..7 | two values | should follow: read in the camera's own WB calculation (?) |
| Highlight / shadow tint | 62 / 61: colour in the low nibble (12), strength in the high (-5..5) | colour, then strength | should follow: the curve is built anew when these bytes change (D) |
| Glow | effect 28 (1-3), strength 29 (1-5) | list, then strength; colour looks only | no: photos only, as grain |
| B&W filter | weights 0-2, sum 128 | None, Yellow, Green, Red | ? when the matrix is worked out again |
| Saturation | 38-43, a nibble a colour (-5..5); older packs 33-44 | one shift for all 12, stopping at the ends; per colour is a second screen | ? the same |

Glow, like grain, must be written only while no photo is in work. The panel has no row for the base curve (ext[0], 0-7).
