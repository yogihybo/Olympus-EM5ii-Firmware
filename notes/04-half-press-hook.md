# 04 — Half-press hook investigation (2026-12-01)

Goal: the SD-card loader's trigger — the half-press handler hook site + its task ID
(Caduceus loads once, at first half-press, and checks it runs in the half-press task).

## What the half-press actually is (identified)

The shutter 1st-stage (half-press) event is **`EV_PRESS_1ST_RELEASE`**; the API is
**`API_1ST_RELEASE`** / **`API_WUI_1ST_RELEASE`**. (Not `API_LEVER_SW_1`, which is the
Fn/mode lever.) Symbol set is present and parallel on both bodies:

| symbol | PEN-F addr | E-M5 II addr |
|---|---|---|
| EV_PRESS_1ST_RELEASE | 0x60959252 | (present, enum table) |
| API_1ST_RELEASE | 0x6098b646 | 0x6099c... (parallel block) |
| API_WUI_1ST_RELEASE | 0x6098b581 | (parallel) |

## PEN-F handler-region leads (string xref)

- Event-name **enum tables** (ignore for the handler): 0x6095ab6c.., 0x60702xxx.
- **Real API-reference sites** (handler region): **0x606fc098**, **0x606fc17c**
  (WUI 1st-release API), and **0x60ba242f**.

These are the anchors to follow into the dispatch and then twin-match to E-M5 II.

## RESOLVED (short-disasm / structured-table trace — 2026-12-02)

> **Correction to an earlier draft of this note.** A first pass claimed the half-press
> event id was `0x2d` and listed section-2 "handler candidates" (0x6063453c, 0x6063e9d8,
> 0x60238838, …) found by window-matching. **Both were wrong.** Dumping those addresses
> showed they are function-**name strings** (e.g. `rec_bracket_update_rawjpeg_exif`) in a
> rodata `{id, name_ptr}` enum — the window method matched string bytes, not code. Those
> candidates are retracted. The findings below are read directly from code/tables.

### Event id (corrected)
Event-name table E-M5 II @ **0x6096a834**, PEN-F @ **0x6095ab68** (both `{id, name_ptr}`):

| id | event |
|---|---|
| 0x2b | (prev) |
| **0x2c** | **EV_PRESS_1ST_RELEASE**  ← half-press DOWN (Caduceus trigger) |
| 0x2d | EV_RELEASE_1ST_RELEASE  (half-press let-go) |
| 0x2e | EV_LONG_PRESS_1ST_RELEASE |

`0x2c` is identical on PEN-F and E-M5 II. (Earlier `0x2d` was off by one — that's the
*release*.) Also: `API_1ST_RELEASE` = API #2, `API_WIFI_1ST_RELEASE` = #39 (from the
numbered API name strings at 0x6099afxx).

### Two code paths, both found and read

**(A) Event POST (set-pending-bit) path** — table **T1 @ 0x60db3898**, post-dispatcher
~**0x60b6ceb0** (loads T1 base 0x60db3894 via `fc dd`). Each id has an 18-byte veneer that
ORs a per-event bit into pending-flag word **@0x6198334c**:
`id 0x2a→bit0x01, 0x2b→0x02, 0x2c→0x04, 0x2d→0x08, 0x2e→0x10 …`. Hooking here only sets a
flag — not the Caduceus target.

**(B) Event HANDLER table (the Caduceus hook target)** — table **T2 @ 0x60df6304**, a
`{handler_ptr:u32, id:u32}` registration list (ids not globally monotonic ⇒ linear-search
dispatch). Phase proven by the handler bodies: the run 0x2c/0x2d/0x2e are a uniform family
(same callee, immediate `85 01 / 85 02 / 85 03` = OLY press-code 1/2/3), and press=1 fits
EV_PRESS. Therefore:

> **EV_PRESS_1ST_RELEASE (id 0x2c) → handler `0x60be2dd7`** — 49-byte handler, emits OLY
> press-code 1. **Hook = divert this T2 slot's pointer, chain to the original.** Handler
> ptr is written into the table at 0x60df639c.

Sibling handlers for cross-check: 0x2d→0x60be2e08 (code 2), 0x2e→0x60be2e39 (code 3).

### Task table (structure resolved, owning task not yet pinned)
Task table @ ~**0x6003a0fc**, 28-byte records `{id, 0, 0, entry, prio, stack, 0}`.
Verified against the known SD-updater: task **95** (0x5f) entry **0x60b5e53d** sits at
0x6003a128/0x6003a134 exactly. The handler's **owning task is NOT reliably read from code
region** (task code is shared/libraried; nearest-entry heuristic is invalid here, and T2's
base is reached via an event-group registry with no direct xref — a `0xfe0c` group marker
precedes it).

## caduceus-ep7 cross-reference (2026-12-02) — CORRECTS the hook model

Cloned `cakelesscoder/caduceus-ep7` (Apache-2.0, E-P7 body) and read its proven loader
recipe (`docs/FIRMWARE_GUIDE.md` §8, `docs/ATLAS.md`). **The real Caduceus loader hook is
NOT the low-level `{handler,id}` dispatch slot (0x2c → T2). It is one layer up:**

- EP7 hook @ **0x602c805f**, inside `api_event_check_release_notice` (aka `trig_tracker`,
  0x602c818c), in the **HLS_EVENT task's** trigger tracker. It replays the overwritten
  `call 0x602c818c,[d2,d3,a2,a3],36`.
- Fires on **every half-press event `0x02000100`** ("HLS" event). Gate is cheap and checks
  **the running task is HLS_EVENT** — EP7 reads the live tid from a .bss slot **0x622cbcc0**
  (so the "task id" is a runtime value stored by the task, NOT a cre_tsk constant).
- `a0` = event ptr; the event record is in the handler's frame.

So the deliverable for the E-M5 II loader trigger is the **HLS_EVENT** equivalents, not a
task-number constant.

### E-M5 II HLS subsystem — present, same shape (resolved)
- Strings: **`HLS_EVENT`** @0x609656e3, `HLS_ACTTSK` @0x609656ed/0x60964a9f,
  `HLS_CALLBACK` @0x60964a92, `CHLS_API_EVENT` @0x6009d63c, `HLS_EVENT STOPDIG`.
- **HLS task-create code @ 0x606cd12a** (loads name "HLS_EVENT" via `fc dc`; loads
  0x606cd15e via `fc dd` — the **HLS_EVENT task entry ≈ 0x606cd15e**); HLS_ACTTSK create at
  0x606cd14e. (The 7-record task-table slice at 0x6003a0f0 covers tasks 93–99 only; HLS is
  created here, tid assigned dynamically like EP7.)
- Raw dword `0x02000100` occurs 429× (also a common flag) — anchor on HLS_EVENT, not the
  bare constant.

## PINNED — E-M5 II HLS_EVENT trigger, from the function DB (2026-12-02)

Resolved with the native objdump DB (notes/07). The HLS_EVENT task and its half-press path
are fully traced; the hook is **cleaner than EP7's** (no tid gate needed).

### HLS_EVENT task body (exclusive chain)
- **Task entry 0x606cd15e** (registered at create site 0x606cd12a → cre_tsk `sub_60069cad`).
  Entry → init `sub_606ccf98` (= `OlyHfwEventManager.cpp` singleton getter, obj @0x615dee1c)
  and → **main loop `sub_606cd1ac`**.
- **`sub_606cd1ac`** (caller `sub_606cd0fe` ← `sub_606c6969`): per iteration it fetches one
  event via **`sub_606cd49b`**, which does **`call appevent::Wait_Event` (0x602d4211) @0x606cd4a8**
  and returns the event into `(4,sp)`; then dispatches it (incl. `sub_6093a794`
  = `Com_EvSenderManager.cpp` at call site 0x606cd20c).
- **Exclusivity confirmed:** `sub_606cd49b` ← only `sub_606cd1ac` ← only `sub_606cd0fe`/entry.
  This code runs **only in the HLS_EVENT task**.

### Half-press event codes (appevent layer)
`sub_602d483b` (the appevent processor inside `Wait_Event`, called by `appevent::Wait_Event`
and `appevent::Wait_ExecuteEvent`) recognises the release-notice family at 0x602d487e:
**0x02000100 = 1st-release PRESS**, 0x02000101 = release, 0x02010100/0x02010101 = WiFi
variants — all dispatched via `sub_602d4770`. (This appevent code is the layer EP7/the loader
hook; distinct from the low-level `0x2c` key-enum in the earlier section.)

### Hook recommendation (no tid gate)
Overwrite the **`call appevent::Wait_Event` at 0x606cd4a8** (in `sub_606cd49b`) with a `jmp`
to the loader stub: the stub replays `call 0x602d4211,[d2,d3,a2,a3],0x54`, then on the first
time the fetched event is a half-press (0x02000100) triggers the one-time SD load (notes/05),
then returns normally. Because `sub_606cd49b` is HLS-task-exclusive, the context is guaranteed
— **the EP7 tid gate (and its 0x622cbcc0 slot) is unnecessary here.** (EP7 needed it only
because it hooked the shared checker `api_event_check_release_notice`; the E-M5 II analog of
that shared path is `sub_602d483b`, usable as a fallback *with* a tid gate if ever needed.)

## CORROBORATED — EVENT_HALFPRESS = 0x02000100 (2026-12-02, static, multi-site)

The one remaining pre-flash unknown from notes/08/09/10 ("confirm the live half-press
event id") is now pinned by **five independent sites** in the decoded main block
(`disasm/em5ii.raw.s`). objdump prints the immediate in decimal: **33554688 = 0x02000100**.
Only **11** instruction-level uses of the constant exist (the "429×" in the earlier note
were raw data dwords); the meaningful ones all agree.

**The live hook path, end to end (all on the HLS_EVENT task):**
```
sub_606cd1ac (HLS loop)
  └─ sub_606cd49b  fetch:  0x606cd4a8  call 0x602d4211 (appevent::Wait_Event)  ← OUR HOOK
                           0x606cd4af  mov d0,(a2)   ← RESUME: stores Wait_Event's
                                                        return (d0) to the out-ptr (a2)
  └─ 0x606cd20c    call 0x6093a794 (Com_EvSenderManager) with the fetched event
```

1. **Hook consumer proves the ABI** (`sub_606cd49b`): the displaced instruction at the
   resume point is `mov d0,(a2)` — the firmware itself stores **Wait_Event's return value
   from `d0`** into the caller's out-pointer **`a2`**. So our stub's `cmp 0x02000100,d0`
   reads the right register, and the emulation invariants (notes/10: `d0`=event, `a2`
   intact at `0x606cd4af`) are exactly what this instruction consumes — not arbitrary.

2. **Upstream filter, inside Wait_Event** (`sub_602d483b`, called at `0x602d4225` — i.e.
   the first thing `appevent::Wait_Event` does): at **`0x602d487e`** it compares the fetched
   event against four contiguous siblings and routes them all to the release-notice handler
   (`0x602d489e` → `call 0x602d4770`):
   | immediate | bytes | event |
   |---|---|---|
   | **0x02000100** | `fc c8 00 01 00 02` | **1st-release PRESS (half-press)** |
   | 0x02000101 | … | 1st-release release |
   | 0x02010100 | … | WiFi 1st-release press |
   | 0x02010101 | … | WiFi 1st-release release |
   The `fc c8 00 01 00 02` bytes are **byte-identical** to our stub's compare (stub.dis).

3. **Downstream consumer, on the same path** (`sub_6093a794`, the HLS dispatch target at
   `0x606cd20c`): at **`0x6093a971`** `cmp 0x02000100,d0; bcc` uses `0x02000100` as the
   **lower bound of an event-id range** — structural proof it is the base of the "press"
   event group. (No `ret` between `0x6093a794` and this site ⇒ it is inside that function.)
   So the firmware compares the *same* value (the `d0` Wait_Event returns) against
   `0x02000100` both upstream and downstream of our hook.

4. **Producer / registration** (`0x602458ae`): `mov 0x02000100,d0; mov 1,d1;
   mov <descriptor>,a0; call 0x601888a0` — the id is explicitly registered in the event
   system (not an incidental flag), with a sibling registration cluster at 0x601897a1 /
   0x6018a13b / 0x6018a149.

5. **Namespace structure**: the siblings exist as real instruction immediates
   (0x02000101 ×8, 0x02010100 ×11, 0x02010101 ×6), confirming the `0x02_GG_SSSS` layout
   where `0x02000100` = group 00 (shutter), press.

**Verdict:** `EVENT_HALFPRESS = 0x02000100` is confirmed to high confidence by static
analysis — the exact value our stub discriminates on is the value the firmware's own
Wait_Event filter and HLS sender discriminate on, on the very task/path we hook. A live
on-camera event dump would be the only stronger evidence, but is no longer required to
proceed with confidence. (Note: a wrong id would have been **fail-safe** anyway — the hook
would simply never fire; see notes/10 negative controls.)

### Still open for the trigger
- The exact "first half-press only" latch location (a spare .bss byte or heap-P flag, per
  notes/05) and confirming `jmp`-stub displaced-instruction replay at 0x606cd4a8 — both are
  now straightforward to read/verify in the DB. (Replay **is** confirmed above: the
  displaced instruction is `mov d0,(a2)` at 0x606cd4af, which is the stub's RESUME target.)
- (Historical items below are superseded by the above.)
Method: these are objdump/trace work, now with EP7 giving the exact byte-pattern to match.

### Low-level dispatch finding (still valid, but NOT the loader hook)
- **Owning task ID of the EV_PRESS_1ST_RELEASE handler.** Needed only as a *verification*
  that the loader runs in the shooting context — **not** needed to place the pointer hook
  (we divert the T2 slot, so the loader runs in whatever task pumps T2). To pin it: trace
  the T2 consumer (reads flag 0x6198334c, linear-searches T2, calls 0x60be2dd7) back to its
  task entry — needs real objdump, or the caduceus-ep7 note naming the PEN-family handler.
- PEN-F EV_PRESS_1ST_RELEASE is also id 0x2c; PEN-F organizes its 0x2c handler tables
  differently (13 tables carry id 0x2c), so the per-table twin match for caduceus-ep7 is
  itself next-step work — not a clean 1:1 window match.
- Loader file calls, scheap_alloc, section-load order: unchanged from notes 02/03.

## (historical) Blocker (same disasm wall as the file-call entries)

Pinning the exact handler function + task ID requires following the event-ID →
handler dispatch through code (disassembly). String xref lands in name tables and
API-reference sites, not the dispatcher. `penf_disasm.py` can do this but needs an
MN103/AM33 cross-objdump (`mn10300-elf` binutils). **This machine has no build
toolchain** (no gcc/make/WSL/objdump), so that binutils cannot be built here.
em5ii-fw FINDINGS 9.3 already flags the half-press handler as unread ("None has been
read here") — the roadmap's weeks-of-RE item.

## Ways to land it (pick one)

1. **Install a build toolchain** (WSL or MSYS2 + build `mn10300` binutils) → `penf_disasm.py`
   disassembles 0x606fc0xx, follow the dispatch, pin handler + task, twin-match to E-M5 II.
   Robust; one-time user setup.
2. **Pure-Python MN103/AM33 tracer** — extend the repo's `refs()` (call/pointer finder) into
   enough of a decoder to follow the dispatch from the anchor sites. No setup; real effort,
   uncertain (AM33 is a dense variable-length ISA).
3. **Caduceus EP7 notes** (`cakelesscoder/caduceus-ep7`, Apache-2.0) — E-P7 is MN103 and
   PEN-family; its research notes likely name a half-press handler address we can use as a
   byte-signature anchor and window-match to both PEN-F and E-M5 II. Lightest if documented.

Recommendation: try 3 (cheap check of documented facts), fall back to 1 for confirmation.
