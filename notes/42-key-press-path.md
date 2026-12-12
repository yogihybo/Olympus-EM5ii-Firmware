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

Each GUI state has a keymap object; **`*0x615e9970`** is the current one. `0x60bc5dd5` looks the message
id up (`0x60bc5f13`; not found = `0xffff`), maps the hit to a handler index and calls the handler
(`calls` at `0x60bc5e5c`). Its status:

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
4. The GUI enters the direct-select state. The per-state start table `0x60de19b8` makes it send
   **`0x9713 EVT_START_DIRECT_SELECT`** to the menu task (`0x60bacf69`).
5. Menu task: that handler (`0x60c60b4a`) reads 437 again (d2 = 6) and posts **`0xa309 EVT_DIRECT`** to
   itself (`0x60ccd96e`, via `0x60ced764`).
6. EVT_DIRECT's handler → `0x60c61c24(0x12, 0x13a8)` → `0x60c618dd` → the Screen-129 builder `0x60c77393`
   → `showpanel(129, 1)` (notes/41 §16). The GUI ends in `0x0202 SS_REC/ID_ST_SETVAL`, panel 129, writes
   `[681,0,0,0] [684,0,0,0] [111,0,21,0]`.

In the bar, `0x0100002e`/`0x0100002f` map to a different handler (`0x60b8fa1d`, menu table entries
27–29), which is why Fn2 does nothing there.

**Caveat for the stub:** the menu side (step 5) picks the function from setting 437, not from the code
passed in step 3. With 437 ≠ Color Creator, UP would open whatever the Multifunction choice is. Not yet tested.

### The L6k stub (emulator and camera RAM test)

`build/l6k-emu/up_wheel.S` (85 B at `0x60644800`, over the unused `"** imgbuff mode **"` help text) is
installed as UP's handler (option D). If `*(u16 BE *)*0x615e9970 == 0x0407` (the GUI state om-emu
reads), setting 262 == `0x6f` and setting `0x6f` == 21 (both through `0x60b923f1`), it calls
`0x60ba071a(0x2e)`, then `0x60b93fc7(7)` under the same `(96,a1)` test.

**om-emu result (2026-12-13):** UP on the bar passed the gate and made the first call (as Fn2 does),
then the GUI went to `0x0104 ID_ST_BLACK_SCREEN` and stopped taking keys. om-emu doesn't render the
Color Creator wheel, so the camera RAM test decides.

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
