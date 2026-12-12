# 42 — How a key press travels through the E-M5 II 4.1 GUI

From the button to the screen that acts on it, measured in om-emu (E118, L6j image `28a33203…`) on
2026-12-13 with full instruction traces of UP, INFO and Fn2 pressed in the Super Control Panel's
picture-mode bar (GUI state `0x0407`, Color Creator highlighted), plus the decoded main image.
Addresses are E-M5 II 4.1, base `0x60021020`. Nothing here was run on the camera.

The worked example throughout is the question behind L6k: **why does UP do nothing in the
picture-mode bar, and where can it be made to open the Color Creator wheel?**

## Summary

A key goes through five stages in three tasks. Every stage is table-driven, and a key can stop at any
of them:

| # | Stage | Task (stack) | Code | Table | UP in the bar |
|---|---|---|---|---|---|
| 1 | Raw key → GUI code | key task (`0x6121c6xx`) | `0x60baa2b0` | `0x60dd7e94` {raw, code} | raw `0x34` → `0x01000006` |
| 2 | GUI code → menu message | GUI task (`0x612328xx`) | `0x60ba4554` | `0x60dccfcc`, 48 × 16 B | entry 4 → event 8, message `0x9004` |
| 3 | Global event filter | menu task (`0x612365xx`) | `0x60cec1d1`, called at `0x60bb43dc` | case table `0x60fa8bf0` | not consumed |
| 4 | Keymap dispatch for the GUI state | menu task | `0x60bc5dd5`, called at `0x60bb43fa` | keymap object `*0x615e9970` | **found**, index 2 → handler `0x60cb7c0e` |
| 5 | Active page's key handling | menu task | base switch `0x60c63ef8`, then the page's vtable +44 | `0x60f49c7c` | page method returns 0: **dropped here** |

INFO takes the same path to stage 5, where its case (`0x60c64221`) acts on it. UP's case reaches the
bar page's own key method, which turns it down without offering it to any child widget (§5).

## 1. Key task: raw key to GUI code

- UI_IN reports the button (`EV_PRESS_UP_KEY`, UI_IN code `0x02000005`). The key task's translation
  `0x60baa2b0` maps the raw key through the 8-byte table **`0x60dd7e94` {raw, GUI code}** (UP raw `0x34`).
- It posts the GUI code to the GUI task's queue: `0x60bac347`, then `0x60bacbbc` → kernel send
  (`0x607079c0`).
- Press and release are separate codes, release = press + 1:

| Key | Press / release GUI code |
|---|---|
| UP | `0x01000006` / `0x01000007` |
| INFO | `0x0100002a` / `0x0100002b` |
| Fn2 | `0x01000072` / `0x01000073` |

This stage is shared by every screen, so a hook here sees every key everywhere.

## 2. GUI task: GUI code to menu message

- `0x60ba4554(obj, code, count, table)` walks a table of 16-byte entries
  **{GUI code, event, value, handler}**. On a match it stores the event at obj+32 and the value at
  obj+96 or +104, calls the entry's handler if there is one, and returns 1.
- From the SS_MENU_LV states the table is **`0x60dccfcc`, 48 entries**. UP is entry 4 (event 8), INFO
  entry 25 (event `0x25`), Fn2 entries 32–35 (handler `0x60b8fa9a`). Other states pass other tables:
  OK in the live view and SCP used `0x60dc9068` (75 entries) and `0x60dcf718` (24). The call sites are
  `0x60ba70d5` and `0x60ba7105`.
- A second switch at `0x60ba9dbe` (hashed table `0x60dd7cf4`) also branches on the GUI code. For UP and
  INFO the rest of the GUI task's work is the same apart from a short loop at
  `0x60b98831`–`0x60b98842` that UP runs.
- The GUI task then sends the **menu message**, a 16-bit `EVT_*` id, to the menu task.

### Menu message ids

The firmware names them: a table at **`0x60fa70d8`** has 397 × 8-byte entries {u16 id, name pointer},
ids `0x9000`–`0xf807`. The key messages come in ON/OFF pairs (ON even, OFF = ON + 1):

| Id | Name | Id | Name |
|---|---|---|---|
| `0x9000` | `EVT_KEY_1ST_RELEASE_ON` (half press) | `0x9014` | `EVT_KEY_INFO_ON` |
| `0x9002` | `EVT_KEY_2ND_RELEASE_ON` (full press) | `0x9016` | `EVT_KEY_DELETE_ON` |
| `0x9004` | **`EVT_KEY_UP_ON`** | `0x9018` | `EVT_KEY_EXPANSION_ON` |
| `0x9006` | `EVT_KEY_DOWN_ON` | `0x9031` / `0x9032` | `EVT_ST_CHANGE_SUB_DIAL` / `_MAIN_DIAL` |
| `0x9008` | `EVT_KEY_LEFT_ON` | `0x9034`–`0x9037` | `EVT_KEY_{LEFT,RIGHT,UP,DOWN}_LONG_ON` |
| `0x900a` | `EVT_KEY_RIGHT_ON` | `0x903e` | `EVT_KEY_OK_LONG_ON` |
| `0x900c` | `EVT_KEY_OK_ON` | `0x9057` | `EVT_KEY_FN_ON` |
| `0x900e` | `EVT_KEY_MENU_ON` | `0x9059` | **`EVT_KEY_FN2_ON`** |
| `0x9010` | `EVT_KEY_PLAY_ON` | `0x905b` / `0x905d` | `EVT_KEY_FN3_ON` / `EVT_KEY_FN4_ON` |
| `0x9012` | `EVT_KEY_MOVIE_ON` | `0x9100` | `EVT_TOUCH_PANEL` |

How the camera's physical Fn buttons map to `EVT_KEY_FN*` hasn't been checked. In the captures, Fn2
(om-emu control `exp`) arrives as `0x9059` `EVT_KEY_FN2_ON`.

## 3. Menu task: the event loop and the global filter

The menu task's loop at `0x60bb4388`… handles one message at a time:

```
0x60bb43dc  call the global filter 0x60cec1d1      (L6j: jmp 0x60d94af0, our HUD hook, which calls it)
0x60bb43e3  if it returned 1 -> consumed, back to the loop (0x60bb4388)
0x60bb43f4  a0 = *0x615e9970 (the current state's keymap), d0 = message id
0x60bb43fa  call 0x60bc5dd5  (keymap dispatch, §4)
0x60bb4407  call 0x60bc5eee; store the status in 0x615e9988
```

- **The global filter `0x60cec1d1`** (notes/30 §1 lists its call site as our HUD hook point) switches on
  the message id. Ids below `0x9005` go straight to its default at `0x60cec40f` (test at `0x60cec293`).
  The rest are looked up in a hashed case table at **`0x60fa8bf0`** (64 × {id − `0x9004`, case}). Cases
  include all `*_OFF` keys → `0x60cec330`, the dials `0x9031`/`0x9032`, `*_LONG_ON` → `0x60cec327`,
  touch `0x9100`, the live-view tick `0xf001`, and Wi-Fi and battery status.
- For UP it doesn't consume the message. (An earlier reading of this range test as "where UP is
  dropped" was wrong; the message carries on to §4.)

## 4. Keymap dispatch for the current GUI state

**`*0x615e9970`** is the menu task's **state machine**. Its first two bytes are the GUI state that om-emu
reports (big-endian: parent `SS_*`, child `ID_ST_*`); the GUI task reads the same bytes. `0x60bc5dd5`
looks the message id up in the current state's keymap (`0x60bc5f13`; not found = `0xffff`), maps the hit
to a handler index and calls the handler (`calls` at `0x60bc5e5c`) with (a0, d0 = message, a1, d1).

**The handler's return value is the next state** (`parent << 8 | child`; 0 = stay). On a change the
dispatcher calls the old state's exit hook (`0x60bc5ea7`, table +24), writes the two state bytes
(`0x60bc5eb2` / `0x60bc5ebc`), and calls the new state's enter hook (`0x60bc5ee8`, table +20). Every GUI
state change goes through here; a write-watch on the state bytes finds only these two stores.

Its status:

| Status | Meaning |
|---|---|
| 0 | dispatched |
| 1 | no keymap object |
| 2 | index or count overflow |
| 3 | message not in this state's keymap: exit **`0x60bc5e14`** (`mov 3,d0`) |
| 4 | found, but the handler pointer is null |

The keymap object: +0/+4 accessor base, +6 (u16) number of codes, a keycode array (stride 8) searched
linearly, a byte- or word-sized handler-index table (chosen by +28), and a press→repeat/release
callback pair at +20/+24 that fires when a handler returns 1 (long-press repeat). This layout comes
from the other agent's disassembly of `0x60bc5dd5`/`0x60bc5f13`. The traces confirm the found and
not-found paths and the indices below.

Measured in the bar (state `0x0407`):

| Message | Found? | Handler | Pointer slot |
|---|---|---|---|
| `0x9004` UP on | yes, index 2 | `0x60cb7c0e` | `0x60f8071c` |
| `0x9005` UP off | yes, index `0x35` | | |
| `0x9014` INFO on | yes, index `0xa` | `0x60cb7ddd` | `0x60f8073c` |
| `0x9059` Fn2 on | yes, index `0xd` | `0x60cb827a` | `0x60f80738` |
| `0x905a` Fn2 off | **no: status 3**, the only status 3 in these captures | | |

The handler pointers are an array around `0x60f80714`; each handler is referenced only there.
**UP's handler `0x60cb7c0e`** is a forwarder: if there's an active panel (`*0x615f76cc`), it passes the
message to it (`0x60c61dae`, then `0x60c63ef8`) and returns 0. INFO's handler forwards the same way,
then goes on to write settings itself (`0x60744fd7`, `0x607453dd` → the restriction engine at `0x602a2921`).

## 5. The active page: where UP is dropped

**`0x60c63ef8`** is the base page class's key switch, referenced by 43 page vtables. It stores the
message at page+20, then looks up (id − `0x9003`) in a 16-slot hashed table at **`0x60f49c7c`**:

| Id | Case | Id | Case |
|---|---|---|---|
| `0x9004` UP on | `0x60c63f55` | `0x900c` OK on | `0x60c6410d` |
| `0x9006` DOWN on | `0x60c63fb2` | `0x9012` MOVIE on | `0x60c641c5` |
| `0x9008` LEFT on | `0x60c6400f` | `0x9014` INFO on | `0x60c64221` |
| `0x900a` RIGHT on | `0x60c6406c` | `0x9016` DELETE on | `0x60c64166` |
| `0x9031` sub dial | `0x60c640eb` | `0x9032` main dial | `0x60c640c9` |
| `0xf801`, `0xf802`, `0xaf01` | dial end, key repeat, cursor reset | other ids | `0x60c642f4` |

**UP's case `0x60c63f55`:** if `*0x615f57dc` is 0, it calls the page's **vtable +44** with the message
and keeps the result. It then runs the shared after-key step `0x60bada21` (INFO runs it too) and
branches on page+28 bit 0.

For the bar page, vtable +44 is **`0x60c99b7c`** (its only reference is the vtable word
**`0x60f75348`**). That method calls the page's callback at +44, **`0x60c99ce6`**, which would pass the
key to the focused child: a u16 at page+118 picks an entry of the child list at page+120. In the bar
the u16 at **page+118 is 1**, which makes `0x60c99ce6` return 0 straight away (`0x60c99cf8` →
`0x60c99d54`). `0x60c99b7c` then returns 0 too (its 500 ms timer at `0x60cedbb0` only runs on a 1).
**Nothing handles UP, and nothing changes.**

INFO's case `0x60c64221` calls `0x60c99c88` → `0x60c9ad95` instead and closes the bar.

## 6. Hooking UP for L6k

Each option below needs the same gate: setting 262 == `0x6f` (the bar belongs to the Picture Mode item)
and setting `0x6f` == **21** (Color Creator highlighted).

| Option | Where | Sees | Notes |
|---|---|---|---|
| **A** | The bar page's vtable +44 word **`0x60f75348`** (`0x60c99b7c` → stub) | keys sent to this page class only | A data edit, like L6j. The stub handles `0x9004` when the gate holds, otherwise tail-calls `0x60c99b7c`. Every SCP item's bar uses this page class, so the setting-262 test is needed. **Recommended.** |
| B | UP's keymap handler pointer **`0x60f8071c`** (`0x60cb7c0e` → stub) | UP in every state whose keymap uses this array | Also a data edit. Needs a GUI-state check (`0x0407`) as well. |
| C | The base page switch's UP slot in `0x60f49c7c` | UP on all 43 page classes | Too wide. |
| ✗ | The status-3 exit `0x60bc5e14` | keys missing from the keymap | **UP never reaches it** in this state. |
| ✗ | The global filter's range test `0x60cec29b` | every message | Not where UP is dropped (§3). |

How Fn2 opens the wheel (§8) gives a fourth option, used for the L6k RAM test: give UP's entry in the
GUI table (§2) a handler.

| Option | Where | Sees | Notes |
|---|---|---|---|
| **D** | UP's handler word in `0x60dccfcc` entry 4, **`0x60dcd018`** (stock 0) → stub | UP in every SS_MENU_LV state, in the GUI task | A data edit. The stub checks GUI state `0x0407` plus the gate, then makes Fn2's two calls (§8). Runs in the same task as Fn2's handler. **Used for L6k.** |

## 8. How Fn2 opens the Color Creator wheel

Traced in om-emu from the live view, with Fn2 = Multifunction (setting `0x31` = 437) and the
Multifunction choice set to Color Creator (setting 437 = 6, chosen by holding Fn2 and turning the main
dial two notches). The wheel opens on the **release**.

1. Key task: Fn2 press/release → GUI codes `0x01000072` / `0x01000073`.
2. GUI task, live view: the common table **`0x60dd5a0c`** (84 entries) maps both to **`0x60b8faf2`**. That
   reads Fn2's function (`0x60b8cf21`: setting 0x31 → 437) and re-dispatches the press/release as the
   **Multifunction button** codes `0x0100002e` / `0x0100002f`.
3. The live-view release table **`0x60dcf408`** (12 entries) maps `0x0100002f` to **`0x60b9b528`**:
   - `0x60b8d03b` reads setting 437 and maps it through `0x60dbb86c` to a function code
     (6 → **`0x2e`**, Color Creator). 23 and 84 take their own paths.
   - otherwise **`0x60ba071a(d0 = function code, a0, a1)`**, then `0x60b93fc7(7, a0, a1)` only if
     `(96,a1) == 1` (it isn't in the trace: `0x5800`).
   `0x60ba071a` fills the **direct-select request** (writes 681 and 684) and sends
   **`0x9713 EVT_START_DIRECT_SELECT`** to the menu task (via `0x60bacf69`, table `0x60de19b8`).
4. Menu task, live view: `0x9713`'s handler **`0x60c60b4a` is only `return 0x0201`**
   (`SS_REC/ID_ST_DIRECT_PREPARE`).
5. `0x0201`'s **enter hook `0x60ccd78b`** loads the request (`0x61a6bea8`, through the GUI object's
   method +36) and looks the function up (`0x615f7730`, from setting 437). Found: it posts
   **`0xa309 EVT_DIRECT`** (`0x60ccd96e`). Not found (`0x615f7730 == 2000`): it posts
   **`0x9626 EVT_REQ_DISP_BLACK_SCREEN`** (`0x60ccd981`), and its handler takes the machine to
   `0x0104 SS_COMMON/ID_ST_BLACK_SCREEN`, which nothing leaves.
6. EVT_DIRECT's handler `0x60ccd6f6` → `0x60c61c24(0x12, 0x13a8)` → `0x60c618dd` → the Screen-129 builder
   `0x60c77393` → `showpanel(129, 1)` (notes/41 §16), and returns **`0x0202 SS_REC/ID_ST_SETVAL`**. Panel
   129, writes `[681,0,0,0] [684,0,0,0] [111,0,21,0]`.

In the bar, `0x0100002e`/`0x0100002f` map to a different handler (`0x60b8fa1d`, menu table entries
27–29), which is why Fn2 does nothing there.

**Caveat:** step 5 picks the function from setting 437, not from the code passed in step 3. With 437 ≠
Color Creator, the same path would open whatever the Multifunction choice is.

### The L6k hook (v4): both halves, as Fn2 does them

In the picture-mode bar (state `0x0407`) neither half of steps 3–4 is wired: UP has no GUI handler,
and the bar's handler for `0x9713` is **`0x60cb81fc` = `return 0`** (slot **`0x60f80760`**, referenced
only there). v4 makes two data edits and adds one GUI stub:

| Edit | Where | Stock → v4 |
|---|---|---|
| GUI half | UP's GUI handler word, `0x60dccfcc` entry 4: **`0x60dcd018`** | 0 → `0x60644880` (`up_gui`, 85 B over the unused `"** imgbuff mode **"` help text) |
| Menu half | The bar's `0x9713` slot **`0x60f80760`** | `0x60cb81fc` (`return 0`) → **`0x60c60b4a`** (`return 0x0201`, the live view's own handler) |

`up_gui` (`build/l6k-emu/up_gui.S`): if the state is `0x0407`, setting 262 == `0x6f` and setting `0x6f` ==
21 (settings through `0x60b923f1`), it makes Fn2's GUI call `0x60ba071a(0x2e)` (and `0x60b93fc7(7)` under
the same `(96,a1)` test, not taken). UP still goes on to the menu as stock (next 8).

**om-emu result (2026-12-13):** UP on the bar goes `0x0407` → `0x0201` → `0x0202 SETVAL`, panel 129,
writes `[681] [684] [111,0,21]`: the same dispatch sequence as Fn2 (`0x9713` → `0x60c60b4a` → enter hook
→ `0xa309` → `0x60ccd6f6`). OK leaves to the live view; the SCP and UP in its grid still work.

**Camera RAM test (2026-12-13, L6j firmware + the three v4 sectors over U_SHELL):** UP on the Color
Creator bar opens the wheel, and both dials adjust it. Files: `build/l6k-emu/make_slices.py`
(UPU/MSU/TBU.BIN, loaded in that order at `0xa0644800`, `0xa0f80600`, `0xa0dcd000`).

**What failed first, and why** (each locked the camera's controls in a RAM test):
- v1/v2, GUI half only: the request was filled and `0x9713` sent, but the bar's handler returned 0, so the
  machine stayed in `0x0407` with a direct-select pending.
- v3, menu half only (UP's menu handler `0x60f8071c` returning `0x0201`): the state moved, but with no
  request the enter hook posted EVT_REQ_DISP_BLACK_SCREEN → `0x0104`.

The WB bar showed the way: OK on the WB item goes to its own state `0x0408 ID_ST_MENU_FUNC_DIRECT_WB_REV`
(panel 234), and a write-watch on the state bytes found the menu task's dispatcher writing every
change.

### The UP hint

The bar's label is string **1270** ("Color Creator", or the look name once hook 9 has LOOKS.BIN),
fetched through `GetString` `0x60bc57e0` (caller `0x60bf3c27`). The UI font draws inline icon tokens
`@Axxx@`; **`@A067@` is the UP-key arrow** (white, the label's colour: the green arrow images 78 / 103 / 73
/ 74 are bitmaps for image-item widgets, which the bar has none of).

`hint_hook` ([`cc_profiles/l6k_hint.S`](../cc_profiles/l6k_hint.S), 228 B at `0x60644900`) is put in
front of the existing GetString chain: `0x60bc57e0`'s first instruction, L6g's `jmp 0x605f6440`, becomes
`jmp 0x60644900`. For id 1270 in state `0x0407` with setting 262 == `0x6f` it calls the chain for the
normal text and returns it with `" @A067@"` appended (copied to `P+7072`, the LOOKS heap), or the static
`"Color Creator @A067@"` before LOOKS.BIN. Every other lookup goes on to `0x605f6440` unchanged.
**Camera RAM test (2026-12-13, fourth sector GSU.BIN at `0xa0bc5600`): "Color Creator ▲" on the bar, other
modes plain, UP still opens the wheel.** **Flashed as L6k 2026-12-13: PASS** (with LOOKS.BIN: the camera's screenshot SHOT0089 shows the bar label "Velvia ▲" on Color Creator). The look-name form ("<look> ▲") was not on that card; it uses
the same path with hook 9's string.

### Ladder step L6k

[`cc_profiles/make_l6k.py`](../cc_profiles/make_l6k.py) writes `patch/L6k.json` (L6j + 6 edits, 322 B):
the two stubs ([`l6k_up.S`](../cc_profiles/l6k_up.S), [`l6k_hint.S`](../cc_profiles/l6k_hint.S), checked
against the RAM-tested bytes), the GUI word `0x60dcd018`, the menu slot `0x60f80760`, the GetString jump,
and a NUL at `0x606447fa` so the debug shell's `imgbuff` help (printed from `0x60530dec`) ends after its
title instead of running into the code. Its four code sectors equal the RAM-tested slices byte for byte.
Checks (2026-12-13): `em5ii_patch.py` with the L6k recipe rebuilds the same update
(`9bceecd3125c9952…`); the camera's updater in om-emu accepts it (`0x0000`) and rejects a 1-bit flip
(`0x3211`) and a header mismatch (`0x3202`); the new jumps go to section 3, loaded before the sites
(section 5); the built image in om-emu shows "Color Creator ▲", "Pop Art" plain, and UP reaches `0x0202`.

### The UP arrow above the icon (L6l)

Stock bars mark keys with yellow-green arrows (the ◀ ▶ at the strip's ends), not with font icons: the
font's glyphs are 2-bit ink coloured by the label, and none of the `@Axxx@` tokens 0x00–0x117 is
coloured. So L6l draws the firmware's own ▲ (image 747, 24 × 10, palette (229,255,0)) as image
widgets in the strip panel, just under the bar's top line (y 412..421) and above the icons (y 422).

- **GUI tree in the bar (state `0x0407`):** current panel (GScreen+412, id 175) → container 3842 →
  strip panel 178; its slots are ids 3999, 4001 … 4011 (64 × 48 at x = 127 + 67k, y 422). The
  highlighted Color Creator icon is image 3440; the strip sets each slot's image through the helper
  `0x60cd8fca` → `call 0x60bf082c` (SetHandle's body), which stores the image record word
  (table `*(0x615f553c)` + 4·id) at slot+172.
- **Why two hooks:** the strip sets its slot images after the GUI event filter, so a sync in the event
  hook alone lags one step (the arrow showed over the icon next to Color Creator). `arrow_post` (end of
  hud_hook, `0x60d94b37`) only creates the seven arrows, once per strip panel; `sh_hook` (the call at
  `0x60cd8fe9`) decides each arrow as its slot's image is set. `want` is the one test both use.
- **Camera-only failure, first RAM test:** the white ▲ was gone (the GetString write took), the dumps
  matched the build, but no arrow showed. A debug build creating the arrows visible showed all seven at
  bar open, then only Color Creator's after one scroll: creation and `sh_hook` both work, and an image
  widget created hidden never draws on the camera (om-emu draws it). Fix: create visible, then
  `arrow_post` syncs all seven from slot+172 at once, which also covers opening the bar on Color Creator
  (the slots are set before the arrows exist).
- **Second RAM test, 2026-12-13: PASS** — arrow above Color Creator only, UP opens the wheel
  (camera screenshot SHOT0094: "Velvia" with the ▲ above the highlighted icon). Arrow
  block sha256 `5158de8de248a2b9…` (pinned in `make_l6l.py`); update `05581be65eb6c52f…`, accepted by
  the camera's updater in om-emu (`0x0000`; 1-bit flip `0x3211`).
- **Flashed 2026-12-13: PASS** — the arrow above Color Creator, UP opens the wheel.

### MENU on the wheel, and its Quit hint (L6m)

- **Symptom (camera, after L6l):** MENU on the Color Creator wheel switched the picture mode to
  Natural, whether the wheel came from UP or Fn2. In om-emu, UP → MENU set picture mode to 0 (a blank
  emulator's setting 1512); om-emu's Fn2 is Highlight & Shadow by default, so it did not show there.
- **Found:** `capture.mjs` on the MENU press logged the setting write `111 = 0`; scanning the trace for
  calls with `d0 = 111` led to `0x60ccd2bf`, stock code: on MENU (`0x900e`) in the CC screen (`5032`)
  it reads setting 1512 and writes it to 111, or 1 (Natural) if not settable. The CC screen's entry
  (`0x60ccd876`) saves 111 to 1512 only when 111 != 21 (`0x60ccd899 cmp 21,d0; beq`), and
  `0x60c6adf4` / `0x60cbbca8` reset 1512 to 1. So opened from Color Creator, MENU restores a stale value.
- **Fix:** `beq` → `nop nop`. In om-emu (RAM write), UP → MENU twice kept 21, and 1512 read 21.
- **Quit hint:** the user saw the wheel's "MENU" hint hidden by the look name. SHOT0095-97: the
  bottom-left label is stock "Quit [MENU]", and hook 9b replaces it. Chosen layout: both on one line,
  "Quit [MENU] 01: Velvia" (`l6m_wheel.S`). om-emu does not draw Screen 129, so the label was first
  seen in the RAM test.
- **RAM test 2026-12-13: PASS** (four sectors): label "Quit [MENU] 01: Velvia" with the MENU icon;
  slot 0 plain "Quit [MENU]"; MENU from Color Creator keeps it; Fn2 from Natural then MENU returns to
  Natural (SHOT0099: "Quit [MENU] 01: Velvia"; SHOT0098: slot 0). The dumps matched the slices.
  Stubs sha256 `84302633cca044f5…` (pinned in `make_l6m.py`); update `5a3a5e2d1a9e12fa…`,
  accepted by the camera's updater in om-emu (`0x0000`; 1-bit flip `0x3211`).
- **Flashed 2026-12-13: PASS.**

## 7. Reproducing

Tools in `build/traces/` (gitignored, along with the traces):

```
node capture.mjs <label> <key>[+<key>...] [settleMs]   # full exec trace around one press (debug API)
python sdiff.py  a.trace b.trace                       # diff the GUI task's pc streams
python tdiff.py  a.trace b.trace 61236000 61237000     # the same for the menu task
python calls.py  x.trace <pc_hex> [occurrence]         # call tree from a pc
```

Capture with the bar already open, and press the keys from the API back to back: the bar times out to
the live view within tens of seconds. **Don't press RIGHT or LEFT in om-emu's SCP:** it enters
`0x0406 ID_ST_ANIMATION` and never comes back (an emulator limit), and only a restart recovers it.
