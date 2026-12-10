# 35 — Plugin structure plan (L6j): loader relocation, ABI v2, PLUGIN.BIN layout

Date: 2026-12-10 · Branch: `plugin-structure` · Status: **plan — nothing flashed**
Extends: notes/31 (roadmap), notes/22 (loader, live-proven in RAM), notes/29 (bar + hook site)
Closes: notes/34 (empty-space route — C1 proved gaps/slot/tail never load, §12)

## 0. Why now

- notes/34 C1 (2026-12-10, real silicon): all 7 gaps, the sec7/8 slot and the tail are proven
  **not** loaded by boot. The empty-space route is closed; the only place for firmware-side
  code remains the reclaimed help texts (notes/28/31).
- The notes/22 plugin layer is the **only card-code mechanism proven live on this body**
  (RAM test 2: `E11T`/`E11K`, init ran, `RAN1`, API round-trip). It was parked solely because
  its 388 B sat in the sec1→sec2 gap, which boot never loads.
- The firmware is out of room (notes/31 §Why): bar code 978/981 B, ≈70 fragments of 60–121 B
  left. The plugin layer moves feature bulk to the card: one 8 KB contiguous heap block,
  no fragments, no load-order rule, no reflash for feature changes.

## 1. Component split

| Piece | Where | Bytes | Changes per feature edit |
|---|---|---|---|
| Loader A `.plugA`: `pl_post`, `pl_dispatch` | firmware, avm free gap `0x605f64f0` (load 3 — same section as the HLS site) | ≈ 120 B | only on ABI change |
| Loader B `.plugB`: `pl_load_plugin`, `pl_api`, `api_prop_get`, `api_alloc`, dispatcher stubs | firmware, freed `"aud"` area `0x60d94af0` (sec4 — same section as the GUI site) | ≈ 420 B | only on ABI change |
| L6k: `shot_try` body → plugin, stub stays | firmware | ≈ 30 B | never |
| Feature code, tables, bitmaps | `E118MOD\PLUGIN.BIN` on the card | ≤ 8192 B (`scheap_phyalloc` constant) | new file, **no flash** |

Rule unchanged from notes/31: **one feature group per flash** — only the loader/dispatcher/stubs
are ever flashed, and they stop changing once L6k lands.

## 2. Loader placement (measured, 2026-12-10)

Measured from the built `cc_profiles/build/cc_stub.elf` and the avm region map
(`0x605f62eb..0x605f66d2`, load 3 — the same section as the HLS site `0x606cd4a8`):

| Region | Addr | Size | Used to | Free |
|---|---|---|---|---|
| `.stub3` | `0x605f62f0` | 214 B | `0x605f63c6` | (10 B align slack) |
| `.ap` | `0x605f63d0` | 101 B | `0x605f6435` | (11 B align slack) |
| `.pbn` | `0x605f6440` | 167 B | `0x605f64e7` | **377 B → `FV_BASE 0x605f6660`** |
| `.fwv` | `0x605f6660` | 70 B | `0x605f66a6` | 26 B (ld assert `≤ 0x605f66c0`) |
| `"aud"` (sec4) | `0x60d94ae8` | 989 B | bar code (moves to the plugin in L6j) | **≈ 981 B from `0x60d94af0`** |
| `.plug` (gap) | `0x60404010` | 388 B | parked | claim **deleted** (gap never loads, notes/34 §12) |

The loader does **not** fit the 377 B avm gap as one piece (388 B + `pl_dispatch` ≈ 430 B),
so it splits into two fragments, each placed to satisfy lesson 5 (notes/23) for its callers:

- **Fragment A — `.plugA` @ `0x605f64f0`** (16-B aligned; 368 B usable, load 3):
  `pl_post` (≈ 70 B) + `pl_dispatch` (≈ 50 B). Called from load-3 sites (`hls_exit` chain:
  same section) and from the sec4 GUI stub (earlier section — safe even for boot-time LV
  ticks, which is exactly why `pl_dispatch` is in A and not B).
- **Fragment B — `.plugB` @ `0x60d94af0`** (`"aud"`, sec4 — same section as the GUI site
  `0x60bb43dc`; freed by the bar moving to the plugin): `pl_load_plugin`, `pl_api`,
  `api_prop_get`, `api_alloc`, the GUI dispatcher stub, the L6k shot stub (≈ 420 B total,
  ≈ 560 B headroom for future stubs).
- The **only** jump to a later-loaded section is `pl_post → pl_load_plugin` (load 3 → load 5),
  and it is half-press-gated (`P != 0` + the `'E11T'` latch): the boot copy is finished by
  then (§3.1). This is the one documented exception to same-or-earlier placement.

Build changes: `em5ii_cc.ld` deletes the `PLUG_BASE` gap claim, adds `PLUGA_BASE = 0x605f64f0`
(assert `≤ FV_BASE`) and `PLUGB_BASE = 0x60d94af0` (assert inside the `"aud"` region end);
`build_and_patch.py` keeps its unreferenced-word scan and pin list, re-pinned for both
fragments. The L6j build moves the bar out of `"aud"` in the same step (one feature group per
flash, notes/23 rule).

## 3. Loading path, end to end (and the dispatch wiring)

### 3.1 When the plugin loads — first half-press, exactly once

The notes/22 mechanism is unchanged; L6j only moves where it lives and adds fan-out.

1. **Power-on:** nothing plugin-related runs. `.bss` is boot-cleared (`BSS_PACK_PTR = 0`).
2. **LOOKS.BIN** loads early (port hook 1, L3) → `BSS_PACK_PTR = P` (uncached 8192 B heap
   block). No `LOOKS.BIN` → no plugin, ever (upstream's rule, kept).
3. **Every HLS event** passes `hls_hook` (`0x606cd4a8`, load 3) → port logic → the exit
   chain `shot_try → ap_post → ap_exit → jmp pl_post` (build rewrite; `pl_post` is the
   entry point that stays).
4. **`pl_post`** acts only when: `d0 == EVENT_HALFPRESS (0x02000100)`, `P != 0`, and
   `P+8160 != 'E11T'`. It sets `'E11T'` (one-shot latch, heap store) and calls
   `pl_load_plugin(a0 = P)`.
5. **`pl_load_plugin`:** `FILEIF_FSIZE("C:\E118MOD\PLUGIN.BIN")` → size gate 34..8192 →
   `scheap_phyalloc(8192) = B` → `fopen/fread/fclose` → checks magic `E118`, `abi == 2`,
   `flags == 0`, fwid `0x11800401`, size field == fsize, CRC-32 of `[8..size)`, and (v2)
   the handler-table bounds (`+24 count ≤ 16`, every entry inside `[64, size)`) →
   `init(a0 = pl_api, d0 = B)` through the cached alias `B − 0x40000000 + 32`.
   `d0 == 0` accepts: `P+8164 = B`, then `P+8168 = 'E11K'` (written last = "ready" latch).
   Any earlier failure frees `B`; from `init` on, `B` is never freed (it has been code).
6. **Timing:** the first half-press of this power-on, inside the HLS task, before stock
   resumes (`HLS_RESUME`). The card read + init latency lands on that one event — the same
   path `LOOKS.BIN` already uses live (notes/22 RAM test 2, all PASS).
7. **Afterwards:** `pl_post` is a no-op (latch). Plugin code runs only when a stub fans out
   (§3.2). `init` may also refuse (non-zero `d0`) — e.g., build-tag mismatch (§4.2).

The safety invariant behind every later-section jump in this path: `P != 0` implies the boot
copy finished (the looks loader runs from firmware after block 0 is resident), and `'E11K'`
implies a half-press already happened. Per-frame boot-time paths never touch later sections —
that is the L6 lesson (notes/23), and §2's placement respects it without exception except
`pl_post → pl_load_plugin`, which is half-press-gated by construction.

### 3.2 Dispatch wiring — every hook site and its fate

| Site | Section / load | Today | L6j/L6k fate |
|---|---|---|---|
| `hls_hook` `0x606cd4a8` | sec2 / load 3 | port: looks, pool, autopool; exit → `shot_try → ap_post → pl_post` | **unchanged**; `pl_post` stays the entry (fragment A, same load) |
| `shot_try` `0x6064a5d8` | sec2 / load 3 | screenshot key `0x3d1` → `shot_bmp` + img2 overlay (≈ 2 KB) | **L6k:** body → plugin; stub keeps the key compare, then fans out |
| GUI filter `0x60bb43dc` | sec4 / load 5 | `jmp hud_hook` + 2 nops; `hud_hook` (in `"aud"`) replays the stock filter, captures the event code, gates Panel 10 (`0x615f7be0`) + `EVT_LV_TICK 0xf001`, calls `hud_update` | **L6j:** stub replays the filter + keeps the capture/gates, adds the `'E11K'` test, then fans out to `pl_dispatch` → plugin handler `[0xf001]` runs the bar (`hud_update`'s logic moves verbatim) |
| colour/pipeline hooks (L3–L6d) | various | per-LV-frame Tier 2 | **stay in firmware** — hot path; card latency per frame is forbidden |
| `pool_gate_hook` `0x60520b34` | sec2 tail | boot-time pool gate | **stays** — runs inside boot |
| `osd_name_hook` / `pb_name_hook` / `fw_val` | load 3/4 | menu strings, firmware screen | **stay** — boot/menu paths, few bytes |

Dispatcher stub at the `0x60bb43dc` site (the site keeps its 5-byte `jmp`, target = fragment B;
structure mirrors today's `hud_hook`, notes/29 build 79b1ed5 lessons):

```
  ; stub (fragment B, sec4 — same section as the site, precedent: hud_hook at L6i)
  mov    (BSS_PACK_PTR),a1
  beq    resume                          ; no LOOKS pack -> stock only (as today)
  mov    (a3),d1
  mov    d1,(HUD_OFF+S_EVT,a1)           ; event code captured BEFORE the filter
  mov    a3,a0
  call   EVENT_FILTER,[d2,a2,a3],168     ; stock filter, semantics preserved
  mov    (BSS_PACK_PTR),a1
  beq    resume
  movhu  (0x615f7be0),d0
  cmp    PANEL10_ID,d0
  bne    resume
  mov    (HUD_OFF+S_EVT,a1),d1
  cmp    EVT_LV_TICK,d1
  bne    resume
  mov    (PL_READY_OFF,a1),d2
  cmp    PL_READY_MAGIC,d2               ; 'E11K' — plugin accepted?
  bne    resume
  ; fan-out: a0 = pl_api, d0 = event, d1 = P
  jmp    pl_dispatch                     ; fragment A (load 3): earlier section, safe
resume:
  jmp    EVF_RESUME
```

- The stub keeps the L6h/L6i behaviour **byte-identical** when no plugin is loaded (every gate
  exits to stock; RAM-test control run, §7).
- `pl_dispatch` walks the v2 table (count ≤ 16), **first event match wins**, and calls the
  handler through the cached alias like `init`: `fn(a0 = pl_api, d0 = event, d1 = P)`,
  preserving `d2,d3,a2,a3`, clean `rets`. No match → back to the stub → `EVF_RESUME`.
- Fan-out is table-driven: new events = new handler entries, **no further firmware edits**.
  The shot path (L6k) fans out the same way with the HLS event word.

## 4. Plugin ABI v2

v1 (notes/22) is header + `init` only. v2 adds the handler table; the loader's checks change
in exactly three places (`abi == 2` accepted, table validated, `pl_dispatch` added).

Header (`PLUGIN.BIN`, LE, 64 B, replaces v1's `+20..+31` reserved/hook words):

| Off | Field | Notes |
|---|---|---|
| +0 | `"E118"` | magic (unchanged) |
| +4 | crc32 of `[8..size)` | zlib CRC-32 (unchanged) |
| +8 | u16 abi = **2** | loader rejects 1 and 3+ |
| +10 | u16 flags | 0 |
| +12 | fwid `0x11800401` | (unchanged) |
| +16 | u32 size | full file size (unchanged) |
| +20 | u32 code_offset | first plugin code; 0 = file start + 64 |
| +24 | u32 handler_count | ≤ 16 |
| +28 | u32 handler_table_off | array of 12-B entries `{u32 event, u32 fn, u32 flags}` |
| +32 | u32 init | unchanged signature `init(a0=pl_api, d0=B) → d0` |

Event ids are 32-bit (`0x02000100` half-press, `0xf001` LV tick, `0x3d1` screenshot key) —
the earlier `u16 event_id` sketch cannot hold them; fixed here.

### 4.1 API table `pl_api` (v2, in fragment B)

`+0 u16 abi 2, u16 count`, `+4` ASCII build tag (e.g. `"E-M5II CC plug 2"`), then:
`api_prop_get` (v1, unchanged: `d0 key, d1 index → d0`) and `api_alloc(d0 size) → d0 block`
(uncached `scheap_phyalloc`, 0 on fail — the bar needs scratch for its bitmap buffer today;
`≤ 16384` per call). **Keep count minimal: every addition is an ABI change and costs a flash.**

### 4.2 Firmware constants + fail-closed handshake

The GUI toolkit calls the bar makes directly (not table entries): `GetGScreen 0x60bdc5f1`,
`CreateInstance 0x60bdc608`, `AddChild 0x60bb9761`, `OnCreate` (vtable +148), `TEXT_SETTER
0x60bf4071`, `SetVisible 0x60cd8f7c`, Panel-10 repaint (vtable +168), `GetEffFocalHalfMm
0x60175c01`; plus image-variable reads (`0xa1c00608` focus/focal/aperture, `0x615f7be0`
Panel-10 ID) and vtable constants. They ship in the plugin as a pinned `fw_const.inc`.
`init` refuses (non-zero `d0`) unless the `pl_api` build tag and fwid match — a mismatched
firmware build fails closed at the first half-press (plugin never becomes ready) instead of
misbehaving. Reads of image variables are fine; stores are not (E-P7 test 7a rule).

Author rules unchanged (upstream `docs/PLUGINS.md` §4 + notes/22): position-independent,
firmware only through the table, no file/flash/settings writes, keep `d2,d3,a2,a3`, small
stack, never store into image RAM (E-P7 test 7a / our PATCH.BIN v1 crash).

## 5. PLUGIN.BIN contents (L6j: the distance bar)

```
+0    header (64 B, §4)
+64   handler table (bar registers: LV tick 0xf001, INFO-mode change, …)
+…    code: hud_dof bar logic (current ≈ 950–980 B code)
+…    data: tick-distance table (redesign "G", notes/31), colours, RLE writer
+…    bitmaps: dot/∞/"m" glyph crops or drawn decimal point
```

- Single flat PIC block; `pack.py` extended for the v2 header + table, keeps the CRC and the
  34..8192 B size gate.
- 8192 B cap: bar ≈ 2.2 KB (code ≈ 950 B + data ≈ 900 B + glyphs + tables) → L6k adds ≈ 2 KB
  → ≈ 4.2 KB total: **the `scheap_phyalloc` constant does not need raising** for anything
  planned. If a future plugin ever exceeds 8192 B, that is a loader-side change
  (one flash, then never again) — decide at that build time, not now.
- Card read stays on the half-press path (LOOKS loader path) — never the GUI task
  (notes/29 HUD.BIN restart lesson).
- Trust: CRC = integrity, not origin; `PLUGIN.BIN` is this project's build only. README
  "nothing on the card runs as code" must be amended in the same commit as L6j.

## 6. Rides along with L6j (no separate flash)

- **INFO display-mode fix** (notes/31): bar shows only on the standard live-view screen.
  Plugin-side per-widget visibility rule; needs the display-mode variable traced first
  (RAM-snapshot diff across INFO screens, or the Panel-10 readout show/hide code).
  ≈ 30 B in the plugin, 0 B in firmware — impossible in the current bar areas, trivial here.
- **Bar redesign "G"** (1-2-5 tick table, equal gaps, log interpolation, "m" under ∞):
  all of it is plugin data/code; emulator reference scale updated with it.

## 7. Verification ladder (order is mandatory)

1. **om-emu**: `verify_plugin.mjs` → v2 suite: happy path, ABI 1/3 rejection, table bounds,
   bad event id, handler clobbering registers, build-tag mismatch refusal, plus L6h/L6i-
   identical behaviour with no plugin (image read-only both aliases, 24/24 → expect ≈ 40
   checks). `build_and_patch.py` placement asserts: fragments inside their regions, gap claim
   gone, and the stub replay equals the stock bytes at both sites.
2. **Wi-Fi RAM test** (staged deltas like notes/29 `Q1..Qn`): loader + dispatcher + bar-as-
   plugin; watch first half-press, the card read that follows, LCD/EVF/menu round trips;
   then the **control run with no PLUGIN.BIN** (must behave as L6h exactly); then every INFO
   screen on LCD and EVF (bar only on standard).
3. **Ladder step L6j** (`flash_ladder.py`, `--i-understand-brick-risk`): span asserts on the
   moved areas, `verify_updater.mjs`, install-safety suite (`verify_variants.py`) extended for
   the new placement; flash; on-camera smoke (looks, shot, bar).
4. L6k repeats for the screenshot body; menu side (≈ 1.5 KB) **stays in firmware** (menu
   records point to it from boot).

## 8. Open items (resolve at build time, not plan time)

- Exact stub byte counts (the `0x60bb43dc` fan-out stub and the L6k `shot_try` stub) — the
  5-byte site `jmp`s are fixed; stub bodies land in fragment B's ≈ 560 B headroom.
- Whether `P+8164` (plugin block pointer) collides with any L6i1 state (notes/22 reserved
  `P+7040..` as unused — re-verify against the current P map; known neighbours: HUD state
  `P+7360..7427`, `PL_TRY/B/READY 8160..8171`, `AP_TRY 8176`).
- `handler_count ≤ 16` vs. the future event list, and first-match-wins vs. "all handlers"
  semantics — both are ABI changes, so decide **before** v2 ships.
- Whether the image table has a single "m" glyph or only "mm" (redesign check, notes/31).

