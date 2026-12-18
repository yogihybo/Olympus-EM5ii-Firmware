# 31 — Roadmap: feature code from `PLUGIN.BIN` (L7, L7a)

Status: **planned, not started** (2026-12-08). The current flashed build is L6i (notes/23).

**Revised 2026-12-18:** the feature block may come from internal flash instead of the card; see
§"Revision: one feature block, hooks only in the image" at the end. Steps L7/L7a below stand as the card-based
plan until that route is proven.

Numbering (2026-12-12): these steps were first named L6j / L6k; they are the **plugin layer, L7** in
notes/23 and docs/TECHNICAL.md, so they are now **L7** and **L7a**. L6j is the Color Creator WB unlock
(notes/39). The parked L7 build in `flash_ladder.py` (`.plug` in the unloaded gap) is superseded by this plan.

## Why: the firmware is out of room

Every feature so far lives in **reclaimed debug-shell help texts** (notes/28): strings that only the
debug shell prints, overwritten with our code after a short kept prefix. They are the only places in
the loaded firmware image we can use without risking boot.

- **The big areas are all used.** The Tier 2 looks pipeline, the screenshot feature (≈ 4.5 KB in eight
  texts) and the distance bar (≈ 2.5 KB in five texts: `aud`, `movp`, `mvr ctrl`, `mvr out`, `mdet`)
  took every area over ≈ 130 B. The bar's code areas are full: 978 / 981 B, 292 / 301 B, and its data
  areas have 20–30 B left.
- **What is left is fragments.** About 6.3 KB of listed help texts are unused, but as ≈ 70 pieces of
  60–121 B (the largest is 121 B). Code split across fragments needs a jump between every piece, and a
  table or bitmap cannot span them. The last bar builds already had to move a routine into a data area
  and pack label texts into a fifth area.
- **Load order limits it further.** A hook may only jump into a section loaded no later than its own
  (the L6 boot hang, notes/23), so a fragment is only usable by hooks in the same or a later section.
- **No other free space can be made loadable** (notes/34 §11–12, 2026-12-10): the ≈ 4.4 MB of 0xFF
  between sections and in the tail never reaches RAM (flash test C1: written to flash, not copied at
  boot; the limits sit outside block 0, so em10-fw's `load-padding` has no counterpart), and the 0xFF
  runs in the boot-loaded head are in use. `PLUGIN.BIN` is therefore the route to more code space.
- **Every change is a reflash.** Even a one-pixel tweak to the bar went through a RAM test, the flash
  ladder and a flash.

## What the plugin layer gives

A small loader in the firmware reads `PLUGIN.BIN` from the card on the first half-press (the same
moment and path that loads `LOOKS.BIN`), checks it, and runs it from a heap block
(`scheap_phyalloc`). Feature code then lives on the card:

- **One contiguous block**, 8 KB today (the limit is a constant): code, tables and bitmaps together,
  with no fragments, no jumps between pieces and no load-order rule (the heap exists long before the
  first half-press).
- **No reflash for feature changes**: a new or fixed feature is a new file on the card. Only the
  loader and the hook stubs are flashed, once.
- **Frees the firmware areas** the moved features use now, for future hook stubs.
- **Easy to turn off**: delete `PLUGIN.BIN` and the camera runs the firmware without those features.

The loader already ran live in the camera's RAM (notes/22: header, firmware ID, size and CRC checks,
`init(api, block)` through the cached alias, a test plugin). It was parked because it was placed in
the gap between firmware sections, which boot never loads (flash-ladder canary L1b, notes/23).

## Constraints (unchanged rules)

- **No boot-region code, no updater changes**: the loader goes into the reclaimed help texts inside
  loaded sections, like every build so far. The camera's updater (OK + power-on) and the restore path
  stay exactly as they are; flashing the previous step's file or stock works as today.
- **No CPU stores into the firmware image** (the E-P7 test 7a / our PATCH.BIN v1 crash): plugin code
  and its state live in heap blocks and the `LOOKS.BIN` block, never in image RAM.
- **Card reads only on the half-press path.** The text HUD's `HUD.BIN`, read from the GUI task,
  restarted the camera during a card write (notes/29). `PLUGIN.BIN` is read where `LOOKS.BIN` is.
- **One feature group per flash**, each RAM-tested first over Wi-Fi, then checked by `flash_ladder.py`.
- **Trust**: the CRC catches damage, not origin. A plugin is unrestricted code, so `PLUGIN.BIN` must
  come from this project's build. The README's "nothing on the card is ever run as code" changes to say
  so.

## Steps

### L7 — loader and dispatcher in, the distance bar out to the plugin

1. Move the loader (`pl_post`, `pl_load_plugin`, `pl_api`, 388 B) from the section gap into the bar's
   current areas (`aud` alone is 989 B), keeping the hook on the half-press path.
2. Add a **hook dispatcher**: the GUI event filter site (`0x60bb43dc`) calls a ≈ 20-B stub that runs the
   stock filter, then jumps into the plugin's handler if one is loaded. The plugin header grows a
   small table of handlers (ABI v2).
3. Build the bar (`hud_dof.s` without its firmware placement) as `PLUGIN.BIN`, the first real plugin.
4. RAM test over Wi-Fi (memload the blocks, `PLUGIN.BIN` on the card): watch the first half-press
   and the card write that follows, then the LCD, the EVF and menu round trips; then a run with no
   `PLUGIN.BIN` (must behave as L6h).
5. Ladder step L7 (all usual checks) → flash.

### L7a — the screenshot code out to the plugin

- **Moves**: `shot_bmp`, the colour-wheel overlay code and the body of `shot_try` (≈ 2 KB); `hls_exit`
  gets a dispatcher stub.
- **Stays in the firmware**: the menu side (≈ 1.5 KB: "Screenshot" name and help in the Button Function
  picker, the extended row cells, the two setting value lists). Menu records point to it from boot, so
  it must load with them.
- **Behaviour change**: a Screenshot button works from the first half-press (as the looks); without
  `PLUGIN.BIN` the menu still shows Screenshot but the button does nothing.
- RAM test, ladder step L7a, flash.

### Known issue to fix with the plugin work: INFO display modes

**L6i (flashed):** pressing INFO to change the live-view display mode does not hide or show the distance
bar. The camera shows and hides its own Panel 10 readouts per mode, but `hud_dof.s` sets the bar's 12
widgets visible whenever there is lens data (`set_vis_all`), so the bar stays on in modes that hide the
info (image only and similar). Reported by the user 2026-12-08; left for the plugin work.

**Required behaviour (user, 2026-12-09):** the bar shows on the **standard live-view screen** only, and
turns off when INFO switches to any of the secondary screens (histogram, highlight & shadow, level gauge,
image only, whichever LV-Info enables), on the LCD and in the EVF.

**Fix (global, for every plugin widget):** read the camera's current INFO display mode on each live-view
tick and show our widgets only when it is the standard screen. The display-mode variable (and the LV-Info
settings that choose which screens INFO cycles through) is not traced yet: find it first, e.g. by RAM
snapshots taken on each INFO screen and compared, or from the code that shows and hides the histogram
and level-gauge widgets on Panel 10. Following a stock readout's visibility instead (widgets have
IsVisible at vtable **+80** next to SetVisible at +76; SetVisible `0x60cd8f7c` calls it) is not enough
on its own: readouts such as the shutter-speed digits (ID 43) probably stay on in some secondary screens.
The plugin's widget helper should apply the rule to every widget it adds, so later readouts (battery %,
focus meter) behave the same, with a per-widget choice of which screens they appear on. RAM test: cycle
every INFO screen on the LCD and in the EVF; the bar must appear only on the standard one.

**Why not in L6i now:** the change is ≈ 30 B and the bar's code area has 3 B free; it would need a
helper moved to another fragment (`---rec write commands---`, `0x6063dc17`, 121 B) and a reflash.

### Distance bar redesign (with the plugin version; user's choice 2026-12-09: mock-up "G")

Mock-ups were made locally from camera pixels (`firmware/hud_mock/`, not committed) after comparing
with Fujifilm's MF distance bar. Chosen layout:

```
  0.1   0.2   0.5    1     2     5     10    ∞
                                             m
 [=========[####|####]======================]
```

- **Labels 0.1, 0.2, 0.5, 1, 2, 5, 10, ∞** (a 1-2-5 series; 3 and 30 are dropped, 0.1 and 0.2 added).
- **Equal gaps:** the 8 ticks are evenly spaced across the bar (first and last tick 14 px inside its
  ends; 400-px bar → 53-px steps). Inside each gap the position is log-interpolated between its two
  labels, so the focus box still moves smoothly. Below 0.1 m clamps to the first tick; the last gap runs
  from 10 m to 40 m, and beyond that (and `0xffffffff`) sits on the ∞ tick. `pos_of` becomes a small table
  of tick distances plus the existing 5-bit log table.
- **Unit:** the camera's own small bold "m" (as in the focal-length readout "20mm"), stacked **under the
  ∞**, both centred on the last tick inside the bar: ∞ moves up into the label row, the "m" sits just above
  the bar. The LCD layout stays symmetric (x 160–560) and nothing reaches the EVF icons (x ≈ 575).
  To check: whether the image table has a single "m" or only the "mm" pair (if only the pair, crop it in
  the plugin or draw our own "m", as the decimal point).
- **Decimal points:** "0.1", "0.2" and "0.5" are each "0" + our dot image + a digit, so three dot
  widgets (one shared record).
- Depth-of-field maths, colours and the focus box are unchanged; the emulator reference scale changes to
  the tick table.

### After

New features (battery %, the focus meter, a Caduceus menu row: notes/25) go into the plugin, and only
need a firmware step when they need a new hook site.

## Revision: one feature block, hooks only in the image (2026-12-18)

**Goal (user's choice).** All feature code, tables, icons and strings live together in one block. The flashed
image keeps only what has to be there: hook jumps, small trampolines and the loader, plus the direct edits that
are cheaper than a hook. With no block loaded the camera behaves exactly as stock.

**Where the block comes from.** Two candidates, the same block format for both:

- *Internal flash* (proposed by another agent, checked against notes/33, 34, 36): the block sits in the 0xFF tail
  of the update file (flash `0x41418000`, 32 KiB-aligned, 12 KiB past sec8's empty slot, well before the non-FF
  data near the end). The updater writes the whole 21,364,736-B block, tail included (notes/34 §12), and boot
  never copies it, so the loader reads it with `sub_60073bd2` in mode `0x1xx` (NAND read `0x6011da4b`) into a
  heap block. No card dependency, no card-write crash risk (notes/29), any time after boot; but every feature
  change is a firmware update again.
- *`PLUGIN.BIN` on the card* (steps L7/L7a above): read on the first half-press like `LOOKS.BIN`; feature changes
  are a new file, deleting it turns features off.

**Safety rule for the flash route.** In `sub_60073bd2` the mode alone picks the operation: `0x0xx` writes
(`0x6011dad3`), `0x2xx` erases (`0x6011dced`). The mode is a constant in the loader and in every probe, and om-emu
must show the call reaching `0x6011da4b` and never the write or erase path before anything runs on the camera.
The read must land in a heap block, never image RAM.

**No pointers into the block from the image.** The block's address is only known at run time and the image can't
be written then, so a stock data pointer can't be repointed at it. Each pointer edit becomes a hook on the code
that reads it: the hook returns our table when the block is loaded, the stock one otherwise. Code pointers (panel
slots, object factories) may point at fixed trampolines in the caves. This also removes the boot-order problem:
before the loader runs, every hook falls through to stock.

| Preset MF today (pointer edited) | As a hook |
|---|---|
| GUI parents 2 and 4 -> our state and AF-bar copies | the function that looks up a GUI parent |
| AF group descriptor -> our records / values | the AF group's record and value lookup |
| key 11's lists, setting 290's icon lists, SCP names | the readers of those lists |
| SCP cell list, top-left icon list | already covered by the `premf_idx` hook; drop the list edits |
| panel slot 240, object-factory slot | code pointers: fixed trampolines |

Open: find those readers and count the hooks (some may share one lookup function).

**Hook shape.** Each hook site jumps to a trampoline in the caves: if the block is loaded, call the block's entry
for that hook (an entry table in the block header); if not, run the replaced stock instructions and return.

**Which patches move.**

| Patch | Moves? | Why |
|---|---|---|
| Distance bar (`hud_dof`) | yes, first | about 2.5 KB in caves; frees `aud` (981 B) for the loader and trampolines |
| Screenshot (`shot_bmp`) | yes | about 4.5 KB over eight caves, all freed |
| Preset MF | built in the block from the start | about 6.6 KB; never fitted the caves (largest free fragment 121 B) |
| Look builder (PEN-F colour engine, `LOOKS.BIN` reader) | mostly | builder code moves; its hook stays; look data stays in `LOOKS.BIN` |
| UP opens the wheel (L6k), arrow hint (L6l), MENU on the wheel (L6m) | probably not | a few bytes each, mostly changed branches; trampolines would cost more |
| WB in Color Creator (L6j/L6n) | no | changed numbers in the stock rule table, no code |
| Loader, trampolines, hook jumps | no | they are the part that must be in the image |

**Order.** (1) om-emu: the loader's read path and mode check; (2) a read-only RAM probe on the camera that also
runs code from the heap block; (3) the loader plus the distance bar in the block, RAM test, ladder step, flash;
(4) Preset MF built into the block; (5) the screenshot code when it is next changed; (6) the look builder last,
as the core feature. Working features move only when they are next changed, not all at once.

**Trade-off.** One block, one build, one CRC, and the caves left for hooks; but one loader bug takes every moved
feature out at once (they fall back to stock), so the loader gets the most testing.
