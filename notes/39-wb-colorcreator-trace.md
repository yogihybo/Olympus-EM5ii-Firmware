# 39 — om-emu trace setup for the "WB locked in Color Creator" gate (2026-12-12)

Follow-up to the diagnosis that the reported WB lockout is a **stock** E-M5 II
limitation, not our mod (no recipe edit touches any SCP/WB code; reporter confirms
the cursor **can** highlight the WB cell but **OK is refused**, so it's an
OK/open-path gate on SCP position 4 — setting 9 = WB mode — not the cursor/art
machinery). See memory `wb-locked-in-colorcreator-is-stock`.

## Static path, pinned
- `invidual_act` (`0x60c7538a`) dispatches SCP events; OK = event `0x900c` → the
  OK handler (`0x60c75406`), which posts and returns 2. **No per-cell gate here.**
- `canSelectCursor` (`0x60c75d5b`) is the ONLY reader of the `PicmodeArt` flag
  (`obj+0x40`); it blocks cursor positions 14–17 in art/CC modes. Position 4 (WB)
  is never gated there → the art-table (`0x60f575f4`, CC = `0x9`) is **not** the
  WB gate; editing it does nothing for WB.
- OK posts GUI event **`0x1f40`** (the current cell as param) via
  `sub_60cedbb0` → `sub_60badeb2`. `sub_60badeb2` dispatches through a
  **runtime-registered hash table** at `0x615e833c` (stride `0x1c`, index =
  `udf00 0x1c`). So the `0x1f40` handler is installed at runtime — **no static
  entry to call cold.**
- Candidate static GUI message-map tables pairing `0x1f40` with handlers
  `0x60f5ef74` / `0x60f6a548` were found at `0x60f60140`, `0x60f602d8`,
  `0x60f6a774`, `0x60f6c274` (format looks like `{widgetKey, handlerFn, msgId}`).
  These are the lead for recovering the SCP's own `0x1f40` handler entry.
- `canSettingValue` (`0x60b924d6`) delegates to the settings-DB object's vtable
  method `+0x24`; its one caller is the generic menu path, not the SCP.

## The trace tool — `cc_profiles/trace_wb_cc.mjs`
A **differential PC-tracer** on om-emu's CPU core (same core as
`verify_om_emu.mjs`). Technique: run the same path twice with picture-mode =
Color Creator (9) vs Natural (2) as the only difference, record each PC stream,
report the **first divergence** = the mode gate. No prior knowledge of the gate
address needed. The mode source is stubbed at `PROP_GET` (`0x60076bc6`, key
`38017`), exactly as `verify_om_emu` does.

Run: `node cc_profiles/trace_wb_cc.mjs` (add `--full` to dump trace windows).

**Engine validated on real firmware:** the built-in self-test drives the WB
pipeline calc (`0x604e3a24`) CC-vs-Natural and the tracer cleanly reports the
divergence at `0x604e3bd8` (CC → `0x604e3bdd`, Natural → `0x604e3bda`) — i.e. the
known Color-Creator WB-tint branch by `0x604e3bd6`. So the diff method correctly
isolates a mode-gate branch on live bytes. (This is the render path, used only to
prove the tool; it is not the SCP menu gate.)

## `0x1f40` is runtime-dispatched — so recover the entry via the vtable instead
Chasing a static `0x1f40` registration was a dead end (and that's informative):
- **No static `{event → handler}` entry for `0x1f40`.** Every static `0x1f40` in
  the image is a coincidental numeric literal (value 8000): e.g. the table at
  `0x60f59280` is `{value, 5, ptr}` rows `0x1388/0x1900/0x1f40/0x2710/0x3200` =
  5000/6400/8000/10000/12800 (a threshold LUT). Other hits (`0x60f60140`,
  `0x60f6a774`) have no xrefs. `0x1f40` is dispatched purely through the runtime
  hash table `0x615e833c` (`sub_60badeb2`) / GScreen return-value transition.

Instead, the SCP actuator is a C++ object whose **vtable is static** — that gives
the entry directly:
- Constructor `sub_60c74985` → init `sub_60c747f5` installs vtable **`0x60f57d10`**
  at object+0; per-cell callbacks at obj+0x94 (`updateActModeDetail` `0x60c7592c`)
  and obj+0x9c (`updateCursorDetail` `0x60c7563d`).
- Vtable layout: C++ methods at +0x00..+0x4c (notably **+0x44 = `invidual_act`
  `0x60c7538a`**, the event dispatcher; +0x2c..+0x40 = the input handlers), then a
  **cell-type → handler dispatch table** of `{handler, id}` pairs from +0x54:
  id1→`0x60ca001e`, id3→`0x60c8e81e`, … **id9→`0x60c9de9a`**, id0xa→`0x60cdd393`, …
- WB's SCP cell template id is **9** (pos 4), so **`0x60c9de9a` is the WB cell's
  adjust-screen constructor** → `sub_60c9deba` builds the WB option list from
  tables `0x60f77084`/`0x60f7719c`/`0x60f771d8` and has a **skip-without-building
  path** (`jmp 0x60c9dfad`) when a key lookup misses — the gate candidate.
- WB apply fns (`wbMode_status 0x602e1f6b`, `wbAdjustRB/GM 0x602e203f/0x602e206f`,
  `api_rec_Update_WhiteBalance 0x602e4219`) are NOT on the open path — they run on
  confirm, from low-level color/capture code. So the open-gate is in the
  constructor/opener above, not in WB apply.

## Diff result (2026-12-12): gate is UPSTREAM of the WB handler
Ran `trace_wb_cc.mjs` (target `WB_CTOR`): the WB adjust-screen constructor
`0x60c9de9a`→`0x60c9deba` executes **bit-identical control flow in Color Creator
(9) vs Natural (2)** — 112 instructions, zero divergence. (Stubs: allocator
`0x60960a4e`, base helpers `0x60c77568`/`0x60c77608`, fill veneer `0x47001d90`.)
So the WB widget build is **not** picmode-gated. The lock therefore sits
**upstream**, in the decide/opener that decides *whether* to invoke the id-9
handler for the WB cell — i.e. an "is this cell adjustable/openable in the current
picture mode?" check that precedes the vtable dispatch. (Engine self-test still
green: it pins the known CC WB-tint branch at `0x604e3bd8`.)

Note: `canSelectCursor` (`0x60c75d5b`) gates cursor *landing* and allows WB (pos 4)
in both modes (matches the reporter: cursor reaches WB). So the open-gate is a
**separate** per-cell "can activate/decide" check, distinct from `canSelectCursor`
— that is the thing to pin next.

## Every SCP path delegates WB to the settings DB
Mapped the full SCP actuator vtable `0x60f57d10`: input handlers are
+0x2c up / +0x30 down / +0x34 left / +0x38 right / +0x3c `main_dial` `0x60c74de5`
/ +0x40 `sub_dial` `0x60c750b8` / +0x44 `invidual_act` `0x60c7538a`. Tracing both
ways WB can be changed:
- **Dial path** (`main_dial`): dispatches special cell types (0x118/0x117→
  `0x60c75db9`, 0x55→`0x60c75ee0`, 6→`0x60c75fb9`, 0x81b→`0x60c7608b`) but **WB
  (type 9) falls through to the DEFAULT** at `0x60c74f3b`: `sub_60744fd7` →
  `(settingsObj)->method(id=9, delta, 0)`. The change is delegated to the settings
  DB object.
- **OK/open path**: `invidual_act`(0x900c)→ok posts event `0x1f40`; its runtime
  handler builds the WB adjust screen via the id-9 ctor `0x60c9de9a`, which the
  diff proved is **mode-blind**. So whether it opens is decided before it, again
  by a settings-DB settability query (`canSettingValue` family → DB vtable `+0x24`).

So the SCP UI has **no picmode branch for WB**: every path hands "can WB
change/open now?" to the settings DB. (An earlier draft of this note stopped here
and called the rule "buried in the settings DB". It isn't buried: see below.)

## The answer: one central, table-driven restriction engine (2026-12-12)
Prompted by "various modes gate settings, surely they handle all the gating in one
spot": they do.

**Call chain.** settings singleton (`sub_60744fd7`, vtable `0x609b3cc4`) method
`+0x24` = `0x60745069` → `0x6076efec` (special-cases focus bracketing / stacking
ids `0x360`/`0x36e`, otherwise) → **`0x602a2a77(id, 0, value)`** → `0x602a8804`
→ evaluator **`0x602a82f6`** → lookup **`0x602a88b7`** (32-bucket hash at RAM
`0x61864314`, node = {rule*, next*}). Non-zero result = restricted.

**Rule records are ROM data.** Master array **`0x60372e34`, stride `0x14`, 241
records**, walked by `0x602a8884`. Record layout:

| off | field |
|---|---|
| +0 | u16 setting id |
| +2 | u16 (often `0x7d0`) |
| +4 | ptr → condition groups (16 B each) |
| +8 | u16 group count |

Group: `+0` ptr → conditions, `+4` u16 nConds, `+8` ptr → value map, `+0xc` u16
nMap. Condition (8 B): `{u16 prop, s16 value, u32 getter|0}` (getter 0 → generic
property read `0x602d6bc4`; a few props, strobe/file counts, are computed live).
A group **matches when all its conditions hold (AND)**; first matching group wins
(OR). Map entries are `{u16 from, u16 to}`: in "check" mode a value is allowed only
if it appears as a `to`; in "apply" mode a setting is **forced** `from → to`.

**WB = setting 9 = record `0x60372e84`:**
`{id 9, 0x7d0, groups 0x6034bec8, n=1}` → one condition **`{prop 0x6f (picture
mode) == 9 (Color Creator)}`** → map with **all 13 WB values → 0 (Auto)**. So in
Color Creator only Auto is permitted (menu has nothing to offer), and entering CC
forces WB to Auto. That's the whole lockout.

**Why Olympus did it.** Stock Color Creator applies its hue wheel by shifting the
WB R/B gains (notes/19), so it wants a known Auto base. Our hook 4b already strips
that tint for active look slots, leaving pure camera WB, so with looks the user's
chosen WB is what you'd want. The CC WB calc (`0x604e3a24`) takes the base gains
as input and only adds the tint; it doesn't choose Auto itself.

**Same condition, other settings.** Picture-mode-gated records (`prop 0x6f`):

| record | id | map in CC | likely |
|---|---|---|---|
| `0x60372e84` | 9 | 13 WB values → Auto | **WB mode** |
| `0x60372ec0` | `0x5b` | −7…+7 → 0 | WB fine-tune A-B |
| `0x60372ed4` | `0x85` | −7…+7 → 0 | WB fine-tune G-M |
| `0x60372e5c` | `0x1ac` | 0,1 → 0 | ? (on/off) |
| `0x60372e70` | `0x13d` | 0,1,2 → 0 | ? |

Art filters are gated the same way by picture-mode values 100–123 (e.g. ids
`0x32f`, `0x335`, `0x332`, `0x338`). Records 9, `0x5b`, `0x85`, `0x1ac` **share one
condition array** (`0x6034be58`); editing the condition would unlock all four at
once. Zeroing a record's group count unlocks just that setting.

## The fix: a one-word ROM data edit (emulator-verified)
**WB only:** record `0x60372e84` +8, `nGroups` **`0001 → 0000`**: address
`0x60372e8c`, decoded-image file offset `0x351e6c`. With no groups the rule never
matches.

`cc_profiles/verify_wb_cc_rule.mjs` runs the **real engine** (`0x602a2a77`) on the
real bytes (seeds hash bucket 9 as boot does; stubs only the leaf property getter
and live strobe / file-count queries):

| image | mode | WB Auto | WB preset |
|---|---|---|---|
| stock | Color Creator | allowed | **restricted (0x100)** |
| stock | Natural | allowed | allowed |
| patched | Color Creator | allowed | **allowed** |
| patched | Natural | allowed | allowed |

**PASS.** Optional extras: also zero `nGroups` of `0x60372ec0` / `0x60372ed4`
(`0x60372ec8`, `0x60372edc`) to free A-B / G-M fine-tune in CC. Looks carry their
own per-look A-B/G-M shifts, so whether user fine-tune should stack on top is a
product call.

**Not yet proven (hardware only):** the SCP WB cell opens and lists presets in CC;
a preset's gains reach the CC pipeline (expected: hook-4b slots give exactly that
preset; stock slot 0 tints relative to it); nothing else reads record 9 and
misbehaves. Pure data edit, no code: same risk class as the recipe's other
table edits. Ladder: recipe entry → emulator re-verify of the full image →
flash-ladder rung. No flashing until then.

## L6j: recipe + emulator run (2026-12-12)
`patch/L6j.json` = L6i1 + the three nGroups edits (`0x60372e8c` WB, `0x60372ec8`
A-B, `0x60372edc` G-M; each `0001 → 0000`). Exactly 3 bytes differ from L6i1;
patched main sha256 `28a332035008783b…`, update `726799030b78fd64…`. Emulator
test only; L6i1 stays the flashed build and the patcher's default.

Ran in om-emu's player (`--model E118 --main build/L6j/main.decoded.bin`,
`--nvram off` because E118's port has no NVRAM sites, `OM_EMU_CARD` = a firmware-formatted
card with Caduceus v0.36.1 `LOOKS.BIN`). On Windows om-emu needs the preload shim
`tools/om-emu-winpath.mjs` (its `new URL(...).pathname` idiom breaks on paths
with spaces). **Result, user-driven: in Color Creator the SCP WB cell now opens
and presets are selectable** (stock refuses OK). Not yet checked: A-B / G-M
fine-tune in CC, WB kept across leaving and re-entering CC. Hardware still has to
show the chosen preset's colour in the image.

## RAM test on the camera: PASS (2026-12-12)
**Live layout check first (om-emu, flashed L6i1 image booted natively):** after
boot the rule hash's nodes point straight at the ROM records in image RAM: bucket 9
→ node `0x618643b4` → `0x60372e84` (WB); bucket 27 → `0x60372ec0` (A-B); bucket 5 →
`0x60372ed4` (G-M). No boot-time copy, so a post-boot `memload` takes effect live.

**Slices (dev card root, 512 B, sector `0x60372e00`):** `WBU.BIN` (unlock: the
three nGroups bytes 0, sha256 `89a38012adf36b8f…`) and `WBS.BIN` (the running
sector, sha256 `78c572860839ca37…`). Sector is identical in L6i1 and L6i1-V0 (the
running build; its markers are nowhere near `0x6037xxxx`).

**Shell batch (one connection per power-on; every command ≤ 30 chars):**
```
file memdump W0 a0372e00 512
file memload WBU.BIN a0372e00
file memdump W1 a0372e00 512
```
All `status = 0x0000`. Dumps read back on the PC: `W0` (before) == `WBS.BIN` and `W1` (after) == `WBU.BIN`, byte for byte, so the camera held exactly the expected sector and took exactly the unlock. **Result (user): working perfectly**: in Color Creator
with a look active, the SCP WB cell opens, presets are selectable, A-B/G-M
fine-tune adjust, and the chosen WB shows in photos.

Lessons: `ushell.py` now refuses over-long commands *before* connecting and
retries only the connect (a refused/timed-out connect doesn't use the session).
Never probe port 23 with anything else (`Test-NetConnection` used up a session).

## Step name: L6j (2026-12-12)
First built as "L6i2"; renamed **L6j**, the next shipped step after L6i1. L6j/L6k had been pencilled in by notes/31 for the plugin work, which is the plugin layer **L7** everywhere else, so notes/31 now uses L7 / L7a. Recipe `patch/L6j.json`, made by `cc_profiles/make_wb_unlock.py` (also the update file and the RAM-test slices); build outputs in `build/L6j/` (gitignored).

## Flashed: PASS (2026-12-12)
L6j update (`726799030b78fd64…`) flashed over L6i1-V0 from the dev card; user: all flashed and working. L6j is the current build; `em5ii_patch.py` now builds it, and the branch `wb-colorcreator-unlock` was merged into `main`.

## L6n: WB unlocked in RAW Data Edit's Color Creator too (2026-12-13)
Question: is RAW Data Edit's WB gated by the same check as shooting? **Same engine, its own rules.**
Listing all 241 records shows two more Color Creator WB records, next to the shooting one, that L6j
left alone:

| record | setting | condition | map |
|---|---|---|---|
| `0x60372e98` | `0x1f1` (497) | prop `0x1f9` (505) == 9 (Color Creator) | the same 13 WB values → Auto |
| `0x60372eac` | `0x1f2` (498) | prop `0x1fa` (506) == 9 | the same 13 WB values → Auto |

`0x1f9` / `0x1fa` are the Picture Modes of RAW Data Edit's two saved settings sets (notes/26: their labels
come from menu items 213 / 214; art filters are gated on them just as on `0x6f`, records `0x203` /
`0x204`), and `0x1f1` / `0x1f2` their WB. No A-B / G-M record is gated on them. The user confirmed that
the current look does apply in RAW Data Edit, so freeing its WB is worth having.

**Edit:** group count (record +8) `0001 → 0000` at **`0x60372ea0`** and **`0x60372eb4`**, the same
sector as L6j's three. `cc_profiles/make_l6n.py` writes `patch/L6n.json` (L6m + 2 bytes), the update
(main sha256 `26bec008bc17b158…`, update `4e5e3440d3eb4581…`, which `em5ii_patch.py` reproduces with the
L6n recipe) and the slices `RWU.BIN` (`5ce93928693ae93a…`) / `RWS.BIN` (L6m's sector, `89a38012adf36b8f…`,
the same bytes as L6j's `WBU.BIN`).

**om-emu:**
- `cc_profiles/verify_rawedit_wb_rule.mjs` runs the real engine (`0x602a2a77`) on the built L6m and L6n
  images: L6m restricts a WB preset (`0x100`) for `0x1f1` / `0x1f2` only when their Picture Mode is
  Color Creator; L6n allows it; setting 9 stays unlocked in both. **PASS** (24/24).
- On the booted L6n firmware (debug `call` of `0x602a2a77`, the boot-built rule hash): both sets'
  Picture Modes read Natural (prop value 2), so each record's condition was set to 2 for the call
  (`restore`): with the stock count 1 a preset is **restricted (`0x100`)**, with L6n's 0 it is
  **allowed**, for both records; Auto is allowed throughout. So the live hash does use these records,
  and L6n's byte switches them off.
- Not run: the RAW Data Edit screen itself. The emulator's card has no RAW file to edit.
- Updater (`verify_updater.mjs`): `0x0000`; one flipped bit `0x3211`.

**Next:** RAM test on the camera (one 512-B slice, `file memload RWU.BIN a0372e00`, with
memdumps before and after as for L6j), then a RAW Data Edit check: a settings set on Color Creator
with a WB preset, and the edited JPEG's colour. Then flash.

### L6n RAM test on the camera: PASS (2026-12-13)
One U_SHELL batch: `file memdump RW0 a0372e00 512`, `file memload RWU.BIN a0372e00`,
`file memdump RW1 a0372e00 512`, all `status = 0x0000`. On the PC `RW0` == `RWS.BIN` (L6m's sector,
`89a38012…`) and `RW1` == `RWU.BIN` (`5ce93928…`), byte for byte. **User: all working**: in RAW Data
Edit with a settings set on Color Creator, WB opens with its presets, and the edit follows the chosen WB.
Next: flash L6n.

### L6n flashed: PASS (2026-12-13)
Update `4e5e3440d3eb4581…` flashed over L6m from the dev card. User: all working; WB changed on a RAW in
RAW Data Edit saved a new JPEG with the revised WB. L6n is the current build; `em5ii_patch.py` builds it.
