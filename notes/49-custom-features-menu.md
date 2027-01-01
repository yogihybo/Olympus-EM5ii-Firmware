# 49. Custom Features menu, stacking with any lens, movies past 29 minutes (L7a, 1.2.0-alpha.1)

L7a builds on L6z (1.1.2), merged in after L6z was released, with its P-MF correction (notes/45 §45; fixtest passes on the merge). It adds a sixth main-menu tab, **Custom Features**, after Setup, with our own
icon. Its rows:

| Row | Id | Kind | Default | Effect |
|---|---|---|---|---|
| Distance Bar | 2287 | Off / On | On | the live-view focus distance bar (hud_dof) |
| Stacking, Any Lens | 2288 | Off / On | Off | focus stacking with any lens that offers focus bracketing (notes/47) |
| Unlock Movie Time Limit | 2289 | Off / On | Off | On: movies past 29 minutes (32400 s; 4 GB files, at most 5, heat as stock). First named "Movie 29 min Limit" with On = stock; renamed so that On adds the feature, as in the other rows |
| Looks Pack | 2290 | status | | LOOKS.BIN's look count, or "Not loaded" |
| Firmware | 2291 | status | | "1.2.0-alpha.1" (the build name was dropped from it) |

(1.3.0-alpha.1: a sixth row, Extra Look Packs = 2290; Looks Pack is 2291, Firmware 2292, and list C below is in the block; 1.3.0-alpha.2: Extra Look Packs opens a page of its own, and list B has three entries: notes/56.)
(L17b adds Hide Info on Half-Press, above Firmware: id 2317, as 2293-2297 are rows of Olympus's menus, Off / On in bit `0x20`. The names, helps and list C are now built in the second heap block from `cf_rows`; see notes/62.
With Reduce AF Hunting, 2298, that would be eight rows, and a tab can only draw seven, so Looks Pack is gone from it: LOOKS.BIN is the row Slot 1 on the page Extra Look Packs (`packpage.s`).)

It replaces the other agent's `custom-menu` branch. That branch's design is reused, and its review issues are fixed
here (below). Everything was tested in om-emu E118 (Panasonic 14-42 II emulated) and has not yet been flashed.

## The menu (all edits in the image; state in the block's heap)

- **Tab list.** The two visible-tab lists the menu chooses from (Custom Menu hidden / shown) are replaced with the
  stock 5- and 6-entry lists at `0x60f51ca2` / `0x60f51cac`: count at `0x60c6bccb` / `0x60c6bcdb`, list at
  `0x60c6bcd0` / `0x60c6bce0`. Their last two hwords swap (`0x60f51ca8`, `0x60f51cb4`: 4, 5 → 5, 4), so tab 4 (the
  stock Accessory Port tab, unused on the E-M5 II) shows last.
- **Names, help, items.** `t_menu` (`0x60c8d569`) hands the menu our copy of the master descriptor (`0x60f6fb4c`).
  `ext_init` copies the three tables (names `0x60f6fa5c`, help `0x60f6faa4`, items `0x60f6f9b4`) into the heap and
  puts in tab 4's entries (`cf_tab`, `cf_tabhelp`, `cf_items`). Each time the menu opens, `cf_looks` rebuilds the
  Looks Pack value.
- **Which rows exist.** The record at `0x60f53bd8` = {count << 16, hword id list} lists tab 4's row ids. The stock
  record holds 3 ids (`0x8ef`-`0x8f1`); its pointer to that list is the only thing that drops other ids. It now points
  to `cf_ids`, count 5. (L7a's first try put Looks Pack and Firmware in the tab's help line. That was wrong, and
  this record is what fixed it.)
- **Handler record `0x60f51098`.**
  - List A (+16) = `cf_style`: three 12-byte `{3 = picker row, id, 0}` entries. The reader at `0x60c469b2` steps 12
    bytes. (24-byte entries mapped row 3 onto row 2's picker. Type 1 in list B opens a submenu instead: our row
    showed the stock "C. Electronic Viewfinder" page.)
  - List B (+24) = `cf_none`: two `{0, id, 0, 15, 2, 0}` entries for the status rows. A count of 0 crashes the
    picker (trap at `0x8010`).
  - List C (+32) = six `{2, value << 16 | id, t_tog k}` handler entries, which write the setting.
- **Pickers.** `t_substyle` (`0x60c8e0e0`) gives ids 2287-2289 the Off / On style. `t_subitems` (`0x60c6cf67`)
  builds their two choices with the menu's own MALLOC, as the stock code does for its items.
- **The setting.** It is one u16, property `0x919` element 2, a spare slot (notes/45), tagged `0x50` in the high
  byte. Untagged means the defaults (bit 1 only). Bits: 1 distance bar, 2 any-lens stacking, 4 no time limit.
  `premf_get` / `premf_set` route ids 2287-2291 to `cf_get` / `cf_set`. Ids 2288 and 2289 appear elsewhere only as
  constants, and 2287 only in the stock Accessory Port row code, which this tab replaces. So intercepting their
  getter changes nothing else.
- **Distance Bar Off.** Live view only: the Preset MF screen's scale is the same bar, and keeps its focus mark and blue span (the first camera test showed them missing there; `followtest` with `BAR_OFF=1` checks it). hud_dof asks `cf_bits` before it shows its widgets, and creates new widgets hidden
  (S_VIS = -1) so that nothing flashes up first.

## Stacking and recording (from notes/47, now switchable)

- `t_stack` at `0x60413af3` (fcs_check_focus_stacking_enable): a lens in Olympus's list stacks as stock. Any other
  lens stacks only with bit 2 set.
- `t_rec` at `0x60555877`: movie types 3, 4 and 6 get 32400 s with bit 4 set, else the stock 1740 / 7200 s.
- om-emu: with the defaults, the 12-40 (listed) stacks, the 14-42 II doesn't, and the limits are 1740 / 7200 / 1740.
  After Stacking On and Limit Off in the menu, both lenses stack and all three types give 32400.

## The tab icon (our own drawing)

- `tools/make_cf_icon.py` draws it: a solid SD card with a top-right corner cut (6.5 px), the other corners rounded (radius 3.5) and a lightning bolt cut out. It
  writes a 64-bit mask per row to `cf_icon.inc` (rows 10-47 of 64 × 58, 304 B).
- The first time the menu opens, `cf_icon` turns the mask into two RLE type-3 images in the second heap block
  (BIG_SIZE + 4160, uncached as the bar's bitmaps): image 4402 (bright) and image 4403 (dim). hud_dof's `emit` packs
  the codes.
- **Shading and rim.** Each row's ink gets a one-pixel rim. Colours come from `cf_band`, which copies the stock tab
  icons' scheme: grey steps 78 / 79 / 76 / 75 blending in checkerboards, and a rim of 110 all
  round (138 of 255 in the menu's palette). Up to 1.2.0-alpha.1 it was 106 / 108 / 109 / 110 down the icon, which are 122, 38, 182 and 138 there: the
  sides showed steps half-way down (user). The dim image uses 80 and 107.
- **Lookup.** `premf_img` answers 4402 / 4403 from `cf_area` (0 until built: nothing drawn).
- **The tab's image list.** It sits at `0x60e41e34` in 15 equal copies, 0x144 bytes apart. Entries 5 / 11 / 17 are
  tab 4's normal, current and dim images: stock 31 / 37 / 25, now 4402 / 4402 / 4403.

## Checks

- **preflash:** ALL PASS. Against L6z (1.1.2), outside the block, only the menu's and the two switches' hooks, the menu
  edits and the stubs differ. The existing stubs keep their addresses (the new data is at the end of `.s1a` and
  `.s2`).
- **P-MF tests (om-emu, fresh starts):** postest, followtest, taketest, lensdroptest, touchtest, touchshoottest and
  levertest all pass. Run in one session, taketest errors and takes the next two down with it, as with L6y.
- **The menu:** all five rows show, each picker opens on its own row, values stick in the session, and Distance Bar
  Off hides the bar.
- **Not tested in om-emu:** keeping the setting across power cycles (`--nvram off`). That is for the camera test.

Block (with 1.1.2 merged in): 13258 B stored + 2872 B tables, 200 B of 16384 left. Stub cave `.text` 928 / 981 B.

## Camera (flashed 2026-12-22)

- **First flash (`ddd23819…`).** The icon looked right. On the Preset MF screen, with Distance Bar Off, the scale had no blue span and no focus mark; fixed (see Distance Bar Off above).
  The movie row's name read backwards: it was renamed "Unlock Movie Time Limit", Off = stock. The build name was dropped from the Firmware row.
- **Second flash (`c4a64314…`).** The user reports that all settings work and survive a power cycle. A screenshot (`SHOT0109.BMP`, kept in the gitignored `build/shots/`)
  shows the five rows (Distance Bar Off, Stacking Off, Unlock Movie Time Limit Off, Looks Pack "32 looks", Firmware "1.2.0-alpha.1"), with the tab last, after Setup, and its icon.
  The lens used wasn't stated.
- **Looks Pack stuck on "Not loaded"** (user, second flash): the menu opened before the first half-press, then reopened after LOOKS.BIN had loaded.
  The menu builder (`0x60c8d569`, where `ext_menu` ran `cf_looks`) runs once per power-on, so the text was never redone. `cf_get` now runs `cf_looks`
  whenever the row's value is read. om-emu: "Not loaded", then a half-press, then the menu again shows "32 looks".
- **Third flash (`c129a55c…`).** The user reports that Looks Pack now updates after the first half-press.
- **Stacking, Any Lens on the camera** (same build): the user checked that the row takes effect: with it On, focus stacking is offered with a lens not on Olympus's list. Lens: Panasonic 20mm.

## The help box (L17f, 2027-01-01)

INFO in the menu shows a row's help. The box has three lines of about 28 letters and doesn't wrap: a text needs its own line breaks (`\n`), as Olympus's have. A text that is too long is cut without notice. Measured in om-emu with an 83-letter text on every row:
rows 1 to 5 show all of it, row 6 stops after 70 (line breaks counted), row 7 after 33. Where the limit comes from is not known. `verify_flash_ext.mjs` checks our texts against it, with some margin.
