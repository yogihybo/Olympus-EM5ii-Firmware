# 56. Extra look packs on the rear dial (2026-12-26, after 1.2.0)

The investigation, by static reading of our own code and the notes; then the prototype's results (last section). Tags as elsewhere: D = read in the code, X = measured earlier, I = inferred.

**The idea** (issue 5, mock-ups `look_packs_mockup_*.webp`): Color Creator's rear dial (Vivid) picks the pack. 0 = `LOOKS.BIN`, -4 = the built-in B&W stocks,
-3..-1 and +1..+3 = up to six more ordinary Control Panel files. A position without a file shows the normal looks. Off by default.

**Verdict:** it fits. One hook changes how a look is found; the new code goes into the blocks; two more heap slots.

## Choosing the pack

- **One place to change (D).** Every stage of photos and live view, the EXIF name and the names on screen find their record with `find_look(hue, vivid)` (`cc_stub.s`). All pass the
  request's own Vivid already; today only -4 is told apart. So the pack can be chosen there, by Vivid, and no stage needs to know.
- **Do not swap the pack pointer** (`0xa1c18afc`) instead: a photo still being processed would take the new pack, and the caches, B&W records and text buffers live in the same block.
- **The hook.** `find_look`'s first instruction (6 B, `mov (0xa1c18afc),a0`) becomes a `jmp` to a `GO` stub in sec1, `find_look`'s own section. No block, or extras off: the replaced load, then on as
  today. `.s1b` has 65 B free (38 of 103); the stub needs about 35. `find_look`'s section is full, but the edit adds nothing to it.
- **In the block:** a table of eight pack addresses, indexed by Vivid & 7 (cannot run out of the table). An assembled trial of the lookup is 42 B.
- **Caches are safe (D):** the tone curve's key is Vivid << 8 | hue; the split-tone cache is keyed by its curve and tint bytes; the rest is made on every pass or image job.

## Traps found

1. **Text written past a pack.** `osd_name_hook` takes the address `find_look` returns as the main block and writes the name at +6160 / +6256. With an extra pack (2,624 B) that lands in another
   pack's records. Its section has no byte free. `premf_str` (block 1) sees GetString first, so the block can answer ids 1270 and 2323 itself while extras are on. A test must check the packs stay unchanged.
2. **Grain, glow and the noise filter use the dial as it is when the photo is processed**, not as it was at the shutter (`job_init_hook`, `nr_get_hook` read the live settings). True today for the front
   dial too. The wheel does not open from the panel while photos are being written (U, notes/52), so it should be hard to hit. To try on the camera: a burst, then the rear dial at once.
3. **Loading, or switching on and off, only while no photo is in work** (`POOL_USED` == 0, as `gr_apply`): else one photo could mix two packs.
4. **The rear dial may already be off 0** on someone's camera: today that changes nothing on a look. Another reason for off by default.
5. **Changing pack while recording a movie** is as unknown as changing a look then.

## Memory

- A pack is at most 2,624 B, so six take 15,744 B: one 16 KB slot.
- **Editing.** `edit.s` keeps two copies of 39 records (as loaded, as wanted). For six packs more: 174 x 64 = 11,136 B a copy. Block 2 has 15,228 B left, so one copy goes in a second slot; "as wanted"
  need not be a full copy, only the one record that waits for a photo to finish.
- **So two more slots**, not neighbours. Free on the camera (X, notes/46, 52, before block 2): 22 of 43 at rest, 19 at the fullest moment with movies; block 2 has taken 2 since.
- If a slot can't be had: no extra packs, everything else as now.

## Loading

- **Names:** `E118MOD\LOOKS_M1.BIN` .. `_M3`, `LOOKS_P1.BIN` .. `_P3`. They fit 8.3; `+` is not allowed there. Upstream has no names for several packs (searched its repository), so nothing clashes.
- **Checks:** as `LOOKS.BIN` (size, header, CRC-32s). Files are only read. A bad file counts as missing, and the menu should say so ("Not valid", not "No file").
- **When:** in the half-press task, which reads `LOOKS.BIN` today, right after it; only if switched on. Switched on in the menu: at the next half-press. This needs `t_hls` to call the block again.
- **Not known:** how long six files take at that first half-press. To measure on the camera.

## Menu and wheel

- **On / Off:** bit 8 of the Custom Features setting (property 0x919 element 2; 1, 2 and 4 are used). An untagged or older setting reads as off.
- **The row** is one more like the others. **The sub-page of the mock-up is the least certain part:** the stock Accessory Port tab opened sub-pages, which this body never shows, with a type 1 entry (D);
  their row lists include one of 5 ids (`0x60f53c38`), and ours needs 8. How such a page is built has to be traced. Without it: the On / Off row and one status row, "Extra packs: -2 -1 +1".
- **The wheel:** the lower dial's word is ours already (*Color* / *B&W*); "Pack -1" goes there. On slot 0 it stays *Vivid*, because stock Color Creator uses it.
- **The INFO panel** picks its record by slot (`gr_idx`, `li_update`); it must go by pack as well.

## Order of work, if it goes ahead

1. The hook, the table and the loader in om-emu, with a test: each position gives its own pack's records and names, a missing or damaged file gives the normal ones, packs stay unchanged, off = as 1.2.0.
2. On / Off row, the wheel's word, the INFO panel (show only on extra packs).
3. Editing in extra packs.
4. The sub-page.
5. On the camera: load time, a burst followed by the dial, photos from each pack, a movie, power off and on.

## Prototype: pack switching (L11a, 2026-12-26; flashed the same day)

Step 1 above, in `cc_profiles/ext/packs.s` (block 2: 1,024 B of code, one more heap slot when a pack is found).

- **The hook:** `t_find` at `0x603f8304` (`find_look`), entry 19 of block 1, then `pk_look`. The table is in `.text` on cache lines of its own and only used uncached: the image pipeline may run on the
  other processor.
- **Loading:** `t_hls` now also calls the block (entry 20) on each event of the half-press task. On a half-press it reads the switch, and only when that has changed, and no photo is in work, are the packs read
  (once per power-on), or switched on or off. The hook still reads nothing but the state word until live view has been up.
- **Names:** `premf_str` sends ids 1270 and 2323 to `pk_str`, which makes the text in the block's own memory for an extra pack (trap 1).
- **The switch** is bit 8 of property 0x919 element 2; no menu row yet, so only the tests turn it on.
- **A sixth trap:** live view keeps its finished tone curve by slot and Vivid. When packs go on or off that key is cleared, or the old pack's curve would stay.
- `mulu` is not known to om-emu's processor (trap 1 there); not used.

**Tests (om-emu):** `packcards.mjs` makes the test packs and card; `packscheck.mjs` 44 checks, `packnone.mjs` (no such files on the card) 5, all pass. All 8 positions x 32 slots give the right record; -1 is `LOOKS.BIN` in
reverse, and the camera's own colour stages give the same bytes there as for the mirrored slot at 0; a damaged, a missing and a too large file fall back to `LOOKS.BIN`; a photo in work delays the switch; off = as 1.2.0;
all packs in memory unchanged after names, wheel and a photo. The 14 existing tests pass (`postest` failed one check with five emulators running, and passed alone). `preflash.py` passes, with three of its checks
rewritten for the new start-up hook, its one read per half-press and the longer list of stubs.

**Not covered:** the load time and real photos (camera only).

## On screen: the menu row, the dial's word, the panel, the grey wheel (L11a again, 2026-12-26; flashed the same day)

- **Menu row "Extra Look Packs"**, Off / On, between Looks Pack and Firmware: id 2290, bit 8. Looks Pack and Firmware moved to 2291 and 2292. (2292 = 0x8f4 occurs in the image only as a line number of
  error messages and by chance in other data, never as a setting.)
- **The rows' actions come from the block now.** The menu looks a chosen value up in the tab's list C with `0x60c68827` (page, list, count); without an entry the choice is not stored. The stock list has room for six entries, and
  eight are needed. `t_act` at its entry goes to block entry 21, which gives our list (`cf_acts`) when the caller has the Accessory Port's (`0x60f4df94`, stock bytes again). One routine, `cf_act`, serves every
  entry, as the menu calls it with a2 = the entry. The six `t_tog` stubs are gone from the image.
- **The dial's word** (`li_dials`): with at least one extra pack on, "Pack 0", "Pack -1", ..; "Empty +2" at a position without a valid file (`LOOKS.BIN`'s looks); "B&W -4". With none, "Color -1" as in 1.2.0. "No pack +2" is too
  wide for the label.
- **The panel** shows an extra pack's look from that pack's record, and only shows it (`li_ro`): no bar, no arrow, the arrow keys do nothing, no "changed" marks. Edits belong to `LOOKS.BIN`'s looks and are still there back at 0.
- **The grey wheel** needs 29 looks in `LOOKS.BIN` and in every extra pack that is on: the camera reads the wheel's picture only when it opens, not when the rear dial turns.
- **Two faults found on the way.** (1) `dial_ids` lay behind text without `.balign`; a word of another length put it on an odd address, and the wheel crashed. (2) The panel called the filter of a B&W look in a colour slot "Green" when
  the look has no weights of its own; the photo is made with 38, 76, 14, no filter, so it now says "None". 1.2.0 has this too, for a B&W look in `LOOKS.BIN`'s slots 1-29.

**Tests (om-emu):** new `packsmenu.mjs` (13 checks: the four switches by the keys, loading and unloading) and `packspanel.mjs` (38: the eight words, 14 looks at six positions against their files, no key changes anything there, an edit at 0
does not show at -1 and is kept, an open list closed by the dial). `verify_flash_ext.mjs` has three more for the grey wheel, 68 in all. All 18 emulator tests and `preflash.py` pass.

**Left for later:** the menu page with each file's state (built since: the last section), editing in extra packs. **Camera only:** the load time at the first half-press, a burst and then the dial, photos per pack, movies, a power cycle, the grey wheel. `docs/TECHNICAL.md`
still describes 1.2.0 and moves with the release.

## Camera test 1.3.0-alpha.1 (flashed 2026-12-26)

All 18 emulator tests and `preflash.py` pass on the final build; `campackscheck.mjs` (10 checks) passes with the very packs below.

1.3.0-alpha.1 on the camera (build L11a, update `5668d312832d38a9...`; way back = 1.2.0, `8d45bb38ff5c6494...`). Say which lens is on. JPEG, or RAW + JPEG.

Test packs (`campacks.mjs`, in `E118MOD`): -1 weaker colours, -2 almost none, +1 strong colours, +2 the 29 colour looks in reverse order, -3 a damaged file on purpose, +3 no file.

1. **Before switching it on:** Custom Features shows six rows, Firmware 1.3.0-alpha.1, Extra Look Packs Off. The wheel says "Color 0", "Color -1" as in 1.2.0.
2. **Switch Extra Look Packs on**, leave the menu, half-press. Is there a wait or a hiccup, and how long? (The packs load now.)
3. **Turn the wheel's rear dial** on look 01: "Pack 0" Velvia, "Pack -1" M1 Velvia, "Pack -2" M2 Velvia, "Empty -3" Velvia, "B&W -4", "Pack +1" P1 Velvia, "Pack +2" P2 Atrophy, "Empty +3" Velvia. Live view follows each time: weak, almost none, strong.
4. **The wheel is grey** on a look, also after closing it at Pack -1 and opening it again. Slot 0 is coloured.
5. **INFO at Pack -1:** the panel shows M1 Velvia, no arrow; the arrow keys do nothing. At Pack 0 the arrow is back: change Highlights, go to -1 and back, the change is still there.
6. **Photos, same scene, look 01:** one each at Pack 0, -1, -2, +1, +2. Then one at B&W -4.
7. **Burst, then the dial:** at Pack +1 shoot about 10 in a row and turn to Pack -2 while the card light is on. All 10 must be strong. Take one more at -2: almost no colour.
8. **A short movie** at Pack +1, and play it back.
9. **Power off and on:** Extra Look Packs is still On. Half-press: is it on Pack 0 or the one left last, and is the look right?
10. **Switch it Off**, half-press: "Color -1" again, and position -1 looks like 0.
11. Menu, a P-MF photo and autofocus as usual.

If anything freezes: switch off, take the battery out for a moment, and leave the option off, or remove the `LOOKS_*.BIN` files from the card.

**Result (2026-12-26):** flashed; the user: "all went well". Panasonic 20mm. No delay noticed with the packs on; switched off, every position is back to `LOOKS.BIN`'s look (step 10). Six screenshots (SHOT0126-0131, slot 05) show on the camera: four packs load from the card; "Pack -2" to "Pack +2" and "Empty +3" with the right names; the
panel's values are the pack's own (Provia 400 saturation -3.4 / -1.4 / +0.6 / +3.6 at -2 / -1 / 0 / +1; P2 = Vision3 250D with its tones and tints); the bar and arrow only at 0 and at the empty position; the wheel is grey.
**No photos or movies of this test are on the card** (the newest, PC260199-0204, are from the 1.2.0 test), so still open: a photo per pack and a movie (8).
Step 7 (burst, then the dial) is dropped (the user): the camera itself does not open Color Creator while the buffer is busy, stock behaviour seen in earlier tests, so the dial cannot change the pack then. Each photo also carries its own Vivid.
Names longer than 9 letters are cut in these test packs ("M1 Provia 40") because of the added prefix; a pack from the Control Panel keeps its 12.

## The menu page (L11b = 1.3.0-alpha.2, 2026-12-26; flashed the same day)

Custom Features > Extra Look Packs now opens a page, as in the mock-up: "Use Rear Dial" Off / On, then "Pack +3" to "Pack -3": seven rows, one screen. The row itself still shows On or Off.

| Text | Meaning |
|---|---|
| 29 looks | the file was read and is good |
| No file | the card had none when the packs were read |
| Not valid | there is a file, but it failed a check |
| Not loaded | the packs have not been read since power-on: they load at the first half-press with the switch on |

All but the first are grey, and the cursor skips grey rows. The page never reads the card itself. Files stay as they were at the first read, until the camera is switched off.

**Two differences from the mock-up.** Pack -4 (B&W, greyed) has no row (the user, 2026-12-26): the stock page holds 7 rows, so it stood alone on a second screen, and could not be grey, as the cursor skips grey rows. The wheel says "B&W -4" there. A selected pack's row also shows the small arrow of a row with choices, though it has none.

### How a settings page works (panel 219)

- **Opening.** An action entry of type 1 names a GUI state (parent 14 and a number). The table at `0x60f477dc` (24 B each) turns the number into a record key, a page class and a page number: 0x3a (Anti-Shock) is key 0x50, class 0x30, page 0x28.
- **Ours** is number 0x1f: key 0x21, page 0x10, rows list 0x20. No menu record and no code found opens it in stock, and its record has no actions.
- **Class 0x30** is the constructor `0x60cdda97`. It finds the page's record at `0x60f94328` (47 of 20 B: page, rows, count, title, bottom line). `ext_afmenu`, already there for AF Mode, hands over our record for page 0x10.
- **A row** is 36 B: id, name (kind, string), its values and count, a second name, the choices and count. A value is `{value, 5, string}`; kind 5 is a plain ASCII string.
- **Which rows exist and which are grey** comes from `0x60c6cf67`, through the list at `0x60f537f8`. `ext_subitems` answers for list 0x20 with our ids, 2290 and 30000-30005. It must also give the last row that is not grey (+82).
- **What a choice does:** `ext_act` answers for the page with key 0x21.

### Code

- `packpage.s` (block 2): the page's record, rows and texts. `pk_why` in `packs.s` keeps why a file was not taken.
- `ext_subitems` (block 1, entry 22) replaces the stub's own body in the image. The image needed one more table entry (`0x60f5028c`, the page's picker row) and a different entry for the row itself (`cf_none`).
- Left: block 1 1336 B, block 2 12716 B. Image stubs 948 of 981 B, and 48 of 103 B in `.s1a` (was 96).

**Checked:** all 18 emulator tests, `campackscheck` and `preflash.py` pass (`packsmenu.mjs` now walks the page). Update file `e45cf198a6ab9291...`, way back = 1.3.0-alpha.1.

**Camera test (2026-12-26, Panasonic 20mm):** flashed over 1.3.0-alpha.1. SHOT0132: the page shows On, +3 "No file", +2 "29 looks", +1 / -1 / -2 "32 looks", -3 "Not valid" (the damaged test file); +3 and -3 grey. SHOT0133: "Pack +2" with P2 Atrophy and its own values.
Photos PC260206-0212, slot 01, one per position from +2 down to -4. The look name in each photo's EXIF:

| Position | Name in the photo | Mean saturation of the JPEG |
|---|---|---|
| +2 | P2 Atrophy | 43 |
| +1 | P1 Velvia | 118 |
| 0 | Velvia | 108 |
| -1 | M1 Velvia | 97 |
| -2 | M2 Velvia | 69 |
| -3 (damaged file) | Velvia | 95 |
| -4 | Acros | 0 |

Every position took its own pack, and the damaged file fell back to `LOOKS.BIN`. The framing drifted between shots, so the saturation figures are only a guide (0 and -3 are the same look).
Movie PC260213 (7.2 s, whole and readable): strong colours, the same in frames at 1, 3.5 and 6.5 s, as expected of +1. A movie does not carry the look's name, so the position is not proven by the file.
**P-MF on this build:** the user switched from AF and the lens went to the set distance. **Two more by the user, same day, both good:** a card with only `LOOKS.BIN` and the switch on ("it failed gracefully"), then the switch turned off on the new page ("everything was fine"). Every check of this build is done.
