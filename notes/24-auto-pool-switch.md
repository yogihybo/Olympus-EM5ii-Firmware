# Note 24 — Automatic 196 MB pool switch after `LOOKS.BIN` loads (investigation)

**Body:** E-M5 Mark II (`0x1180`), firmware 4.1. **Status:** static investigation only; no code yet.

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
in Natural (no switch), and Art → CC (stock path unchanged). Only then add a ladder step (L8).
