# 51. Look info panel on the Color Creator wheel: design and first steps

Branch `look-info` (from `release-1.2`). **Nothing is drawn yet and nothing here was flashed.** Tags: X = seen in om-emu, D = from
the disassembly, U = the user's decision.

## 1. Design (U, 2026-12-23)

INFO on the wheel shows and hides a panel in the empty left half with the chosen look's settings. Mock-ups:
[`look_info_mockup_colour.webp`](../docs/img/look_info_mockup_colour.webp), [`look_info_mockup_bw.webp`](../docs/img/look_info_mockup_bw.webp)
(drawn on a camera screenshot; the B&W background is that screenshot converted).

- Only what `LOOKS.BIN` holds: no format change, no second file, no description.
- One column, the look's name as its heading. Colour: saturation (average, and a 12-colour strip), grain, glow, WB shift,
  highlights, midtones, shadows, highlight tint, shadow tint. B&W: filter, grain, highlights, midtones, shadows, the two tints; the
  same top edge, shorter at the bottom. The INFO hint is under Vivid.
- Record fields: sat = 12 nibbles at 38..43 (flag 44), order yellow, orange, orange-red, red, magenta, violet, blue, blue-cyan, cyan,
  green-cyan, green, yellow-green; grain 24; WB flags / A-B / G-M 25..27; glow effect / strength 28, 29; highlights, midtones, shadows 35..37;
  tints 61 (shadows), 62 (highlights): colour in bits 0..3, strength in bits 4..7, signed. B&W filter = the mix in 0..2.
- "Yellow-green", "Orange-red" and "Green-cyan" are too wide, or barely fit, beside "Highlight tint": they need short names.

## 2. Keys on the wheel in stock firmware (X: `cc_profiles/ext/wheelkeys.mjs`; state `0x0202`, panel 129)

| Key | Does |
|---|---|
| INFO | closes the wheel and keeps the choice: the same as OK (to `0x0108`, no setting written) |
| UP / DOWN | Vivid +1 / -1 (setting 618), as one dial |
| LEFT / RIGHT | colour -1 / +1 (setting 617), as the other dial |

So the panel can take INFO without losing a function (OK still closes the wheel), and the arrows only repeat the dials: with the panel open they
could choose a row and change its value (an editor, idea only).

- All these codes go to handler 5, `0x60ccd287` (D), which passes the key to the controller at `*(0x615f7724)`. INFO is code row 12 of parent 2's
  tables, which are already our copies (`B_SS_IDX`): changing child 2's entry to a handler of ours needs no new hook in the image. The same
  child serves the other Multifunction screens, so the handler must check for Color Creator (`*(u16*)0x615f7730` = 5032) and otherwise
  go on to `0x60ccd287`.
- om-emu now draws panel 129 with our look names (it did not in notes/42), so the panel can be tested there. Its ring looks different from the camera's.

## 3. Room in the feature block

Ten tables that only the camera's own descriptors point at moved to the second heap block (`B_*` in `ext/block.s`), after the tab icon's
bitmaps and from a new 64 B line, as the icon is written uncached and the tables through the cache.

| | L7a | now |
|---|---|---|
| stored in flash | 13,266 B | 13,154 B |
| tables behind it | 2,872 B | 988 B |
| **left of 16,384 B** | **200 B** | **2,212 B** |
| second block, asked | 8,304 B | 10,204 B (same 16 KB slot, so no more heap) |

**Checks:** `preflash.py` ALL PASS; `verify_flash_ext.mjs` 41/41, with new checks of every moved table against the stock bytes, our additions
and each pointer. om-emu: `levertest`, `taketest`, `followtest` ALL PASS; P-MF in the AF Mode menu, the Custom Features tab and its icon.
**Not tested on the camera.** The build still calls itself L7a / 1.2.0-alpha.1 until it gets a version of its own.

## 4. Next

Drawing the panel (text as the Preset MF screen's; whether a see-through box this large can be drawn is unknown), the INFO handler, then a camera test.
