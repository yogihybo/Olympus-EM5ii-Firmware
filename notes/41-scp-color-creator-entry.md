# Note 41 — SCP Color Creator entry (plan, 2026-12-12)

**Branch:** `plugin-structure`. **Status:** plan — nothing built, nothing measured yet beyond the
stock facts below.

## 1. The problem (user-reported stock UX)

On stock firmware, reaching Color Creator is a three-step ritual: assign a multifunction button
to it, press the button, scroll to the Color Creator option, press again. The SCP's colour-mode
horizontal bar lists the picture modes but **not** Color Creator, even though every piece of the
feature exists in the build:

| piece | where | status |
|---|---|---|
| Colour Creator wheel | Screen 129; hook 9b (`0x60c77556`) already labels its bottom bar (`"01: Velvia"`) | exists, ours |
| Mode dispatcher | `"GUI App picmode"` `0x60bd9b00`, switch on the mode code; case 22 = Color Creator (hook 9d, notes/26) | knows it |
| Fn2 + dial invocation | stock: Fn2 opens the wheel, dials pick the look, `IMGPRO_PICTURE_MODE == 9` (notes/13, notes/20) | exists |
| SCP picture-mode bar | lists modes via the 12-B menu-item records (notes/26: `0x60f625e6`, `0x60f8c222`); no Color Creator entry | **the gap** |

## 2. Goal

One press: the SCP colour-mode bar carries a Color Creator entry; selecting it opens the wheel
(Screen 129) directly — no button assignment, no scroll-confirm.

## 3. Options (to evaluate, in order of preference)

**A. Data-only: add the entry to the SCP's mode list.**
If the SCP bar is built from a mode-code table, adding Color Creator's code there may be a pure
data edit (zero code space). Open questions: which table builds the SCP bar vs. the Picture
Mode menu (they may share the records from notes/26); whether the code the list carries is the
picture-mode value (9) or the dispatcher's internal code (22); whether the horizontal bar's
layout survives one more item (width/stride, label truncation).

**B. Hook: intercept the selection, jump to the stock wheel opener.**
Keep the stock list; add or repurpose one entry via a hook stub, and on selection call the same
launch the Fn2 assignment path uses (find it: the Fn2 handler that opens Screen 129 — notes/27
maps Fn2's button codes `0x02001209`/`0x243`/`0x211`). The launch is a known call site, so the
stub is small — one of the ≈ 70 free fragments (60–121 B, notes/31) or an extension of an
existing GUI hook stub (osd 9 / wheel 9b).

**C. Plugin layer.** If neither fits, this is ABI-v2 territory (notes/35): a GUI event handler
on the SCP selection event. Heaviest option; only if A and B fail.

## 4. Constraints

- Firmware is out of space (notes/31): data edits are free, code needs a fragment or stub headroom.
- Byte-for-byte contract (AGENTS §2.3): any change lands as a new ladder step, `build.sh` green,
  zero-flash RAM test before a flash.
- The bar must stay stock-equivalent when the feature is off (AGENTS §7 style rule) — for a data
  edit that means the entry is simply there; for a hook, the stub must pass events through when
  the pack is absent (same gating as `BSS_PACK_PTR`).
- SCP selection also drives the picture mode itself (notes/26: the SCP shows the live look).
  Selecting "Color Creator" in the bar must set `IMGPRO_PICTURE_MODE == 9` and open the wheel,
  not set a bogus mode code — case 22 vs 9 needs resolving first.

## 5. Next steps

1. Trace the SCP colour-mode bar's builder: which table/list feeds it, and what the items carry
   (mode codes vs ids). Candidates: the records at `0x60f625e6`/`0x60f8c222` and whatever walks
   them; the label path is already known (`0x60bd9b00` case 22).
2. Find the stock wheel opener: the Fn2-assigned Color Creator launch path into Screen 129.
3. Decide A vs B on the traces; estimate stub bytes; if code, claim a fragment per notes/33 rules
   (never the 0xFF gaps/slots/tails).
4. New ladder step + RAM test per AGENTS §2.2 before any flash.