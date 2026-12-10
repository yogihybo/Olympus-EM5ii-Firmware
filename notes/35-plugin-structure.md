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
| Loader: `pl_post`, `pl_load_plugin`, `pl_api`, `api_prop_get` (notes/22 `.plug`) | firmware, reclaimed text areas | 388 B (current) | only on ABI change |
| Dispatcher at `0x60bb43dc` | firmware, extends the **existing** HUD hook stub | ≈ 20–40 B (verify) | never |
| L6k stubs (`hls_exit` dispatcher etc.) | firmware, same rule | per stub | never |
| Feature code, tables, bitmaps | `E118MOD\PLUGIN.BIN` on the card | ≤ 8192 B (`scheap_phyalloc` constant) | new file, **no flash** |

Rule unchanged from notes/31: **one feature group per flash** — only the loader/dispatcher/stubs
are ever flashed, and they stop changing once L6k lands.

## 2. Loader relocation (the flash step)

Move the 388 B `.plug` from the gap claim into boot-loaded areas, in the **same** build that
moves the bar out (the bar's areas are the room):

1. Primary: sec4 `"aud device driver debugging tools"` region (`0x60d94ae8`, 989 B; freed when
   `hud_dof.s` becomes a plugin) — keeps the loader in one place, like `.plug` today.
2. Overflow: the next ≥ 60 B fragments from the notes/31 list, split with the existing
   inter-piece jump convention (notes/28).
3. `em5ii_cc.ld`: delete the gap claim `0x60404000..0x60404400`; the new areas become the claim.
   `build_and_patch.py` keeps its unreferenced-word scan and pin list (re-pin for new areas).
4. Hook invariant: `pl_post` stays behind the existing 5-byte `jmp` at the `hls_hook` exit —
   sec1 does not grow, so load-order rules are untouched (L6 lesson, notes/23).

## 3. Dispatcher (no new hook site)

`0x60bb43dc` is the GUI event filter call site (`call 0x60cec1d1,[d2,a2,a3],168`, sec4) and the
HUD build already hooks it (notes/29 delta `Q6`). L6j restructures that stub as a dispatcher:

```
  ; at 0x60bb43dc — existing hook, extended
  call 0x60bb43dc_orig        ; stock filter (preserved semantics, d0 kept)
  ...HUD tick logic stays as-is...
  ; NEW: plugin fan-out
  mov  B, (P+8164)            ; plugin block, 0 if none
  beq  no_plugin
  call pl_dispatch            ; scans handler table, d0 = event id
no_plugin:
  ; resume
```

- `pl_dispatch` lives with the loader (388 B budget grows by ≈ 40 B — the freed bar areas
  absorb it; re-verify totals at build time).
- The stub must keep the L6h/HUD behaviour byte-identical when no plugin is loaded
  (RAM-test control run, §7).
- Fan-out is table-driven: no per-event firmware edits ever again (new events = new plugin
  handler entries).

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
| +20 | u32 code_offset | init + handlers live here; 0 = file start |
| +24 | u32 handler_count | ≤ 16 |
| +28 | u32 handler_table_off | array of {u16 event_id, u16 flags, u32 fn} |
| +32 | u32 init | unchanged signature `init(a0=pl_api, d0=B) → d0` |

API table `pl_api` (v2, at loader): `+0 u16 abi 2, u16 count`, `+4` ASCII build tag, then
`api_prop_get` plus v2 additions as needed (`api_alloc`? deferred — plugins can use their own
heap block via a loader call if ever needed; **keep count minimal, ABI churn costs a flash**).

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
- 8192 B cap: bar ≈ 2 KB now → headroom for L6k's ≈ 2 KB (screenshot body) + future widgets.
  If L6k doesn't fit, raising the `scheap_phyalloc` constant is a **loader-side** change
  (one flash, then never again) — decide at L6k build time, not now.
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
   bad event id, handler clobbering registers, plus L6h-identical behaviour with no plugin
   (image read-only both aliases, 24/24 → expect ≈ 36 checks).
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

- Exact dispatcher stub bytes at `0x60bb43dc` after restructuring (the HUD tick logic and the
  fan-out share the stub; verify the 5-byte hook budget at the site).
- Whether `P+8164` (plugin block pointer) collides with any L6i1 state (notes/22 reserved
  `P+7040..` as unused — re-verify against the current P map).
- `handler_count ≤ 16` vs. future event list; bumping the cap later is an ABI change (flash).
- Whether the image table has a single "m" glyph or only "mm" (redesign check, notes/31).

