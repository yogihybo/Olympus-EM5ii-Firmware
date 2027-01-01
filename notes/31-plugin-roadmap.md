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

**Fixed in L17e (2027-01-01), notes/29 §INFO.** The variable is setting 28.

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

**Readers found (2026-12-19; D, and X with every table below back at its stock bytes).** Most need no hook: the camera
keeps its own pointer to the table in RAM, which the loader may write.

| Preset MF today (pointer edited) | In the block |
|---|---|
| GUI parents 2 and 4 -> our state and AF-bar copies | no hook: the machine object (`*0x615e9970`) holds the table's address at +4; point it at our 19-entry copy |
| AF group descriptor -> our records / values | no hook: the lookup `0x602b0443` walks a hash in RAM (heads `0x618655ac`, nodes {descriptor, next}); point 290's node at our 20-B copy |
| key 11's lists | one hook: `0x60c7df22` (id 0 = the 52 records of 52 B at `0x60f63f48`, for both users, `0x60c7de6b` and `0x60cd7496`) returns a copy with our record 11 |
| SCP cell list, top-left icon list, five live-view icon lists | `premf_idx`: puts our list (+136) and count 6 (+131) into the icon object itself |
| setting 290's icon lists, SCP names | dropped: nothing changed without them |
| panel slot 240, object-factory slot | pointers to fixed trampolines |
| member row of 290 (`0x60346726`) | stays a 4-B edit: the stock getter and setter ignore id 2001 |

The hash is built once at boot (`0x602b03ec`, from `0x602a5877`); the GUI tick re-checks 290's node in case that runs again.

**When the loader runs.** In `hls_hook` (`0x603f8128`), on the first event: in om-emu that task gets four events
(`0x0301....`) during boot with no key pressed (X), so P-MF is there before the first use; on the camera the half-press is
the proven event, and the fallback. It prepares the tables, then writes the state word last.

**Count.** 11 guarded hooks (a 38-B stub that needs no free register), 2 unguarded stubs (12 B: panel case and
constructor, only reachable from the block), the loader (372 B) and its call (32 B). By section, since a hook may only
jump to a section loaded no later than its own:

| Hooks | Section | Stub goes in |
|---|---|---|
| getter `0x602d6bcd`, setter `0x602d6c2e` | sec1 | two sec1 caves (42 free of 60-114 B, notes/28) |
| `0x6047d4f0`, `0x6047e226`, `0x6076f662` | sec2, sec2, sec3 | three sec2 caves (11 free) |
| `0x60bc57a3`, `0x60bc57e0`, `0x60cd8fa0`, `0x60c53a6c`, `0x60c7df22`, `0x60bb43dc`; both unguarded; loader + call | sec4 | `aud`: 656 of 981 B, once the distance bar is in the block |

Block: about 7.6 KB stored (Preset MF 6.6 KB, the bar 1 KB; the bar's other caves can follow later) and about 5.6 KB of
table copies built at load in the rest of the 16,384-B heap block, written and read through the cached alias.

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
(4) Preset MF built into the block (3 and 4 can share one RAM test and one flash: the bar has to move to make room); (5) the screenshot code when it is next changed; (6) the look builder last,
as the core feature. Working features move only when they are next changed, not all at once.

**Trade-off.** One block, one build, one CRC, and the caves left for hooks; but one loader bug takes every moved
feature out at once (they fall back to stock), so the loader gets the most testing.

## Built: the distance bar and Preset MF in one block (2026-12-19; om-emu = X, build = D, RAM test on the camera)

`cc_profiles/ext/`: `block.s` (header, 13-entry table, `ext_init`, `ext_attach`), `stubs.s` (what the image keeps),
`make_ext.py` (builds both and a draft ladder step L6o into the gitignored `build/ext/`), `ram_copy.s` (RAM tests only) and
`emuload.mjs`. `hud_dof.s`, `premf/*.s` and `flash_ext_loader.s` are shared with the older builds through `EXT_BLOCK`.

| Part | Size |
|---|---|
| block stored in flash (code, icons, texts, 264 relocations) | 9,600 B (the 7.6 KB above left out three of the bar's caves and the setup code) |
| tables built at load, after it in the same heap block | 6,372 B; 412 B left of 16,384 |
| `aud`: loader + 8 stubs | 608 of 981 B |
| two sec1 caves / `mvr ctrl` (sec2): settings / focus stubs | 36 + 38 B / 121 of 301 B |

Image against L6n: 2,774 bytes. The bar's other five caves are back to the stock help text.

- **Bar state.** It now lives in the block, not behind `LOOKS.BIN`'s pack pointer: the bar and Preset MF no longer need the
  card file.
- **Table pointers.** `ext_attach` runs on every GUI event and swaps the GUI parent table and 290's hash node only while they
  still hold the stock address.
- **Bug found by the missing-block test.** At `0x60bc57a3` and `0x60cd8fa0` the 5-byte `jmp` also covers the first byte of
  a 2-byte branch; the stubs' stock path returned onto it and trapped. The stubs now do that branch themselves, and
  `make_ext.py` refuses a return address inside any hook site. With a block loaded the path is never taken.

| om-emu test (X) | Result |
|---|---|
| good block | loaded on the first event; bar in live view; P-MF in the AF bar, SCP and live view; the screen, dial, MENU, OK; lock 1 in P-MF, 0 on the screen; back to S-AF, on to C-AF |
| blank flash; one wrong byte | state word 1, both table pointers stock, five AF modes, no bar, INFO does nothing in the AF bar, no trap |
| P-MF still saved, no block | reads as S-AF everywhere, lock 0 |

om-emu cannot read the flash tail, so there the loader's read is a copy from the section gap, where the test slices put the block;
only that one call's target differs from the flashable image. The same slices are the camera RAM test (`build/ext/ram`). The old bar's hook is
the first thing replaced, as its caves are overwritten next.

**Camera RAM test (2026-12-19): PASS.** All 23 slices loaded (`ext/session.py`); the block loaded on a half-press, and the user
reported that everything on the test list seemed to work: bar, P-MF in the SCP, the setting screen with real AF, the preset held
against half-press and focus ring, the same after another settings bar (notes/45 §32), S-AF, MF, movie. The loader's state
sector (`XS0`) reads `0x61458a00`, the block's cached address: a clean load.

**Two start-up faults found before flashing (2026-12-19), neither visible in a RAM test.** Both were in `t_hls`, the stub that
starts the loader from `hls_hook`'s exit, where events come during start-up:

1. It sat in `aud` (sec4) while `hls_hook` runs from sec3: an event before sec4 was in RAM would have run blank memory, the L6
   boot hang again (notes/23). Caught by the load-order check in `preflash.py`. The stub is now in `mvr ctrl` (sec2).
2. The first fix tested the GUI state there through `0x615e9970`, which `c_start` does **not** clear (its ranges:
   `0x6166b900..`, `0x61b83a40..`, notes/20 §1): a garbage pointer until the menu task has set it up.

Now `t_gui`, in the menu task's loop, sets the state word to 2 when live view (0x0108) is up, and `t_hls` reads only that word
(.bss, cleared). So the loader never runs during start-up, and a fault in it cannot stop the camera from starting. State word: 0
start-up, 2 live view up, 1 tried and refused, else the block. In om-emu, started from a whole image, the block loads by itself
about 1 s after live view, no key pressed (X).

`preflash.py` builds the update file, the way back to L6n and the stock restore file into `build/L6o/` and checks them (all pass, updater
validator and write request included; `verify_flash_ext.mjs` also runs this image's own loader on its own flash tail, 33/33).
The changed stubs need a second RAM test: slices `XC*`; the flashable image differs from them only in the target of the
loader's read call (3 B).

**Second camera RAM test (`XC*`, 2026-12-19): PASS**, reported by the user: everything works. The bar came with the first
half-press, not by itself: an idle camera in live view sends no HLS event, where om-emu does. After a flash, events at power-on may
or may not come after live view is up; if not, the block loads on the first half-press, and with P-MF saved that first
half-press may still focus as S-AF. To check on the flashed camera. State sector saved as `XS1` (not read yet).

**FLASHED as L6o (2026-12-19): PASS** (update file sha256 `6fbd1fcca12d4446...`, by the user over L6n). The camera starts normally and
the distance bar is in live view straight away, with no half-press: the block was written by the updater, read back from the
flash tail, and loaded by itself after start-up. P-MF works, and its saved distance comes back after power-off and on. `XS1` from the
second RAM test read `0x61480c80`, a clean load. Not reported separately: the first half-press with P-MF saved, a lens change, a
manual lens.

Was open, only after a flash: the real read of a written block, load at boot without a key, and power-off /
lens change with the saved distance.
