# Note 26 — Playback info screen shows the current look, not the photo's (bug + fix plan)

**Body:** E-M5 Mark II (`0x1180`), firmware 4.1. **Status (2026-12-06): fixed. L6g (v2) RAM-tested and flashed: PASS** (Firmware shows 4.1 CC; playback INFO shows each photo's look). Bug confirmed on camera (2026-12-05);
fix built as ladder step **L6g** (group `pbname`) and cleared by emulator and static checks
(2026-12-05); retargeted to the picmode immediate after two failed RAM tests (2026-12-06).

## Bug

Playback info screen (`INFO` in playback) for a photo shot in Color Creator shows the look
selected **now** (e.g. "Cl. Chrome"), not the look the photo was shot with. Photos shot in other
Picture Modes (Natural, Art Filters, ...) are labelled correctly.

**Cause:** hook 9, `osd_name_hook` ([`cc_stub.s`](../cc_profiles/cc_stub.s), global OSD
`GetString` at `0x60bc57e0`), replaces string ids 1270 ("Color Creator") and 2323
("@A07D@Color Creator") with the look named by the **live** properties `PROP_CC_HUE` /
`PROP_CC_VIVID`. That is right for the Super Control Panel and the Picture Mode menu. Playback
only asks for id 1270 (the photo's Picture Mode is Color Creator); `GetString` has no image
context, so it gets the live look. Consequences: every Color Creator photo shows the same name;
with the dial on slot 0 they all show "Color Creator".

**Not affected:** the name stored in the file. Hook 8 (`exif_hook`) writes it from the capture
struct at shot time: ImageDescription `0x010E` (≤ 12 chars, NUL-padded in 32 B) and UserComment
`0x9286` ("Caduceus <name>"). Ladder L5 tested EXIF, wheel, SCP and menus, but not playback.

## Reading the photo's EXIF in playback

Playback has a reader for ASCII EXIF fields of the photo on screen:

| Address | Name (debug string) | Use |
|---|---|---|
| `0x602dea00` | `api_play_Get_ExifTag_ASCII` | `d0` = IFD number, `d1` = tag, `a0` = copy buffer or 0, `a1` = max length. Returns `a0` = pointer to the text inside the parsed EXIF, or 0. ~20 stock callers. |
| `0x602de992` | `api_play_Get_ExifTag_Data` | same, numeric fields; returns 0 on success |
| `0x61876bec` | current playback image handle | set by `api_play_Set_Current_ImageHandle` (`0x602ded54`) and `..._Set_Bank_ImageHandle` (`0x602df1c7`) |

IFD numbers, from the stock call sites (tag in brackets):

| IFD | Section | Evidence |
|---|---|---|
| 1 | IFD0 (main image) | Orientation `0x0112`, ~30 calls |
| 3 | Exif | ExposureTime `0x829A`, FocalLength `0x920A`, ... |
| 4 | GPS | tags 2, 4, 17 |
| 9 | Olympus Equipment | CameraType2 `0x0100` (first 5 chars compared) |
| 10 | Olympus CameraSettings | PictureMode `0x0520`, `0x052F`, `0x0531`, ... |
| 12, 13 | other Olympus maker-note IFDs | |

So the photo's look name is `api_play_Get_ExifTag_ASCII(1, 0x010E, 0, 0)`.

## The playback label comes from its own table (static trace, 2026-12-05)

The playback detail screen does not share the SCP's label source. The chain:

1. `api_play_Get_StillInfo_ExifData` (`0x602e21ef`) fills the photo's info record. Its helper
   `0x602e1836` turns maker-note PictureMode (`0x0520`, IFD 10) into a playback "colour tone"
   code at info `+400` (jump table `0x603d205c`): 1 Vivid, 2 Natural, 3 Muted, 4 Portrait,
   5 i-Enhance → 6, 6 e-Portrait → 21, **7 Color Creator → 22**, 8 → 25, 9–11 → 23,
   12–14 → 24, Monotone (`0x100` bit) → 5.
2. `Rec_View_Viewer` (debug strings `Rec_View_Viewer::Iso()`,
   `"&this->PlayDetails.ucPicMode = %d"`) method `0x60ca8557` takes that code from object
   `+304`, looks it up with `0x60c761f1` in a 24-entry (code, string id) table at
   **`0x60f7a4c0`**, and stores the label id at object `+126`.
3. Table `0x60f7a4c0` ends `(21, 114 e-Portrait)`, `(23, 2644 Underwater)`,
   **`(22, 1270 Color Creator)` at `0x60f7a578`** (id word at **`0x60f7a57c`**). The only
   reference to the table is `0x60ca8587`. The SCP and menus use other tables
   (`0x60f6607c` / `0x60f68678`, icon labels; `0x60e8aa44`, read by a live-view screen with
   UI data item 116).
4. The label widget then calls `GetString` (`0x60bc57e0`, no range check: `a0 =
   table[lang][id]`), where hook 9 sits.

English string ids were decoded from the OSD string list in block 1 (UTF-16LE, sequential;
checked 310 Vivid, 311 Natural, 1270 Color Creator, 2323 `@A07D@Color Creator`).

## Fix: a playback-only string id, resolved from the photo's EXIF

- **Data patch, 2 bytes:** the id word at `0x60f7a57c`, `1270` → a private id `PB_CC`
  (`0x0cc0`). Only the playback detail table changes; the SCP, menus and wheel keep 1270 and the
  live-look behaviour.
- **New entry in front of hook 9 (`pb_name_hook`, 167 B as built):** if `id == PB_CC`, read
  `api_play_Get_ExifTag_ASCII(1, 0x010E, 0, 0)`:
  - length 1..12 → return it as UTF-16 (own buffer in `P`);
  - otherwise (missing, empty, stock "OLYMPUS DIGITAL CAMERA", 22 chars) → set the id to 1270
    and continue into stock `GetString`, so the label reads "Color Creator".
  - `PB_CC` must never reach the stock table lookup (it has no range check).
- **No playback gate needed:** the id only exists on the playback detail screen.

The name is the one recorded at the shot, so it stays right after `LOOKS.BIN` changes, and it
works with no `LOOKS.BIN` on the card. B&W photos show the bare name (EXIF has no "BW " prefix);
the prefix would need UserComment (UNDEFINED type; `api_play_dummy_Get_ExifTag_UNDEFINED` is a
stub, so not that way).

## Open checks

- **Rec View.** `Rec_View_Viewer` also drives the review after a shot. If Rec View shows this
  label, check the EXIF reader returns the new photo there and not the last played one. If it
  doesn't, fall back to the live look when not in playback (the live settings are the photo's
  during Rec View).
- **Which image the reader uses** on the detail screen while scrolling (`0x61876bec` is swapped
  by ~40 sites for bank/thumbnail work); confirm the label follows the photo shown.

## Earlier gate candidates (not needed now)

- **Current image handle `0x61876bec`:** not an "in playback" flag (set and restored by ~40 call
  sites; one conditional clear at `0x6078d8e6`).
- **`GetString` callers:** 46 generic label widgets; the caller does not identify the screen.
- **`play_rec_mode_change_notify` `0x60b3d42b`** (notes/24): no mode flag stored.
- A RAM probe logging the draw chain's return addresses stays the fallback if the table route
  fails on the camera.

## Implementation (L6g, group `pbname`)

- `cc_stub.s` `.pbn` at `0x605f6440` (167 B), in the free part of the reclaimed avm help string
  between `.ap` and `.fwv` (load 3, before the site's load 5). `pb_name_hook`: id `0x0cc0` →
  EXIF path above; any other id → `jmp osd_name_hook` with `d0` intact. Keeps `d1`, `a1`, `mdr`,
  `d3`, `a2`, `a3`, `sp`; stores only to `P+7040..7065`. The reader is called in the stock form
  `call 0x602dea00,[d2,d3,a2,a3],52` (byte-identical to stock call sites).
- `build_and_patch.py`: group `pbname` (needs `ui` + the stub groups) writes `.pbn`, re-points the
  GetString site `0x60bc57e0` to `pb_name_hook` (6 B), and sets the table word `0x60f7a57c`
  to `0x0cc0` after checking the stock entry `(22, 1270)`.
- `flash_ladder.py`: step **L6g** = L6f + `pbname`; extra RAM-delta windows: the GetString site
  and the table word (`.pbn` lies in the `.stub3` window). All steps cleared; **L3–L6f are
  byte-identical to before** (L6f still `60aeb1f81f60b767…`, as `patch/L6f.json`). L6g main-only
  container `ccd02f9c96ab0732…`.
- `verify_om_emu.mjs` 134/134 (6 new, reader stubbed at `0x602dea00`): table word; "Velvia";
  12 chars; trailing spaces trimmed; 13 chars / stock description / empty / spaces / control /
  high byte / no tag → stock "Color Creator"; no `LOOKS.BIN` → stock, reader not called; ids 1270,
  2323 still the live look, 310 stock, reader never called; registers, `mdr`, `sp` kept; no
  other byte of `P` written.
- **Not covered offline:** the real reader (playback image state is not emulated). The RAM test
  covers it.

## RAM test (on the L6f camera, before any flash)

Three `file memload` blocks from the L6g image, **in this order**:
1. `.pbn` (sector `0x605f6400`): unreachable until step 2.
2. GetString site (sector `0x60bc5600`): now every id passes through `pb_name_hook`, which hands
   all stock ids to `osd_name_hook`; nothing visible changes yet.
3. Table word (sector `0x60f7a400`): playback starts using `0x0cc0`.

**Staged 2026-12-06** (`make_ram_test_files.py --delta-base ladder/L6f --delta-target ladder/L6g
--enable-last 0x60f7a57c`, copies in `cc_profiles/build/sd_ram_test_l6g/`; the dev card's old
`Q1`–`Q3` backed up to `cc_profiles/build/card_backup_20261206/`). Dump names `Y4`–`Y6` (`D1`–`D3`
and `L1`–`L3` are taken on the card). One U_SHELL session:

```
file memdump Y4 605f6400 512    (expect == V1, L6f)
file memdump Y5 60bc5600 512    (expect == V2)
file memdump Y6 60f7a400 512    (expect == V3)
file memload Q1 a05f6400 512    165 B: .pbn
file memload Q2 a0bc5600 512    4 B: GetString site -> pb_name_hook
file memload Q3 a0f7a400 512    2 B: table word 1270 -> 0x0cc0 (last)
```

### RAM test result (2026-12-06): FAIL, wrong table

- Pre-load dumps `Y4`–`Y6` = L6f. `Q1`, `Q2`, `Q3` loaded, `status 0x0000` (Q2 needed a retry).
- **User: the playback info screen still shows the current look for every photo.** No hang.
- Read-backs after the loads: `Y7` (cached `60f7a400`) and `Y8` (uncached `a0f7a400`) = L6g, table
  word `0x0cc0`; `Y9` (`60bc5600`) = L6g, site jumps to `pb_name_hook`. So the loads took and the
  CPU sees them: **the info screen does not get its label from `0x60f7a4c0`** (the static trace
  picked a `Rec_View_Viewer` path the INFO screen does not use). Dumps kept in
  `cc_profiles/build/live_dumps/l6g/`.

Other places that hand out id 1270 (searched u16 and u32 next to other Picture Mode names):

| Where | Shape | Used by |
|---|---|---|
| `0x60e8aa44` | u16[26] indexed by a mode code (9 = Color Creator, word at **`0x60e8aa56`**) | `0x60c208e9`: index = byte at `obj+808`, filled from UI data item 116; label set via `0x60cd8f46`. Prime candidate. |
| `0x60fc1130` | (code, id) u32 pairs, 25 entries, CC at `0x60fc117c` | property-label descriptors `0x60fc1b70` (props `0x1f9`…, `0x1fa`…), chosen by menu item 213/214 at `0x60d13dab`: two settings banks, likely RAW Data Edit Custom. |
| `0x60f625e6`, `0x60f8c222` | 12-B menu item records | Picture Mode menu lists |
| `0x60f6615c`, `0x60f68758` | (code, id) u32 | SCP / icon labels (already known) |
| `0x60efde84`, `0x60efdfec`, `0x60efe10c` | `0 ffff 7 7 4f6 ffff 7 7` | unknown widget records |

The EXIF reader guards itself: it looks the handle up (`0x60b41b0b`) and returns 0 for a missing
object, so a 0x0cc0 label reached outside playback falls back to "Color Creator" or a stale name,
not a crash (static reading).

### RAM test 2 (staged 2026-12-06): the u16 table `0x60e8aa44`

`Q4` (`cc_profiles/build/sd_ram_test_l6g_t2/`) is the L6f block `0x60e8aa00` (same as stock) with
the u16 at `0x60e8aa56` changed 1270 → `0x0cc0` (2 B). `Q3` is not loaded, so any change comes from
`Q4`. One U_SHELL session:

```
file memdump Y3 60e8aa00 512    (expect == V4, L6f)
file memload Q1 a05f6400 512    .pbn
file memload Q2 a0bc5600 512    GetString site -> pb_name_hook
file memload Q4 a0e8aa00 512    u16 word 1270 -> 0x0cc0 (last)
file memdump Z2 60e8aa00 512    (expect == Q4)
```

**Result (2026-12-06): FAIL, no change.** `Y3` dumped, `Q1`, `Q2`, `Q4` loaded (`Q4` after one
retry), `Z2` read back. User: playback info still shows the current look. So neither
`0x60f7a4c0` nor `0x60e8aa44` supplies the INFO screen's label (assuming the loads reach the
CPU: notes/17–18 warn that live-loaded code and data can sit behind stale caches, though the
live-loaded GetString hook worked in notes/19). Static table hunting stops here.

**Next: an on-screen probe.** A RAM-only `pb_name_hook` variant that, for id 1270, returns the
caller chain as text (the code return addresses found on the stack above `GetString`'s frame,
6 hex digits each) instead of the look name. The INFO screen then shows which code asks for its
label; the Super Control Panel shows its own chain for comparison. Trace statically from there.

### Probe build (2026-12-06)

- `cc_profiles/probe_pbcaller.s` (220 B), spliced by `cc_profiles/make_pb_probe.py` in place of
  `.pbn` (all other sections checked byte-identical to `cc_stub.elf`). Probe image = L6f + probe
  `.pbn` + the L6g GetString site jump; the table word stays 1270. Delta from L6f: 2 blocks.
- For id 1270 with `LOOKS.BIN` loaded: snapshot at `P+7040` (`PRB1`, counter, `mdr`, entry `sp`,
  64 stack words), label at `P+7312` = the first two image addresses on the stack other than
  `mdr`, 7 hex digits with the leading `6` dropped (`0C2091A` = `0x60c2091a`); `?` if none. Every
  other id, and no `LOOKS.BIN`: the L6f path.
- `cc_profiles/verify_pb_probe.mjs`: 8/8 (label text, snapshot, stores only `P+7040..7345`,
  registers/`mdr`/`sp` kept, one / no code word, no `LOOKS.BIN`, ids 2323 and 310 identical to L6f).
- Staged in `cc_profiles/build/sd_ram_test_probe/` (`Q1` = probe code, `Q2` = site, identical to
  the L6g `Q2`). On the card as `Q5` (probe code) next to the existing `Q2`.

Session (one U_SHELL connection, after a half-press):

```
file memload Q5 a05f6400 512    probe code
file memload Q2 a0bc5600 512    site -> probe (last)
  user: playback INFO on Color Creator photos, photo of the label; then the SCP
file memdump Z3 a1c18af0 16     pack pointer (offset 0xc)
file memdump Z4 a140e800 720896 large pool, holds P (snapshot at P+7040)
file memdump Z5 a15d1800 45056  mid pool, in case P is there
```

### Probe result (2026-12-06): the label comes from "GUI App picmode"

`Q5` (probe code), `Q2` (site) loaded. User: the playback INFO screen **and** the SCP both showed
`12F1084 12F1084` (`0x612f1084`, a data pointer the image-range filter let through: the label
does go through id 1270 on both screens). Dumps with the camera on playback INFO: `Z3` pack
pointer `0xa14b0f80`; snapshot found in `X9` (`PRB1`, count 4), kept in
`cc_profiles/build/live_dumps/probe/`.

- `mdr` = `0x60bf3c2e`: a generic label widget, `movhu (130,a2),d0; call GetString`. The id sits
  in the widget at `+130`, set earlier from a descriptor, so the stack does not name the screen.
- Code that loads 1270 as an immediate: `0x60bd9c4d` `mov 1270,d3` is case 22 of the switch in
  **`0x60bd9b00`** (debug string `[GUI App picmode]:ret = %d`): `d0` = mode code, `d1` = 0 → switch
  `0x60df0a60` (codes 1..25: 21 e-Portrait 114, **22 Color Creator 1270**, 23 Underwater 2644; the
  playback colour-tone codes of `0x602e1836`), `d1` ≠ 0 → switch `0x60df0ac4` (other ids, never
  reaches `0x60bd9c4d`). Returns the id in `d0`.
- Callers: `0x60bd7374` (`d1` = 1) and **`0x60bd7eac` (`d1` = 0) in
  `CPlaySingleFrame::showDispDetail_Entry`** (debug string), the playback detail display. So
  case 22 is reached only from playback detail.

### Fix v2 (2026-12-06): patch the immediate, not the table

- `build_and_patch.py` group `pbname`: `0x60bd9c4d` `2f f6 04` (`mov 1270,d3`) → `2f c0 0c`
  (`mov 0x0cc0,d3`), after checking the stock bytes. The table word `0x60f7a57c` stays 1270.
  `.pbn` and the GetString site are unchanged.
- `verify_om_emu.mjs` runs the real `0x60bd9b00`: stock 22 → 1270, patched 22 → `0x0cc0`; 21, 23
  and the `d1` = 1 switch unchanged. 134/134. Ladder: all steps cleared, L6f still
  `60aeb1f8…`; L6g main-only `f779f6fa39ca51aa…`; RAM-delta window `pb_picmode_imm` (3 B).

**RAM test 3 (staged):** delta L6f → L6g = `Q1` (`.pbn`), `Q2` (site), new block `0x60bd9c00`
(2 B). `Q1`/`Q2` on the card are unchanged; the new block is on the card as `Q6`
(`cc_profiles/build/sd_ram_test_l6g2/`). One U_SHELL session after a half-press:

```
file memload Q1 a05f6400 512    .pbn
file memload Q2 a0bc5600 512    GetString site -> pb_name_hook
file memload Q6 a0bd9c00 512    picmode case 22 -> 0x0cc0 (last)
```

Never load `Q6` before `Q2`: stock GetString has no range check for `0x0cc0`.

**Result (2026-12-06): PASS.** `Q1`, `Q2`, `Q6` loaded in order, all `status 0x0000`, no
retries. User: "it works, playback shows each photo's own look." Then, same session: SCP still
shows the live look, slot-0 / pre-port photo → "Color Creator", Natural unchanged, Rec View with
info: **all passed** (user). Next: flash L6g
(`f779f6fa39ca51aa…`) on the user's go, then the full L6g camera criteria (notes/23).

Never load 3 before 2: stock `GetString` would index its string table with `0x0cc0`, past the
2,699 strings, and read a garbage pointer. Dump each sector before loading and compare it with
L6f. Then do the camera checks below; power-off undoes everything.

## Next steps

1. ~~Implement and emulator-test~~ (done, above).
2. RAM test on the camera (above), then flash as ladder step L6g.

**Camera checks:** playback detail of a colour look, a B&W look, a slot-0 Color Creator photo,
a Natural photo, a photo from before `LOOKS.BIN` changed; scroll between them; Rec View with
info on; then the SCP and Picture Mode menu still show the live look; also playback with no
`LOOKS.BIN` on the card.
