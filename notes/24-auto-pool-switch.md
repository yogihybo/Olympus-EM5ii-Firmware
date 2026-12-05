# Note 24 — Automatic 196 MB pool switch after `LOOKS.BIN` loads (investigation)

**Body:** E-M5 Mark II (`0x1180`), firmware 4.1. **Status:** implemented as group `autopool`, ladder step **L6e**; cleared by emulator and static checks. **RAM test PASSED and flashed as L6e (2026-12-05): PASS on camera** (`PC050090` CineStill800 grain 6.03 after power-on + half-press; `PC050091` Natural stock).

## Problem

The gated pool hook (L6a, notes/23) lets Color Creator take the 196 MB "Art" pool, but only
when stock re-runs the pool decision. Stock does that at power-on (before `LOOKS.BIN`, so the
gate says stock) and on a recording-mode change. After the first half-press loads
`LOOKS.BIN`, nothing asks again. Until the user changes Picture Mode (e.g. to an Art Filter and
back), grain and glow are skipped. The NR override still applies (notes/23, external review).

## How stock triggers the pool decision

Every path is a **direct, synchronous call** to the pool wrapper. There is no message queue:

| Caller | What it is |
|---|---|
| `0x602e7599` `api_rec_Notify_Rec_Mode_Change` | `mov 1,d0; mov "api_rec_Notify_Rec_Mode_Change",a0; call 0x602c9eec` (debug print), then `call 0x6052060d,[],4`; `ret [],4`. **No arguments.** |
| `0x60b3d42b` `play_rec_mode_change_notify` | prints "…in", `call 0x6052060d`, prints "…out" (playback → record). |
| 4 more direct callers in `0x60b3d4xx..0x60b3d8xx` and `0x6055b8f6` | other record-mode setters |

`api_rec_Notify_Rec_Mode_Change` is called by 15 sites. One is the property-listener
`0x602aa23e` (`call 0x602abbe1; call api_rec_Calculate_Expose; call notify`). That listener is
entry 14 of the 316-entry property-listener table at `0x603471c0` (60 B records, `id = 6`),
which the broadcaster `0x602a7294` walks on a setting change. **Stock therefore switches the
pool as a side effect of a setting change, with Live View running.** It does not stop
Live View first.

## What the switch does

- `0x6052060d` → `0x6052090d` reads ~20 properties and picks the pool. With `LOOKS.BIN`
  loaded and Picture Mode 9, our gate sends it to `0x60520b6c` (`mov 1,d0`).
- `0x6053240b(mode)`:
  1. `0x605308c0(2)`: a state check; if it fails, stock only logs an error (`0x08040002`) and carries on.
  2. **Returns at once if `(0xa1c2baec) == mode`.** A repeat call is a no-op.
  3. `0x60532ec4(0x201)`: **acquires resource bit `0x201`**, polling with a task delay
     (`0x6003172b`) until it is free. This is the "wait" seen in the L6 hang analysis.
  4. Frees the old pool (`0x6053217c`), stores the new mode, builds the new one (`0x60532149`),
     then releases `0x201` (`0x60532ee5`).
- `0x60520bdc` then refreshes a cache keyed on `0xa1c28858`.

## Proposed design: `ap_post`, the same trigger stock uses

Call `api_rec_Notify_Rec_Mode_Change` **once**, right after `LOOKS.BIN` has loaded, in the same
place and pattern as the plugin layer's `pl_post`:

```
hls_exit:  jmp ap_post              ; build rewrite, only with the new "autopool" group
ap_post:   cmp EVENT_HALFPRESS,d0 ; bne out
           mov (BSS_PACK_PTR),a0  ; cmp 0,a0 ; beq out          ; LOOKS.BIN loaded?
           mov (AP_TRY_OFF,a0),d1 ; cmp AP_MAGIC,d1 ; beq out   ; once per power-on
           mov AP_MAGIC,d1 ; mov d1,(AP_TRY_OFF,a0)             ; heap store, not image
           add -8,sp ; mov d0,(4,sp) ; call ap_run,[d2,d3,a2,a3],0x20 ; mov (4,sp),d0 ; add 8,sp
out:       jmp HLS_RESUME                                        ; (or pl_post with the plug group)
ap_run:    PROP_GET(0x9481) -> extbu ; cmp MODE_CC ; bne ret     ; same test as the gate (a2)
           movhu (0xa1c2baec),d0 ; cmp 1,d0 ; beq ret            ; already 196 MB
           call 0x602e7599,[],4                                  ; stock API, exact stock call form
ret:       ret [d2,d3,a2,a3],0x20
```

- **Where:** `.stub3` reclaimed space (load 3, same section as the HLS site; ~760 B free after
  the stubs). Keeps hook bodies identical to the RAM test, and `hls_exit` is already a build
  rewrite point, so no code shifts.
- **When:** only on the first half-press after `LOOKS.BIN` loads, and only if Picture Mode is
  already Color Creator and the pool is not already 1. Other cases are covered by stock: a later
  change into Color Creator calls the notify itself, and the gate then gives 196 MB.
- **Heap marker:** `AP_TRY_OFF = 8176` (free: `PL_READY_OFF` ends at 8172, buffer 8192).

## Risks, and what the RAM test must answer

1. **Task context (main unknown).** `ap_post` runs in the **HLS_EVENT** task. Stock calls the
   notify from the setting-change path, probably the UI/app task. While the switch waits on
   resource `0x201`, HLS_EVENT is blocked. A deadlock is possible only if whoever holds
   `0x201` needs HLS_EVENT to finish first. At the first half-press after power-on, no capture
   has started (a full press only arrives after the half-press event this task is holding), so
   only Live View could hold it. The loader already does file I/O in this same spot (camera-proven since L3).
2. **Live View during the switch.** Stock does this with Live View running. Expect at most a blink.
3. **Shutter lag:** the first half-press is delayed by the switch (measure it).
4. **Menus / playback:** a half-press from a menu or playback also reaches HLS_EVENT. Test that
   the switch there is harmless, or also require record mode.

**RAM test plan (U_SHELL, no flash):** memload `.stub3` + the sec1 tail slice with
`hls_exit → ap_post`. Then: power on in Color Creator → half-press → read pool word
(`0xa1c2baec` should be `1`), heap marker, Live View alive. Then a capture on CineStill800
(grain visible), a 3-frame burst, a half-press from playback and from the menu, a power-on
in Natural (no switch), and Art → CC (stock path unchanged). Only then flash ladder step L6e.

## Implementation (2026-12-05)

- `cc_stub.s` section `.ap` (100 B at `0x605f63d0`, after `.stub3` in the reclaimed `avm`
  string; linker `AP_BASE`). `API_REC_NOTIFY_MODE` is defined in `em5ii_cc.ld`. A `.equ`
  absolute address assembled the call to a wrong target (`0xc08dd9c4`); the emulator test
  caught it.
- `build_and_patch.py` group `autopool` (needs `core`, `pool` and the stub groups). It rewrites
  `hls_exit` to `jmp ap_post`, and `ap_exit` to `jmp HLS_RESUME` (or `pl_post` with `plug`).
- `flash_ladder.py` **L6e** = L6d + `autopool`. Its 105 changed bytes are the `.ap` code and
  the 5-B `hls_exit` jump (`0x603f8158`); everything else equals the RAM-tested image. L6d's
  SHA is unchanged (`ddeded0c…`). L6e main-only `cc4a760901005754…`.
- `verify_om_emu.mjs` (now 128/128): one stock NOTIFY after the load in Color Creator with
  pool 2, before the plugin probe; none with pool 1, in Natural, without `LOOKS.BIN`, on a
  non-half-press event, or once the marker is set. Registers, SP and `d0` are intact.
  `verify_plugin.mjs` 24/24.

### RAM test on the L6d camera (delta: 3 blocks)

`make_ram_test_files.py --delta-base ladder/L6d --delta-target ladder/L6e --enable-last hls_exit`
stages `Q1` (`a05f6200`), `Q2` (`a05f6400`): the `.ap` code, unreferenced until `Q3`. Then
`Q3` (`a03f8000`) holds the `hls_exit` jump and is loaded **last**. Every other byte in the
three blocks is the same as what L6d already has in RAM.

1. Power on **in Color Creator, no half-press**. Wi-Fi, U_SHELL.
2. `file memdump D1/D2/D3` and check each equals the L6d bytes. Then `file memload Q1`, `Q2`, `Q3`.
3. Read the pool word (`file memdump PM a1c2bae0 64`, offset `0xc`): expect `2`.
4. Half-press (user), then a second U_SHELL read: pool `1`, the pack pointer, the heap marker
   `E1AP` at `P+8176`, and whether Live View stayed alive or blinked.
5. Shots: CineStill800 (grain), a 3-frame burst; a half-press from playback and from the menu.
6. Power cycle (RAM changes gone). Repeat steps 1–2 in **Natural**: half-press → pool stays
   `2`, marker set. Then Art → CC: pool `1` through the stock path.

### RAM test result, part 1: Color Creator (2026-12-05) — PASS

Camera on flashed L6d, powered on in Color Creator (CineStill800), one U_SHELL session.

- Pre-load dumps `K1`–`K3` equal the L6d bytes (`V1`–`V3`). `Q1`, `Q2`, `Q3` loaded, `status 0x0000`.
- Pool word: `M0` (before the loads) `2`, `M1` (after) `2`, `M2` (after the first half-press) **`1`**.
  Pack pointer `0xa14a8f00`, latch `1`.
- User: Live View stayed smooth, focus time normal, no hang. Shots, a 3-frame burst,
  half-press from playback and from the menu: no hangs.
- Grain (flat-tile median high-pass RMS): `PC050084`–`88` **5.98 / 5.99 / 5.98 / 5.98 / 6.13**.
  Compare L6b (no pool) 1.81 and L6d after a manual Art round trip 6.43/6.38/6.42. Grain is
  present without the Art round trip.
- Not read: the `E1AP` heap marker. The heap dump command was 31 chars (limit 30), and
  `ushell.py` exited on the refusal, closing the one session of that power-on. `ushell.py`
  now skips a refused command in `--interactive` mode instead of exiting. Right after the
  half-press, `memdump M2` returned `status 0x0e00` four times before succeeding (card busy).

### RAM test result, part 2: Natural, then Art → CC (2026-12-05) — PASS

Power cycle, Picture Mode Natural, one U_SHELL session.

- Pre-load dumps `L1`–`L3` equal the L6d bytes. `Q1`, `Q2`, `Q3` loaded, `status 0x0000`.
- Pool word: `N0` `2`, `N1` (after the loads) `2`, `N2` (after a half-press in Natural) **`2`**:
  no switch outside Color Creator. Live View smooth, focus normal.
- Art Filter → Color Creator, half-press, one shot: `N3` **`1`**, so the stock path still
  switches. `PC050089` grain 6.08.
- Pack pointer `0xa143c840` this boot (part 1: `0xa14a8f00`). `LOOKS.BIN` lands at a different
  heap address each boot, so the marker window `H1` (`a14aae00`, picked from part 1's pointer)
  missed `P+8176`. The once-per-power-on marker is therefore checked only by the emulator
  (`verify_om_emu.mjs`), not on camera. To read it on camera: dump `B` first, copy the card,
  then dump `P+8176` (needs a second power-on, since each power-on allows one shell session).
- Dumps right after a shot return `status 0x0e00` (card busy) for a few seconds; `H2` failed
  all 5 retries. Wait before dumping after a capture.

**Result:** the RAM test of L6e passes. The pool switches once on the first half-press in Color
Creator, with no visible Live View or focus cost and no hangs. It does not switch in Natural,
and the stock Art → CC switch is unchanged. L6e is ready to flash (needs the user's go).
