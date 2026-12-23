# 53. Highlights, midtones and shadows for one look, from the look info panel (2026-12-23)

Branch `look-edit` (from `ext-block2`), step L9a (1.3.0-dev). **Works in om-emu; not flashed.** Whether live view follows on the camera is not seen: om-emu draws no live view picture.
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

- `ext/tonecheck.mjs` 32 ALL PASS (X): rows, limits, every way out, only the bytes meant, waiting, B&W, an old record, the pack byte for byte as loaded at the end.
- `verify_om_emu.mjs` 138/138: four new checks run the real tone code on the edited record, bit-exact. It needs `cc_profiles/build`'s image and manifest, `penf_3.1` and `caduceus-ep7` in the worktree.
- `graincheck` 28, `lookinfocheck` 12, `holdcheck`, `levertest`, `taketest`, `followtest`, `preflash.py` (57/57) ALL PASS. Update `e9a8eab69ab0b2de...`.
- Room: second block 5,032 B stored, 22,020 B left.

## To see on the camera

1. Live view while Highlights goes from -7 to +7: does the picture follow, and how fast.
2. A photo with a changed tone against one without, and one after LEFT.
3. Two or three tones and the grain together on one look; the next look unchanged; all gone after a power cycle.
