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

---

## 12. Measured: SCP open + picmode dial pathways (2026-12-12, om-emu, L6i1 build)

**Status:** measured on the emulator (play.mjs, E118, `--start shooting`, camera-verified
L6i1 block `9d662312c8a82eb6`), probes with caller-stack capture. Nothing flashed, nothing built.

### 12.1 Probe set (runtime camera addresses)

| role | addr | notes/41 §6 ref |
|---|---|---|
| picmode dispatcher (`"GUI App picmode"`) | `0x60bd9b00` | **never fired** by SCP open or dial |
| SCP mode fn | `0x60c750b8` | never fired directly |
| SCP state helper | `0x60c75d5b` | fires on open (×3) and every dial |
| SCP picmode handler | `0x60c75fb9` | never fired |
| PicmodeArt updater | `0x60c757f0` | fires on open and every dial |

So the SCP bar neither routes through the §6.1 dispatcher nor the §6.2 picmode handler — its
open/refresh path is the state helper + art updater pair only. Any bar change must therefore
live in the SCP's own data, not in the dispatcher tables.

### 12.2 SCP open (OK from LV)

3 alternating STATE/ARTUPD cycles per open. STATE entry regs: `d1=6` (picmode item), stack
carrying the record table `0x60f56f28`; ARTUPD stack carries item `0x81b` (2075), art id
`d2=0x971d`, callers `0x602a2927` → `0x6076eeb6`.

### 12.3 Dial on the picmode item (main dial, +1 detent)

Each detent: STATE (query, `d1=0`, caller `0x60c75011`, table ref `0x60f57868`) → ARTUPD →
STATE (set, caller `0x60c756d3`, table ref `0x60f579a9`) whose `d1` is the newly selected value.
Observed value sequence over 4 detents: **16 → 17 → 157 → 9**, then **111 (0x6f)** in a later
16-detent run. Code 21 did not appear in ~20 detents; full bar enumeration still open. Note the
values 157/111 are outside §6.1's 0–25 code table — the bar evidently cycles a wider value space
than the dispatcher codes, and 9 (Color Creator's `IMGPRO_PICTURE_MODE`, notes/13) is reachable
by dial in this build.

### 12.4 Emulator session recipe (reproduction)

```
OM_EMU_CARD=scratch/lab_card.omsd node om-emu/emu/bin/play.mjs --model E118 \
  --main cc_profiles/build/ladder/L6i1/block0.decoded.bin --start shooting \
  --no-browser --debug-api --port <p>
```

- Probe: `POST /api/debug {"op":"probe","pcs":[...],"stack":[[pc,8],...]}` (runtime addrs;
  DELTA `0x10021020` maps decoded-image addrs to runtime). `op:hits` consumes the log.
- Input: keys `{"type":"key","id":"ok","action":"down"|"up"}`; dial
  `{"type":"dial","id":"main","detents":n}` — id is `main`/`sub`, field `detents`
  (`main_dial`/`value` is accepted but a silent no-op — cost one false-negative run).
- One OK pair opens the SCP; further OK pairs toggle/close it, and once closed, stray inputs
  drift the LV state until OK no longer opens anything — restart the session per run.
- **Screen capture:** `GET /api/frame?t=<token>` returns the live camera framebuffer as PNG
  (no auth POST needed) — submenus and bars can be read directly from the emulator UI.

### 12.5 Measured: the picmode cell's OK submenu (2026-12-12)

With picmode = 9 (Color Creator, look 3 "Natural" selected), pressing OK on the SCP picmode
cell opens the **CC look bar**: looks 1–5 as brush icons (current one yellow), then **M** and
**C** cells, and a ▶ scroll arrow for more. The LV panel's picmode cell meanwhile shows
"3 + brush + Natural". So in CC mode the SCP picmode cell's submenu **is** the look selector —
the mode-list submenu (where a Color Creator entry would be added, §2) is only reachable in
non-CC modes; capture that variant next (dial off CC first).

### 12.6 Measured: item-specific OK bars, cursor persistence (2026-12-12)

- Every SCP item's OK opens an **item-specific horizontal bar**: picmode (CC mode) → the
  look bar (§12.5); another item → its own bar (observed: image-quality bar RAW/LF/**LN**/MN/
  SN/F+RAW with the resolution readout, and a drive-mode bar "Single" + drive icons).
- **The SCP cursor persists across SCP open/close within a session** — a fresh OK-open lands
  on the last-used item, *not* picmode. Blind arrow-sweeps are therefore unreliable for
  landing on a known cell; either drive the cursor from a known state or capture frames
  between arrows.
- Consequence for the mode-list capture: dial off CC **from the picmode item itself** (verify
  via the §12.3 set-value probe, caller `0x60c756d3`), then OK — the bar that opens is the
  mode list. Not yet captured; session `51543` left open on the SCP grid for hand-driving.

## 13. Decision (2026-12-12, user): up-arrow from the CC-selected bar opens the wheel

The authoritative menu screen is the **frame_sub2 capture** (the bar that opens when OK is
pressed on the SCP picmode cell; other captured screens — drive bar, quality bar, grid — are
not the target). Behaviour decided:

> When item **9 (Color Creator)** is selected in that menu, the user presses **UP** and the
> **colour wheel screen opens — the same launch as the Fn2 button** (Screen 129, notes/26
> hook 9b labels its bar).

This replaces the three-step stock ritual (assign MFA to CC → press → scroll → press) with:
SCP picmode cell → OK → select code 9 → **up** → wheel. It also means the §6.2 finding
(SCP plumbing already carries code 21 → `widget+68`) and the §6.1 dispatcher case 22 stay
untouched: the trigger is the **up-arrow handler on the bar** while code 9 is the selection.

Open work (planning only, nothing built):
1. Trace the Fn2 → Screen 129 launch path (the wheel opener call + its state setup) — the
   hook must reproduce it exactly, not re-open the screen by address.
2. Locate the bar's up-arrow handler and the selected-code register at that point; verify
   code 9 is visible as a selectable item in the bar's list (the frame_sub2 bar shows looks
   1–5 + M + C + ▶ — confirm where/whether the code-9 entry sits, possibly behind ▶).
3. Code space: one fragment from the ≈70 free 60–121 B slots (notes/31) for the up-arrow
   intercept; wheel opener itself is stock code.
4. Emulator check before any ladder step: session recipe in §12.4; `/api/frame` captures
   prove the wheel opens (§12.5 capture method).


---

## 14. Static trace: complete SCP record map + dispatch (2026-12-12, `disasm/em5ii.db` + L6i1 block0)

**Status:** measured from the disassembly DB and the decoded block; cross-checked against §12
live probes. Nothing built, nothing flashed.

### 14.1 The 34-record table @ `0x60f56f28` (14 B/record) — complete dump

Builder `0x60c758b9`: copies **field @0 only** (u16) of all 34 records into the widget item array
at `widget+76` (stride 2), writes count 34 to `widget+144` (`movbu`), then calls `0x60c7592c`
(label/art build from the record family @ `0x60f57af3`+). Fields @2/@4/@6/@8 are layout/link
fields; @10/@12 are the move variants (§14.3). **Correction to §6.3:** records 21 and 33 carry
field @0 = **0x18 (24)**, not 0x24 — two records share value 24 (matched pair at the cursor
wrap points). The measurement wins.

| rec | @0 | @10 | @12 | | rec | @0 | @10 | @12 |
|---|---|---|---|---|---|---|---|---|
| 0 | **6** picmode | 1 | 21 | | 17 | 105 | 18 | 16 |
| 1 | 16 | 2 | 0 | | 18 | 241 | 19 | 17 |
| 2 | 17 | 3 | 1 | | 19 | 60 | 20 | 18 |
| 3 | 157 | 4 | 2 | | 20 | 438 | 21 | 19 |
| 4 | **9** CC mode | 5 | 3 | | 21 | **24** | 0 | 20 |
| 5 | 39 | 6 | 4 | | 22 | 218 | 23 | 33 |
| 6 | 132 | 10 | 5 | | 23 | 228 | 24 | 22 |
| 7 | **2075** | 8 | 6 | | 24 | 219 | 25 | 23 |
| 8 | 1 | 11 | 7 | | 25 | 229 | 26 | 24 |
| 9 | 290 | 7 | 10 | | 26 | 220 | 27 | 25 |
| 10 | **85** | 9 | 6 | | 27 | 222 | 28 | 26 |
| 11 | 10 | 12 | 8 | | 28 | 221 | 29 | 27 |
| 12 | 270 | 13 | 11 | | 29 | 223 | 30 | 28 |
| 13 | 111 | 14 | 12 | | 30 | 217 | 31 | 29 |
| 14 | 7 | 15 | 13 | | 31 | 233 | 32 | 30 |
| 15 | 8 | 16 | 14 | | 32 | 232 | 33 | 31 |
| 16 | 59 | 17 | 15 | | 33 | **24** | 22 | 32 |

### 14.2 Cursor index == record index (live-confirmed)

Items 0/4/5/13 read values 6/9/0x27/0x6f live = records 0/4/5/13 field @0. The right-ring
**0→4→5→13→0** is the reverse of the field @6 (left-neighbour) links: left(0)=13, left(4)=0,
left(5)=4, left(13)=5 — a clean 4-cycle. Open: the visual tile↔record mapping of the grid (the
big highlighted tile in the user's screenshot is plausibly the picmode cell labelled with the
current mode).

### 14.3 Dispatch `0x60c750b8` — complete map (refines §6.3)

Entry arg d3==0 → tail: redraw (`0x60cedbb0(widget,0x1F40)` + `(532,700)`). prop308 GET +
conditions → side flag d3∈{1,2}. **prop170 GET selects the path:**

**prop170==22 → selection path** (`0x60c75158`): value = `widget[76+2·cursor]`; gate
`0x60707036(value)==1`; then:

| value | target | behaviour |
|---|---|---|
| 6 | `0x60c75fb9` | **picmode handler**: prop6 SET (1/2 from prop308/prop6 conditions); if arg1==1 && cond==1 → message `0x60f57ce6` + vtable[676] — **the look-bar/submenu opener** (§12.5's CC look bar fires from here) |
| 85 | `0x60c75ee0` | double vtable notify (arg, then 0x900C=36876) |
| 2075 | `0x60c7608b` | 36-entry cycle, ±1 step (vtable 20/28/32/36, bound 36) |
| 279/280 | `0x60c75db9` | **unreachable from the record table** — no record carries 279/280 |
| other (30 values) | generic | **property SET id=value** → property system opens the function page = FUNC_DIRECT / panel 190 (§12.6 item bars; live: value 270→item 12, value 24→item 21, both panel 190) |

After dispatch: `widget+44 != 0` → event post `0x60c63e36(8)` + notify; refresh + art updater
`0x60c757f0`.

**prop170!=22 → move path** (`0x60c75296`): variant = `rec[@10]` if d3==1 else `rec[@12]`
(read live from `0x60f56f28`, stride 14, `udfu01 14` index math); state helper `0x60c75d5b`
(variant, widget); if 0 → lookup `0x60c75f6b` (8×6 B table @ `0x60f57152`); on change:
`widget+50` = new cursor, **prop294 SET = new item's field @0 value**, messages
`0x60f576fd`/`0x60f57727`.

### 14.4 State helper `0x60c75d5b` — switches on cursor **index**, not value

index 6 → slot `widget+60` (==1?); indices 14–17 → `widget+64`; **indices 21, 33 → `widget+68`
(read)**; else → 1. Confirms §6.2's code-21 slot; in the move path the argument is the
neighbour **index** (0–33).

### 14.5 Grid topology (@10/@12 + swap triples)

@10 chain: 0→1→…→6→**10**→9→7→8→11→…→20→21→**0** (22-cycle) plus 22→23→…→32→33→22 (12-cycle);
@12 is the near-inverse. One asymmetry: up(9)=7 but down(7)=6. The state0 lookup table's 8
triples are the grid's irregular groups: **(0,21,20), (5,6,10), (13,14,18), (22,33,32)** —
the large-tile regions (rec21/rec33 = the value-24 pair).

### 14.6 The picmode dial cycle IS the record table's value sequence

§12.3's observed 16→17→157→9→111 = records 1,2,3,4,13 field @0. The SCP picmode cell's mode
list is the record table itself, and **9 (Color Creator) is already in the cycle** — the §1 gap
is the bar's *listing/entry point*, not the value space. Handler 2075's 36-entry cycle is the
other dial family.

### 14.7 Lab findings (4 emulator runs, 2026-12-12)

- **GUI wedge:** after SCP use (timeout or menu exit), `SS_MENU_LV/ID_ST_ANIMATION` (0x0406)
  swallows every key; menu/ok/restart do not recover — only a fresh server session does.
  Reliable window = **first SCP open after boot**. Lab limitation; matches the hle-gaps SCP
  scenario's motivation. Do not chase it as a firmware bug.
- `/api/frame` returns the LV plane only — GUI panels never composite there; state records +
  probes are the GUI ground truth.
- Cursor persists across SCP open/close within a session (§12.6) — walk with probes, never
  blind-sweep.
- Control op `restart` works on a healthy server but clears armed probes (re-arm after).
- Probes fire exactly as modelled: state helper ×3 + art updater per open, one pair per cursor
  move; the OK transition touches none of the five probed functions (mode machinery is in the
  prop-set/notify path, §14.3).

### 14.8 What this means for A vs B (§6.4)

The listing is **data**: record field @0 sequence + layout fields, with 9 already dial-reachable
and the state slots (widget+60/64/68) already sized for the groups. Option A stays the cheapest
path; its remaining unknown is the *bar layout* consumer — next static targets: `0x60c7592c`
(post-builder label/art) and the block-1 resource records the bar reads. Option B's hook target
is now exact: the picmode handler's submenu branch (`0x60c75fb9` → message `0x60f57ce6` +
vtable[676]); §13's UP→wheel decision hooks the bar's up-handler while code 9 is selected, and
the bar's up-handler is the move path's d3==1 branch (§14.3) — the two meet at the state0
table's triples, where a code-9 selection would need its own up-link.

## 15. Implementation plan — the UP→wheel hook (2026-12-12)

Spec = §13's decision (UP on the picmode OK bar with code 9 selected opens the Screen 129
wheel via the stock Fn2 launch). What remains is two unknown addresses and one stub; nothing
else is invented.

### 15.1 What gets built

- **Trigger:** UP key on the SCP picmode OK bar while the selected value is 9.
- **Action:** tail-call the stock Fn2→Screen 129 launcher — reuse, never re-open by address.
- **Off-state:** byte-identical stock pass-through when the pack is absent (BSS_PACK_PTR-style
  gate), the selection ≠ 9, or the event is not that handler's.
- **Space:** one 60–121 B fragment (notes/31) + a 6 B hook site; load-order rule per notes/33 —
  the fragment lives in a section loaded no later than the hook site's.

### 15.2 Phase 1 — resolve the two unknowns (static + om-emu probes only; no build, no flash)

**W — the wheel-opener entry point.**
- **W1 (static, `disasm/em5ii.db`):** from the hook 9b label site (`0x60c77556`) upward to the
  Screen 129 object's open/entry vtable slot; cross-reference the Fn2/MFA-CC button handler
  (notes/27 codes `0x02001209`/`0x243`/`0x211`) to find the stock launch call. Also grep the GUI
  region for immediate `0x81` (129) used as a screen-open argument.
- **W2 (emulator):** probe each candidate entry with caller-stack capture; drive the stock
  Fn2→wheel in a live session. Record: entry PC, d0–d3, stack, and the widget/state preconditions
  the launcher assumes (LV running? SCP closed? any prop set first?). **W2's trace is the stub's
  call contract.**
- **W3 (static):** identify what property **9** is — grid item 4 carries value 9 and dispatches
  through §14.3's generic property-SET path (`id=value`). If prop 9 is the picture-mode property,
  the grid's OK on item 4 already selects CC mode, which sharpens (not changes) the hook design.
  Look prop id 9 up in the property table.

**B — the bar's UP handler and the selected-code location.**
- **B1 (emulator):** fresh session → SCP → OK on the picmode cell → UP on the bar. Probe
  `0x60c750b8` (does the bar's UP arrive here as the move path's d3==1 variant, per §14's last
  line, or does the bar have its own vtable key handler?) and the state helper `0x60c75d5b`.
- **B2:** where the selected code lives at UP-handler time — expected `widget[76+2·cursor]`
  or prop294 (the move path writes it); confirm by live read.
- **B3:** visibility — is code 9 reachable as a selectable bar item (possibly behind ▶), and does
  stock already consume UP there? If stock UP pages/scrolls, the stub takes precedence **only**
  when code 9 is selected (§13); otherwise it passes through.

Phase 1 output is two one-liners: `(launcher, contract, preconditions)` and
`(up_handler, selection_reg, visibility)`. **No stub code is written before both exist.**

### 15.3 Phase 2 — the stub

- Expected footprint 30–50 B: pack gate, selected-code read + `cmp 9`, launcher tail-call,
  stock fall-through tail. Hard cap: the largest free fragment (121 B).
- Hook site: `jmp stub` + nops at the UP handler's branch point; `build_and_patch` rewrite
  markers; fragment-comment style per `cc_profiles/cc_stub.s`.
- If W2 shows the launcher needs the SCP closed first: the stub posts the stock close/back
  message before jumping — must be measured to fit; if it doesn't fit, go to 15.6 fallback 1.

### 15.4 Phase 3 — build + offline verification

- New ladder step **L7a** (feature group `wheelentry`) in `flash_ladder.py` STEPS;
  `bash cc_profiles/build.sh` green; byte-for-byte contract unchanged.
- New `verify_wheelentry.mjs`: stub-vs-stock equivalence over the off-state (all key events,
  pack absent and present, selection ≠ 9), and launcher-called-with-exact-contract for
  code 9 + UP.
- Session test (play.mjs, §12.4 recipe as corrected by §14.7): SCP → OK → dial to 9 → UP →
  assert the wheel opens via probes on the launcher entry + GUI state records — **not**
  `/api/frame` (LV-only); visual confirmation via the user's browser canvas.

### 15.5 Phase 4 — hardware

- Zero-flash RAM test first (`make_ram_test_files.py` delta staging, evprobe pattern, notes/25/28):
  SCP → OK → 9 → UP opens the wheel; regressions checked: hooks 9 (SCP look name), 9b (wheel bar
  label), 21 (HUD).
- Only then `flash_ladder.py --emit L7a --i-understand-brick-risk`, one feature group (AGENTS §2.2).
- After the camera verifies it: `make_patch.py --step L7a` regenerates the user recipe.

### 15.6 Fallbacks, in order

1. Fragment too small or load-order-hostile → extend an existing GUI stub region (osd hook 9 /
   wheel 9b) instead of claiming a new fragment.
2. Code 9 unreachable in the bar (B3 fails) → Option A data edit instead: the SCP record table
   (`0x60f56f28`) is the SCP's own data (§14.1); repurpose or add a record to surface Color
   Creator as an entry. Data edits cost no code space.
3. Both fail → plugin layer (notes/35, ABI v2). Heaviest; last resort only.

### 15.7 Hard no's (from the notes, restated for whoever builds this)

- Never re-open Screen 129 by address — the launcher's state setup must be the stock one (W2).
- Never route through the `"GUI App picmode"` dispatcher (`0x60bd9b00`) — §12.1 measured: it
  never fires from the SCP.
- Never place code in 0xFF gaps/slots/tails; never `--no-verify`; one flash step, one feature.

---

## 16. Measured: the stock wheel launcher — W2 contract (2026-12-12, om-emu session on port 51741, L6i1 build `9d662312c8a82eb6`)

**Status:** measured, probes with caller-stack capture; `exp` control = Fn2 (`EV_PRESS_*_CUSTOM2_KEY`, 0x1209/0x1209').
**Assignment step (user-measured):** hold Fn2 → one CW notch of the main dial → one more CW notch → release. Fn2 then opens Screen 129 (the CC wheel) on a short press. State during the gesture: `0x0108 SS_COMMON/ID_ST_CA_REQ_DISP` while held, `0x0202 SS_REC/ID_ST_SETVAL` panel 190 while dialing (writes `[437,0,n,0]` per notch).

### 16.1 The short press that opens the wheel

`key exp down` + `up` (seq 299–300) → `0x0202 SS_REC/ID_ST_SETVAL` **panels [129]**, writes `[[681,0,0,0],[684,0,0,0],[111,0,21,0]]`.
All three probes fired, first hit of the session on the builder:

| probe (runtime) | role | entry regs | caller (`lar`) | stack from sp (first words) |
|---|---|---|---|---|
| `0x60c77393` | Screen-129 builder | `d0=0x10`, `d1=0x60c99b73`, `d2=0x7d` | `0x60c761c7` | `0x60c619cf`, `0x02`, `0x6124319c`, `0x612431a4`, `0x61243194`, `0x13a8`, `0`, `0x60773062`, … `0x60c61c9a`, `0x13a8`, `0x1b` |
| `0x60c77482` | hook 9b method (slot 2) | `d0=0x60c77482`, `d1=0x8`, `d2=0x2` | `0x60c76214` | `0x60c773cb` (= builder +0x38), `0x6124e2c0`, `0x61243198`, `0x61243190`×2, `0x7d`, `0x60c619cf`, … |
| `0x60ced92c` | `obs-showpanel` (pass hook) | **`d0=0x81` (129), `d1=1`**, `d2=0` | `0x602afd4b` | `0x607040ec`, `0`, `0x60bb61e7`, `0x619bf8ac`×2, `0x60bb59be`, `0x60bb5c68` |

### 16.2 What this confirms / opens

- **W1's fresh-open side effect is real at runtime:** `0x60ced92c(129, 1)` fired exactly as the
  static trace predicted, `d0=0x81` = Screen 129. The builder's call order
  (builder → hook 9b method at +0x38 → … → `obs-showpanel(129,1)`) is now measured.
- **The builder is entered with `d0=0x10`, `d2=0x7d`** (125), `d1` a code pointer `0x60c99b73`
  (notation `0x50c98b53`), not with the screen id — the id reaches `obs-showpanel` later.
- Caller chain (runtime): builder called from a site near `0x60c619cc` (frame word
  `0x60c619cf`); that caller called from near `0x6077305e` (word `0x60773062`); deeper words
  include `0x60c61c9a` and constants `0x13a8` (5032), `0x83`, `0x1b`, `0x7d`.
- §15.7's "never re-open Screen 129 by address" is now enforceable: the stub must reproduce the
  whole chain — caller frame near `0x60c619cc` → builder entry `(0x10, 0x60c99b73, 0x7d)`.
- `0x60bb5a4c` (panel-layout helper, hooked-count noise in this run) is called in a repeating
  loop from `0x60c7764c/61/76` **without** the builder entry firing — that region's code runs
  from another entry; ignore it as a wheel-open signal. Only `0x60c77393`'s own entry is the
  signal.

### 16.3 Session notes (reproduction)

- Launch: `OM_EMU_CARD=scratch/lab_card.omsd node om-emu/emu/bin/play.mjs --model E118 --main
  cc_profiles/build/ladder/L6i1/block0.decoded.bin --start shooting --no-browser --debug-api --port 51741`
- API auth: `x-token` header (the `?t=` query only works for `GET /api/frame`).
- Probe: `POST /api/debug {"op":"probe","pcs":["0x60c77393",…],"stack":[["0x60c77393",16],…]}`
  — bare 0x60… addresses are taken as runtime; hits report pc in notation (−`0x10021020`)
  but stack words and `lar` are raw runtime words.
- Do **not** probe `0x47001d90` (`memset` HLE hook): it fired 40k+ hits on idle traffic and
  dropped 41k log entries.
- Dial ids on `/api/input`: `main` / `sub` with `detents` (signed); `exp` is the Fn2 key.
- The assignment gesture (§16 header) must be done once per session before the short press
  opens the wheel (nvram not kept on E118: S-SETSAVE).

---

## 17. Measured: B1 attempt — UP in the item bar is a no-op; cursor-move correction (2026-12-12, session 51742, L6i1 build)

**Status:** measured, live probes (`0x60c750b8`, `0x60c75d5b`, `0x60c75fb9`, `0x60c757f0`,
`0x60c77393`, `0x60c77482`, `0x60ced92c`, stack capture). Nothing built, nothing flashed.

- **UP ×2 inside the item's FUNC_DIRECT page (`0x0407`, panel 190) is a full no-op**: both key
  events logged (seq 20–23), `engine_commands: 0`, no panels, no state change, and **zero hits
  on all seven probes** — the UP never reaches the SCP move path (`0x60c750b8`) or the state
  helper. §13's "UP on the bar" trigger is therefore *not* an up-arrow key event inside the
  opened page; the open-bar page swallows/ignores it. B1's premise needs revisiting: the
  up-link that §14.3 modelled is a **cursor move on the SCP grid** (`prop170 != 22`), which
  only exists while the grid (`0x0403`) is up — not after OK opens the item page.
- **The item bar is a property page, not the CC look bar**: the walk landed OK on item 5
  (value 39) — `obs-showpanel(27,1)`-style generic property SET path (§14.3 "other 30 values"),
  panel 190. The CC look bar (§12.5) only opens from item 4 (value 9) via the picmode handler
  branch.
- **Correction to §14.2**: the observed move edges do not match the right-ring 0→4→5→13→0 as
  a fixed per-cell map. Live edges: `right: 13→0, 0→4, 4→5, 5→12, 12→8`; `left: 8→7, 7→2,
  2→20`. In particular `right(5)=12` (not 13) and the left chain is not the inverse of the
  observed right edges. The grid move map is position/state dependent (§14.5's irregular
  topology + the state0 triples); cursor walks must be probe-driven, never precomputed —
  `scratch/bfs_cursor.py` (untracked) is the adaptive driver: press, read the state-helper
  hit `(d0=index, d1=value)`, BFS on observed edges. First run of it: after three lefts the
  cursor was at item 20 and one more right produced **no state hit at all** — a possible
  §14.7-adjacent wedge onset or a move into a non-SCP context; not chased further this
  session (server kept for continued B1 work).
