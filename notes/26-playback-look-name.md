# Note 26 — Playback info screen shows the current look, not the photo's (bug + fix plan)

**Body:** E-M5 Mark II (`0x1180`), firmware 4.1. **Status:** bug confirmed on camera (2026-12-05);
fix designed, one trace open (playback gate). Nothing built or flashed.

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

## Fix: read the photo's own ImageDescription in playback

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

**Hook 9 change (about 60–80 B):** for id 1270 / 2323, **only when the playback screen is
drawing** (see below), read ImageDescription:
- length 1..12 → show it (for id 2323 with the `@A07D@` prefix, as now);
- empty, missing or longer than 12 (stock writes "OLYMPUS DIGITAL CAMERA", 22 chars) → stock
  label "Color Creator".

The name is the one recorded at the shot, so it stays right after `LOOKS.BIN` changes. B&W
photos show the bare name (EXIF has no "BW " prefix); add the prefix only if UserComment is
read too (UNDEFINED type; `api_play_dummy_Get_ExifTag_UNDEFINED` is a stub, so not that way).

## Open: how the hook knows it is drawing playback

The reader keeps pointing at the last photo viewed after playback ends, so without a gate the
SCP would show an old photo's name. Checked so far:

- **Current image handle `0x61876bec`:** rejected. It is swapped by ~40 call sites (set and
  restore around bank/thumbnail work); one site clears it conditionally (`0x6078d8e6`). Not an
  "in playback" flag.
- **`GetString` callers:** 46 direct call sites, all generic label widgets
  (`0x60bbcff8`, `0x60be3958..0x60bf63a8`, `0x60c073c9..0x60c49512`, `0x60cd932f..0x60cd9c6a`).
  The immediate caller does not identify the screen.
- **String-id tables holding 1270:** `0x60f6615c` and `0x60f68758` (identical (string id, value)
  pairs, values 1..29) and four others. None is clearly playback-only.
- **`play_rec_mode_change_notify` `0x60b3d42b`** (notes/24): calls the pool decision only;
  no mode flag stored there.

**Next step: a RAM probe on the camera** (method as notes/16b, notes/19; no flash). In hook 9's
id-1270 path, copy the first 64 B of the stack (return addresses of the screen's draw chain)
into a ring buffer in `P` (our heap buffer, not image RAM). Open the SCP, the Picture Mode menu,
then the playback info screen; read the buffer over U_SHELL. A return address that appears only
for playback is the gate: compare it in the hook (stack depth fixed by the draw chain), or hook
that playback function to set a flag in `.bss`. Then verify in the emulator, RAM-test, and flash
as a new ladder step (hooks 8, 9 unchanged elsewhere).

**Camera checks for the fix:** playback info of a colour look, a B&W look, a slot-0 Color
Creator photo, a Natural photo, a photo from before `LOOKS.BIN` changed; then SCP and Picture
Mode menu still show the live look; also playback with no `LOOKS.BIN` (stock label).
