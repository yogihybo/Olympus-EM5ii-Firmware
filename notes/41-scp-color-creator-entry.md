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

1. ~~Trace the SCP colour-mode bar's builder~~ → done 2026-12-12, see §6.
2. Find the stock wheel opener: the Fn2-assigned Color Creator launch path into Screen 129.
3. Decide A vs B on the traces; estimate stub bytes; if code, claim a fragment per notes/33 rules
   (never the 0xFF gaps/slots/tails).
4. New ladder step + RAM test per AGENTS §2.2 before any flash.

## 6. Static trace results (2026-12-12, `disasm/em5ii.db`, block 0 @ `0x60021020`)

### 6.1 The picmode dispatcher is two tables, and it knows code 21

`0x60bd9b00` (`"GUI App picmode"`): arg1 = mode code, arg2 = colorTone flag; both switches end in
the shared `GetString` tail at `0x60bd9c5f`.

| table | jump table | codes | notable mappings |
|---|---|---|---|
| flag = 0 (SCP/menu names) | `0x60df0ac4`, codes 0–25 | 1→562, 2→563, 3→564, 4→565, 5→566, 6→561, 7→568, 8→569, 9→570, 10→571, 11→572, 12→573, 13→574, 14→575, 15→576, 16→577, 17→2417, 18→688, 19→3022, 20→4129, **21→3021**, 22→596, 23→597, 24→4133, 25→4272 | code 21 has a *placeholder* label id (3021), unused by the bar |
| flag ≠ 0 (colorTone names) | `0x60df0a60`, codes 1–25 | …, 19→2644, **21→1270 ("Color Creator")**, 22→1250, 23→1251, 24→2698 | the only caller is `0x60bd7374` (playback detail, hook 9d's function) |

So the label "Color Creator" (id 1270) exists and code 21 selects it — on the colorTone path only.

### 6.2 The SCP already carries code 21 as a first-class mode code

SCP mode-state helper `0x60c75d5b` (widget-relative):

- code 6 → state slot `widget+60`
- codes 14–17 → state slot `widget+64`
- **codes 21 and 33 → state slot `widget+68`**

Code 21 is not a foreign code bolted on — it has its own state slot. The SCP plumbing knows it;
the horizontal bar simply never lists it.

### 6.3 The SCP "CHANGE MODE VALUE" dispatch (func `0x60c750b8`)

- Cursor index → item value = `u16` at `widget+76 + 2*cursor`; that array is copied in by the
  34-record table builder `0x60c758b9` from **`0x60f56f28`, stride 14 B, field @0** (34 SCP
  function values: 6, 16, 17, 0x9d, 9, 0x27, 0x84, 0x81b, 1, 0x122, 0x55, 10, 0x10e, 0x6f, 7,
  8, 0x3b, 0x69, 0xf1, 0x3c, 0x1b6, 0x24, 0xda, 0xe4, 0xdb, 0xe5, 0xdc, 0xe6, 0xdd, 0xe7,
  0xd9, 0xe9, 0xe8, 0x24). Records also carry fields @10/@12 (up/down variants, read by the
  "CHANGE FUNC MODE" branch at `0x60c75296`).
- Dispatch on the item value: 279/280 → `0x60c75db9`, 85 → `0x60c75ee0`, **6 → `0x60c75fb9`
  (picmode)**, 0x81b (2075) → `0x60c7608b`; everything else → generic property-set with
  `id = value`. Before all that, **property 170 == 22** takes a special branch (`0x60c75151`).
- `0x60c75fb9` (picmode handler): prop-6/prop-308 reads, a 0/1/2 state write to prop 6, then
  prop-6 re-read and a `0x607462fc` (684+28) call — the dial-cycle range is defined somewhere in
  props 308/170 or the record table, **not yet pinned statically**.
- PicmodeArt updater `0x60c757f0`: prop 9 == 9 → flag; scans the 9-code table at `0x60f575f4`
  = {8, 9, 10, 11, 12, 13, 14, 15, 17} (art-ish codes; 21 absent); fallback code **22** when the
  current mode isn't in the list (mirrored by `mov 22,d2` at `0x60c7579e`/`0x60c757ac`).
- notes/26's `0x60f625e6`/`0x60f8c222` records are a different (menu) family — dead end for the
  SCP bar; no code xrefs to them at all.

### 6.4 What this means for A vs B

Option A gained weight: code 21 already has (a) a dispatcher label on the colorTone path,
(b) an SCP state slot at `widget+68`, (c) placeholder label id 3021 on the SCP path. The missing
piece is only the *listing* — whatever enumerates the modes the picmode dial/bar offers (props
308/170 or a layout table, block 1 resources are the likely home). If that list is data, this is
a zero-code change; if it's computed, the smallest hook is on the enumeration.

Open questions for the live probe (lab, bg task / port 51540):

1. Read props 308, 170, 6, 9 live in LV with mode 9 (Color Creator) active vs mode 1.
2. Find the wheel opener: the Fn2-assigned launch path into Screen 129 (string search for the
   screen-open call near the button-function code table, notes/27 `0x02001209`).
3. Check whether id 3021 (SCP-path label for code 21) resolves to anything in the language
   resources (block 1) — if it's an empty placeholder, the SCP bar could show code 21's name
   without touching strings.