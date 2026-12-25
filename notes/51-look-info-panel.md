# 51. Look info panel on the Color Creator wheel: design and first steps

Branch `look-info` (from `release-1.2`). **Built (§4) and flashed as L7b, 1.2.0-alpha.2, on 2026-12-23: the user reports all working well.** Tags: X = seen in om-emu, D = from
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

## 3. Room in the feature block, first step (before the panel was written; §4 has the figures with it)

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
Not tested on the camera by itself; flashed as part of L7b (§4), 2026-12-23: PASS.

## 4. The panel (`ext/lookinfo.s`)

**All labels, no images (D, X).** A stock label (`0x8010`) can have a fill: descriptor +0x34 = 0 (0xffff = none; widget +0xa6) and +0x38 = the
palette colour (widget +0xa8). So the see-through box is one empty label 360 x 378 with colour 17 (black, 140 of 255), the divider lines and the 12
colour bars are empty labels too: 38 widgets. **This corrects notes/30 §2.1:** descriptor +0x14 is the string id (widget +0x82), not a background.

| Need | How |
|---|---|
| place and size | vtable +0x2c `0x60bb4896`: a1 = {s16 left, top, right, bottom}, inclusive. It does not redraw: hide, place, show |
| shown or not | `0x60cd8f7c`; the flag is bit 0 of widget +16 |
| text colour | widget +0x84. The font draws its edges in the next two palette entries, so use the head of a ramp: 1 (yellow-green), 22 (white), 25 (light grey). 47 is the same yellow-green but 48 and 49 are green and blue: coloured edges |
| the wheel's own label | id `0x90e`; left alone (below) |

**Hooks: none new.** Only our copies of state 2's tables: child 2's handler 5 becomes `wheel_key` (24) and its enter hook `wheel_enter`. Both call the
stock one and then `li_update`, which reads slot and Vivid (settings 617, 618) and redraws what changed. Outside the feature block the image
is byte for byte 1.2.0-alpha.1's.

- INFO toggles; the choice lasts until the camera is turned off, and starts hidden.
- No look in the slot (0, or 11-29 at Vivid -4): no panel, no hint, INFO does nothing. No pack loaded, or another function in this state: all stock.
- Values are checked as the look engine checks them (`cc_stub.s`): out of range shows as Off or 0. Whites and blacks (33, 34), hue, lightness and
  the v4 matrix are not shown.

**Room:** more tables moved to the second block (the menu's, the AF icon lists, Preset MF's panel descriptor), which also holds the panel's
descriptors and widget pointers. Feature block: 15,794 B stored + 520 B of tables, **56 B left** in the first flashed build, 120 B in the second (15,690 B stored). The next feature needs new room.

**Tests (om-emu):** `ext/lookinfocheck.mjs` ALL PASS: the texts and bars of all 29 colour looks and 10 B&W stocks against `LOOKS.BIN` and `bw_table`;
empty slots; 20 fast dial turns; 25 times closed and opened with the memory given back; a half-press; Highlight & Shadow (the same state) with stock INFO.
`levertest`, `taketest`, `followtest` ALL PASS; `verify_flash_ext.mjs` 43/43; `preflash.py` ALL PASS.

**Camera (2026-12-23, L7b, update `e5b7d2ea301f5ede...`):** flashed by the user: "all working well". Not reported one by one: readability over bright and
dark scenes, speed on the dial, which lens was on. The tab icon's outline, bolt and corner were redrawn in the same build (notes/49).
Screenshots SHOT0110-0114 (build/shots/alpha2): values right, "Off" and "0" readable over bright parts. **One fault:** that build cut the look's name from the
wheel's own label while the panel was open, and the name came back in four of the five shots: the camera rewrites that label on its own (om-emu does
not show it; when it does so is not traced). **Decision (user): the name stays in both places.** Second build, update `5642d1a481b33adf...`: that code is out; all
offline and om-emu checks pass. Flashed by the user 2026-12-23 (midday); SHOT0116-0118 (build/shots/alpha2b,
Panasonic 20/1.7): the name in the panel and in the bottom bar, colour and B&W; SHOT0118 (HP5 Plus) is the clean B&W shot for the README.

## 5. Next

Ladder step **L7b**, version **1.2.0-alpha.2** (the user's choice: the same line of menu and screen improvements as alpha 1), camera test passed. The builder,
`patch/L7b.json`, README, changelog, notes/23 and docs/TECHNICAL.md are on it. An editor (rows by UP / DOWN, values by LEFT / RIGHT) is an idea, not decided.
