# 27 — Screenshot on a Button Function (research, 2026-12-06)

**Status:** static research done; the BMP writer is written and emulator-verified (§6, 12/12); nothing on the camera yet, nothing flashed. A design for a "Screenshot" entry in the
camera's own Button Function pickers that saves the screen (live view plus the OSD) as a BMP on the card,
following fenykl's design for the E-M10 Mark II but made with flash-time data edits and our existing
half-press hook. The live-view and OSD capture behind it was proven on the camera over Wi-Fi the same day
(notes/25 G). All addresses are E-M5 Mark II firmware 4.1, main image (base `0x60021020`), unless a block
is named.

Source design: [atx/fenykl](https://github.com/atx/fenykl) (MIT), `sdk/docs/fnfunc.md`, `event.md`,
`shot.md`, `sdk/arch/em10ii/firmware.toml` (E-M10 II firmware 1.4). fenykl installs its tables at run time
from a C plugin loaded from the card; we keep "no CPU stores into image RAM" and "no code from the card",
so every table change here is a copy in a reclaimed cave plus pointer and count edits in the flash image.

## 1. Summary

| Part | Where | What changes |
|---|---|---|
| Ghost function ID | rule tables `0x60355594..0x603623b4` | none: **`0x3d1`** is already allowed everywhere Preview-like IDs are |
| Value lists | 9 setting records (§3) | 2 list copies with `0x3d1` appended; 9 `vals` pointers and sizes |
| Picker labels | 3 label tables + 15 key records (§4) | name and help copies + 1 entry; pointers and counts |
| Row value cells | 11 Custom-menu rows (§4) | 1 cell-table copy + 1 entry; pointers and counts |
| Press | existing HLS hook after `appevent::Wait_Event` (§5) | one more test in the stub |
| Screenshot | new routine (§6) | composes live view + OSD, writes `SHOTnnnn.BMP` |

Estimated size: ≈ 1.6 KB of data, ≈ 1 KB of code. Reclaimed debug-shell help strings in loads 1–3 hold
≈ 12.5 KB more by the strict count in [notes/28](28-code-caves.md) (notes/23's first estimate was ≈ 37 KB).

## 2. The ghost function ID: `0x3d1`

fenykl uses `0x3BF` on the E-M10 II: an ID that every button rule allows wherever it allows Preview, but
that has no store list entry, no label and no dispatch, so a button holding it does nothing. **`0x3BF` does
not occur in our tables.** Our equivalent is **`0x3d1`**:

- **Pair rule tables** `0x6035fd70..0x603623b4`: 2,449 `{u16 from, u16 to}` pairs (per-mode remaps of a
  button's function). Exactly one ID there is in no button's value list: `0x3d1`. It appears as `from` 79
  times like every listed ID; as `to` it maps to itself 63 times and to Off (`0x7d0`) 16 times, exactly
  like `0x6a` and `0x92f` (63 each). `0x6a` is **"Preview"** (its name label, lang `0x5`), so this is exactly
  fenykl's "listed wherever Preview is": the picker will offer it in the modes where it offers Preview.
- **Per-mode list tables** `0x60355594..0x6035c7xx` (runs of 29 / 21 IDs per mode): the same ID family.
- **No label:** no 12-byte label entry (§4) has id `0x3d1`.
- **Code:** 18 `mov 977,dN` (977 = `0x3d1`), at `0x605647ce`, `0x6091a9c4`, `0x60b484cf`, `0x60b4ac01`,
  `0x60cf4b07..0x60cf4e30`, `0x60d26d76..`, `0x60d3dc31..`, `0x60d53979..`. Their contexts are log or
  assert arguments (line numbers, message ids next to `0x600241ae` / `0x606c61c5` calls) and a `0x3d1`/`0x3d2`
  choice stored as a u16 at `0x60cf4b0a`, none compared with a button value. Treated as unrelated, but
  the camera must confirm that a button set to `0x3d1` does nothing in the stock firmware (fenykl's
  result for `0x3BF`: like Off, empty value cell).

## 3. Setting records and value lists

**Record table** from `0x603ad82c` (230 records in this run; later runs at `0x603adf98`, `0x603aea38`,
`0x603af834`), 20 bytes each, the same layout as fenykl's:
`{u16 id, u16 0x80, u32 vals, u32 xlat, u16 bytes, u16 width, u8 0, u8 kind}`; the button settings have
width 2 and kind 5; the picker lists `bytes / width` values from `vals`.

| setting | record | vals | entries |
|---|---|---|---|
| `0x2f` | `0x603adae8` | `0x603abd80` | 29 |
| `0x30` | `0x603adafc` | `0x603abdba` | 29 |
| `0x31` | `0x603adb10` | `0x603abdf4` | 29 |
| `0x36` | `0x603adb60` | `0x603abe8e` | 29 |
| `0x37` | `0x603adb74` | `0x603abec8` | 29 |
| `0x23d` | `0x603afab4` | `0x603aca04` | 29 |
| `0x23b` | `0x603afac8` | `0x603aca3e` | 29 |
| `0x23c` | `0x603afadc` | `0x603aca78` | 29 |
| `0x38` | `0x603adb4c` | `0x603abe52` | 30 |
| `0x33`, `0x35` (arrow keys) | `0x603adb24`, `0x603adb38` | `0x603abe2e`, `0x603abe40` | 9 |
| `0x9e` | `0x603aea10` | `0x603ac536` | width 1, 3 |

The 29-entry list (identical for the eight): `8c7 2c 6a 54 55 856 58 16 83f 8d8 8d9 8da 8db 3b1a 8cf 3b1c 22
2ac 8dc 1d9 25d 92a 92b 1b5 238 92f 306 1c5 7d0`, ending with **Off `0x7d0`** (name "Off", lang `0x5ae`). Other
names from the English strings: `0x8c7` "AEL/AFL", `0x2c` "@A021@REC", `0x6a` "Preview", `0x92f` "Level Disp",
`0x306` "S-OVF", `0x7d9` "AF Stop". L-Fn's 30 adds `0x7d9` (AF Stop)
first. The arrow keys' 9: `8cf 10 81b 92a 92b 1aa 930 3b1a 58`.

**Edit:** a 30-entry copy (29 + `0x3d1` after Off, as on fenykl) shared by the eight, a 31-entry copy for
`0x38`; each record's `vals` repointed and `bytes` raised (`0x3a` → `0x3c`; `0x3c` → `0x3e`). The arrow
keys are left alone. The records are in load 1 and may be read at boot (stored values checked against
the list), so put the copies in a load-1 cave, never in a later-loaded one.

**Settings map** `0x603c612c`: `{u16 property, u16 element}` per setting id (fenykl's `setting_map`):

| setting | property[element] |
|---|---|
| `0x2f` | `0xECC2[0]` |
| `0x30` | `0xECC2[1]` |
| `0x31` | `0xECC2[2]` |
| `0x23d` | `0xECC2[3]` |
| `0x23b` | `0xECC2[4]` |
| `0x23c` | `0xECC2[5]` |
| `0x33` | `0xECC2[7]` |
| `0x35` | `0xECC2[9]` |
| `0x36`, `0x37` | `0xECD2[0]`, `0xECD2[1]` |
| `0x38` | `0xECE2[0]` |
| `0x9e` | `0x98C1[0]` |

**Setting getter** `0x602d6bc4(d0 = setting id) → d0` (frame `[],4`, 2,128 callers): the simplest way for
our stub to read a button's function.

## 4. Labels and menu rows (sec4)

Label entries are 12 bytes: `{u32 id, u16 kind, u16 lang, u32 aux}`. Kind 4 = a language string id,
kind 3 = an image, kind 5 = inline ASCII at `aux` (fenykl: at most 32 characters; kind-5 entries exist in
our tables, e.g. `0x60f9d1d4`).

| table | address | entries | first / last |
|---|---|---|---|
| names | `0x60f995dc` | 37 | `{0x7d9, 4, 0x58d}` / `{0x306, 4, 0xa5d}` |
| icons | `0x60f99798` | 21 | `{0x8c7, 3, 0x6b8}` / `{0x306, 3, ...}` |
| help | `0x60f99894` | 37 | `{0x7d9, 4, 0x959}` / `{0x306, 4, 0xa59}` |
| footer | `0x60f99a50` | 6 | 8-byte descriptors `{u16 kind, u16 lang, u32 aux}`, lang `0xc0`, `0xc5` |

The 37 IDs cover the button lists and the arrow-key functions (`0x10`, `0x81b`, `0x1aa`, `0x930`, `0x6`,
`0x9`, `0x11d`).

**Key records** (28 bytes, `0x60f99a80 + 0x1c × k`, k = 0..14, right after the footer descriptors):
`{u16 key, u16 names count, u16 icons count, u16 help count, u32 ptr, names*, icons*, help*, footer*}`.
All fifteen hold keys 0..14 (in the order 0, 1, 6, 7, 8, 9, 2, 0xa, 0xb, 0xc, 3, 4, 0xd, 0xe, 5), counts
`0x25` / `0x15` / `0x25` and the same four table pointers. **Confirmed (static):** `0x60ce4b22` finds the
record by key (`add 0x60f99a80`, 15 records of 28 B, `cmp 15`) and keeps it at selector `+0x56c`;
`0x60ce4c4d` then calls the label lookup `0x60c76225` three times with (names `+12`, count `+2`),
(icons `+16`, count `+4`) and (help `+20`, count `+6`). So the u16s are the label counts, and the edit is
names*/help* to the copies and `+2`/`+6` to `0x26`. (An earlier reading started the records at
`0x60f99a8c` and found a "15th record" without counts: that was a misalignment.)

**Row records** (Custom menu B › Button Function), 36 bytes:
`{u32 setting, u16 kind 4, u16 title lang, u32 aux, u32 cells*, u32 count, ...}`:

| row | setting | title lang |
|---|---|---|
| `0x60f92ad4` | `0x2f` | `0x4c8` |
| `0x60f92af8` | `0x31` | `0x17c` |
| `0x60f92b1c` | `0x30` | `0x17b` |
| `0x60f92b40` | `0x23b` | `0xa2f` |
| `0x60f92b64` | `0x23c` | `0xa30` |
| `0x60f92b88` | `0x23d` | `0xa2e` |
| `0x60f92bac` | `0x35` | `0x17d` |
| `0x60f92bd0` | `0x33` | `0x17e` |
| (`0x60f92bf4`) | (`0x9e`: own 3-cell table) | |
| `0x60f92c18` | `0x36` | `0x5b9` |
| `0x60f92c3c` | `0x37` | `0x5ba` |
| `0x60f92c60` | `0x38` | `0x58a` |

All eleven point at the cell table **`0x60f904a0`** with count **`0x28`** (40). It has 40 function cells
(`0x7d9` .. `0x306`, also `0x922`, `0x928`, `0x920`), followed by other data.

**Edits:** names and help copies with `{0x3d1, kind 5, 0, aux → "text"}` appended (38 entries each;
counts `0x26` once confirmed); icons unchanged (the picker's icon cell stays empty, as on fenykl); a
41-entry cell copy, the eleven rows repointed with count `0x29`. Texts: name "Screenshot", help
"(Caduceus) Save the screen" (≤ 32 characters each).

**Row titles and the string table.** UI strings are UTF-16 in block 1 (`01_0101_41760020`), stored one
after another in id order: in the English run, ids 310 "Vivid", 311 "Natural", 1270 "Color Creator" and 2323
"@A07D@Color Creator" all land where expected. Every button row's title is `@Axxx@Function`, where `@Axxx@`
is the button's icon glyph: `0x4c8` `@A061@` (fenykl: Fn1), `0x17c` `@A059@`, `0x17b` `@A021@`, `0xa2f` `@A093@`,
`0xa30` `@A094@`, `0xa2e` `@A089@`, `0x17d` `@A03F@`, `0x17e` `@A00D@`, `0x5b9` `@A063@`, `0x5ba` `@A064@`,
`0x58a` `@A062@`. Other ids seen: `0x58d` "AF Stop", `0x6db` "AEL/AFL".

**Ruled out:** two `{u32 id, u32 code}` tables of 105 entries at `0x60f66308` and `0x60f68904` map button
settings and function IDs to small codes for another UI (no references found); they are not the press
dispatch.

## 5. The press

**Key events.** Keys are posted as appevents `0x0200xxxx` (press) / `0x0201xxxx` (release) /
`0x0202xxxx` (values) by `key_appevent_queue` `0x6018957c` through the post entry `0x600424c8`. The
half-press is `0x02000100` (key `0x100`), the event our loader already catches.

**Key ↔ setting.** `0x60824635` reads each button's setting with `0x602d6bc4` and returns the key event of
the one holding function `0x2c` ("REC": which button starts movie recording), which pairs them:

| setting | key event | button |
|---|---|---|
| `0x2f` | `0x0200000b` | Fn1 |
| `0x31` | `0x02001209` | Fn2 (`0x243` instead in one mode, from `0x606c742a` bit 0) |
| `0x30` | `0x0200120a` | REC (`0x211` instead in that mode) |
| `0x23b` | `0x02001224` | row 4 (fenykl: Fn3) |
| `0x23c` | `0x02001225` | row 5 |
| `0x23d` | `0x02001227` | row 6 |
| `0x36` | `0x02002004` | likely battery-grip B-Fn1 |
| `0x37` | `0x02002005` | likely battery-grip B-Fn2 |
| `0x38` | `0x02002202` | L-Fn |

The key codes match fenykl's E-M10 II ones where they overlap; they occur 20–24 times each in our code,
mostly in the `0x608…` sequence code.

**Hook: the existing one.** Our loader hook replaces `call appevent::Wait_Event` at `0x606cd4a8` in the
HLS_EVENT task (notes/04); the stub sees each fetched event in `d0`. Added test: `d0 & 0xffff0000 ==
0x02000000` and the low half one of the nine key codes → `0x602d6bc4(setting) == 0x3d1` → screenshot,
then continue exactly as now (the firmware still gets the press and does nothing for `0x3d1`). The
`0x243`/`0x211` mode variants need checking: in that mode the REC/Fn2 press may follow those settings.

## 6. Writing the screenshot

**Proven pieces (camera, 2026-12-06, notes/25 G):** live-view frames at `0xbe47d3c0`, `0xbe871bc0` and (on
the Color Creator screen) `0xbec663c0`, YCbCr 4:2:2 `Y0 Cb Y1 Cr`, 3,840 B rows, 720 × 480 on the LCD;
OSD planes at `0xbfcec800..` (896-byte rows, 800 × 600 canvas, two buffers each), palettes at
`0x618c5600` (+`0x135` plane 2 ×256, +`0x535` plane 1 ×32, +`0x5b5` plane 0 ×32, `{R, G, B, alpha 0..31}`),
GPI state `0x615e8500` (+`0x5c` front buffer, +`0x78` hide mask). `osd_screenshot.py` composes these
correctly (live view and OSD line up).

**Option A, raw dumps:** call the U_SHELL `memdump` handler `0x6058a26a` (`d0 = argc`, `a0 = argv`:
`{"memdump", NAME, ADR hex, LEN dec}`; frame `[d2,a2,a3],44`) once per file, argv built on the stack.
About 100 B of code, but 16 files / ≈ 9 MB per shot and a PC step to view them.

**Option B, BMP (chosen, built):** the camera writes a finished 24-bit BMP.
[`cc_profiles/shot_bmp.s`](../cc_profiles/shot_bmp.s), 1,260 B of code and tables, entry
`call shot_bmp,[d2,d3,a2,a3],0x40` → `d0` = 0 written, 1–6 the failing step (1/2 buffer, 3 `SHOT9999` taken,
4 `fopen`, 5 header write, 6 strip write; the file is closed and both buffers freed on every path).
- Calls: `fileif_fopen` `0x6058c531`, `fileif_fwrite` **`0x6058c5b7`** (notes/08; same convention as
  `fread` `0x6058c6c3`: `a0` buf, `d0` size, `d1` count, `a1` fp, `[d2,d3,a2,a3],0x18`), `fileif_fclose`
  `0x6058c53a`, `fileif_fsize` `0x6058ce3b` (to skip existing names), `scheap_phyalloc` `0x60023452` /
  `scheap_phyfree` `0x60023491` for the strip buffer.
- Image: 720 × 480 (the LCD's own size), 54-byte header, 480 rows of 2,160 B written bottom-up in
  strips of 16 rows (34,560 B), 1,036,854 B per file, `SHOT0000.BMP` onward.
- Pixel: live view from frame A, integer BT.601 to RGB; the three OSD planes sampled at
  `(x × 10/9, y × 5/4)` from the front buffer, palette lookup, alpha blend in the order 1, 2, 0 (hidden
  planes skipped).
- Cost: ≈ 600–900 B of code, ≈ 21 M instructions plus a 1 MB write: well under 2 s.
- Why BMP: every PC and phone opens it. fenykl's PPM does not open in Windows Photos; PNG needs CRC-32,
  Adler-32 and stored deflate blocks for no gain; JPEG would need the camera's encoder.
- Two buffers from `scheap_phyalloc` (it serves at most 16,384 B): the 12,960-B strip (6 rows) and a
  2,048-B context (palettes converted to RGBA once, then the three plane row pointers). ÷255 is
  `(t + 1 + (t >> 8)) >> 8`, exact for every blend value. Name probe: `fileif_fsize` on `C:\SHOTnnnn.BMP`,
  an odometer on the four digits.
- **Verified (om-emu, [`verify_shot_bmp.mjs`](../cc_profiles/verify_shot_bmp.mjs), 12/12):** run as the firmware
  will call it, over the real colour-wheel capture (`firmware/lv_test_20261206/s5`: live view, all three OSD
  planes with the translucent name bar and plane 0's out-of-palette block), with the allocator and file
  calls simulated. The BMP is byte-identical to a separate reference implementation; header + 80 strips;
  `SHOT0011` after `0000..0010` (digit carry); every failure path closes and frees; live view, palettes,
  GPI state and all six OSD buffers unchanged; registers and `sp` restored. 36.9 M instructions per shot.
  Built by [`build_shot.sh`](../cc_profiles/build_shot.sh) at a test address with
  [`shot_bmp_test.s`](../cc_profiles/shot_bmp_test.s) as the entry.

## 6a. RAM test 1: Fn2 set to Off takes a screenshot — PASS on function, too slow (2026-12-06)

Proves open points 3 and 4 together, needs no menu edits and changes nothing the user can reach: Fn2 set
to **Off** does nothing in the stock firmware, so the test uses that state as its trigger.

- **Cave:** the `mvr extif` debug-shell help text `0x6064a676` (1,429 B, sec2; the largest usable one in [notes/28](28-code-caves.md)), printed only at its start
  (one reference, a print call); the one 32-bit value inside its range is at the unaligned data offset
  `0x60d70292`, a coincidence. Kept as `"mvr\n"`, code from `0x6064a680` (≈ 1,419 B free; shot_bmp + stub ≈
  1,330 B). sec2 is loaded before sec3, which holds the HLS task's own code, so the cave is present whenever
  the hook runs.
- **Stub `shot_try`** (after `hls_hook`'s half-press logic): `hls_exit` (`0x603f8158`, now `jmp HLS_RESUME`)
  → `jmp shot_try`. If `d0 == 0x02001209` (Fn2 press) and `0x602d6bc4(0x31) == 0x7d0` (Off): keep `d0` in a
  local, `call shot_bmp,[d2,d3,a2,a3],0x40`, restore `d0`. Then `jmp HLS_RESUME` (`0x606cd4af`, which needs
  `d0` and `a2`; both kept).
- **Staging:** delta from the flashed L6g image with `make_ram_test_files.py --delta-base L6g
  --delta-target <L6g + cave + stub> --enable-last 0x603f8158` (the `hls_exit` block last).
- **Camera:** set Fn2 to Off, half-press once (loads the looks as usual), press Fn2 in live view and on
  the colour wheel; expect `SHOT0000.BMP`, `SHOT0001.BMP` on the card, under ≈ 2 s each, and the camera
  responsive afterwards. Fn2 on any other function must behave as stock.
- **Chain:** in L6g `hls_exit` is `jmp 0x605f63d0` (`ap_post`, the one-shot pool switch, which then goes to
  `HLS_RESUME`), so `shot_try` ends with `jmp 0x605f63d0` and the pool switch stays in the chain.
- **Built:** [`shot_try.s`](../cc_profiles/shot_try.s) + `shot_bmp.s` linked at `0x6064a680` by
  [`build_shot.sh`](../cc_profiles/build_shot.sh): 1,308 B, ending `0x6064ab9c` (the string's NUL is at
  `0x6064ac0b`). [`make_shot_ram_test.py`](../cc_profiles/make_shot_ram_test.py) makes the target image from
  L6g (sha256 `e2e381070acb36e8…`), asserting the stock string, the single reference to its start, L6g's
  `hls_exit` bytes `dc 78 e2 1f 00`, and that only those two places change (1,309 B): target `1627f6f2801c2b12…`.
- **Emulator (`verify_shot_bmp.mjs --cave`, 16/16):** the cave build gives the same byte-identical BMP with the
  firmware region mapped read-only; `shot_try` reads setting `0x31` once and calls `shot_bmp` once for a Fn2
  press with Fn2 = Off, not for Fn2 = AEL/AFL, and not for the half-press, release, Fn1, REC, Fn2 release or
  value events; on every path `d0`, `a2`, `d2`, `d3`, `a3` and `sp` reach `ap_post` unchanged.
- **Staged** by `make_ram_test_files.py --delta-base <L6g> --delta-target ram_test1.bin --enable-last 0x603f8158`
  into `cc_profiles/build/sd_ram_test_shot/`: 4 blocks of 512 B (Q1–Q3 the cave, Q4 the `hls_exit` block,
  loaded last), each with its expected before-image V1–V4.

**Session (one U_SHELL connection, all commands ≤ 30 characters):**

```
file memdump D1 6064a600 512      (each must equal V1..V4: L6g as flashed)
file memdump D2 6064a800 512
file memdump D3 6064aa00 512
file memdump D4 603f8000 512
file memload Q1 a064a600 512      (the cave first)
file memload Q2 a064a800 512
file memload Q3 a064aa00 512
file memload Q4 a03f8000 512      (hls_exit last: enables shot_try)
```

Then on the camera, with Fn2 set to **Off** (Custom menu B › Button Function): half-press once (looks load
as usual), press Fn2 in live view, again on the colour wheel, and once with Fn2 set to another function
(must behave as stock). Expect `SHOT0000.BMP`, `SHOT0001.BMP` in the card root. Power off ends the test.

### Result (camera, 2026-12-06)

- Session 1: `Q1` loaded, `Q2` got no status in five tries (the card answered "busy", `0x0e00`, often), the client
  aborted; `hls_exit` untouched, so nothing was enabled. Session 2 after a power cycle, with `ushell.py --wait 8
  --idle 2.0`: D1–D4 equal V1–V4 (L6g as flashed), all four loads `0x0000` (`Q4` after one retry).
- **Function: PASS.** Fn2 (Off) in live view saved `SHOT0000.BMP`; in all **12 files** (`SHOT0000`..`SHOT0011`), each
  1,036,854 B, a valid 720 × 480 BMP showing the screen: live view under the shooting display with grid and AF
  frame (`0000`, `0010`), and the menu's background with the shooting info (`0011`). The camera recovered by
  itself every time; Fn2 on another function was not reported as changed.
- **Speed: about 5 s per shot** (user: "maybe 5 or 10 s"; the files' card times close 4–6 s apart). The buttons
  stay dead meanwhile: the routine runs in the HLS task, which handles the buttons.
- **Queued presses:** presses made while a shot runs are queued, and each queued Fn2 press takes another shot
  afterwards (`0000`..`0009` closed every 4–6 s): 12 files and about a minute of dead buttons.
- Known look issues: OSD text scaled 800 → 720 by nearest pixel reads rough (e.g. "S-IS AUTO"); plane 0's
  out-of-palette block shows as a magenta square at top left (as in the PC decoder).

### Next: shot v2 (speed, queued presses)

- **Memory traffic (main cost):** every pixel does byte loads from uncached memory (live view 2 B, three OSD
  planes 1 B each, the RGBA table entry in the uncached context buffer), three uncached byte stores to the
  strip, and R G B through the stack. v2: one 32-bit load per live-view pair (`Y0 Cb Y1 Cr`), a one-word
  cache per OSD plane (a word serves ~4.4 output pixels), the three RGBA tables on the stack (cached, 1,280 B:
  the HLS task's stack is 16,360 B, created at `0x606cd136`), and four pixels packed into three word stores.
  Expected: several times fewer uncached accesses.
- **Queued presses:** take a shot only if Fn2 is still held when its press event is handled. A real press is
  handled within milliseconds; a queued one comes seconds later, after release. Key state: `0x60188537`
  (`[d2,d3,a2],24`, 115 callers, d0 = key code; fenykl's `ui_key_get_state`: 0 = active), to confirm.
- **Look:** consider 800 × 600 output (the OSD's own grid, live view scaled up as in `osd_screenshot.py`), and
  plane 0's palette size.
- **Session robustness:** run memloads with `--wait 8 --idle 2.0` (status lines can arrive late when the card is
  busy).
- **v2 built (2026-12-06):** `shot_bmp` is now a wrapper that reserves 5,864 B of stack (RGBA tables, three
  800-B OSD row copies, a 2,160-B output row) and calls the core; one heap buffer (the strip) instead of two.
  Live view one word per pixel pair; each OSD row copied with 200 word loads; the row copied to the strip as
  540 words: about 1,500 uncached accesses per row instead of 7,000–8,000. Alpha table 32 entries (a5 > 31
  clamps to 31, same values). `shot_try` checks `0x60188537(0x1209) == 0` (Fn2 still held) before a shot.
  Cave build 1,392 B (27 B spare). Emulator: 11/11 and `--cave` 17/17, BMP still byte-identical; a queued
  press (key released) takes no shot. Staged in `cc_profiles/build/sd_ram_test_shot` (target `37b53bc9e6e29eed…`).

## 6b. RAM test 2: a "Screenshot" Button Function — PASS (2026-12-06)

- **Picker:** name and help table copies (38 entries, `{0x3d1, kind 5, 0, text}` appended: "Screenshot",
  "(Caduceus) Save the screen") in the reclaimed `mvr trace` (`0x6064a2c0`) and `mvr` (`0x6064afa8`) help texts;
  the 15 key records repointed with the name and help counts `0x25` → `0x26` (confirmed readers, §4).
- **Lists:** a 30-entry copy (29 + `0x3d1` after Off) for the eight buttons and a 31-entry one for L-Fn
  (`0x6064a488`, `0x6064a4c4`); the 9 records repointed, bytes + 2. For a flash build these lists belong in a
  sec0/sec1 cave (records are read at boot); a RAM test loads after boot.
- **Row value cells not changed** (no cave left for the 41-entry copy): the Custom menu row of a button on
  Screenshot shows an empty value, as fenykl saw for a missing cell.
- **Press:** `shot_try` (124 B, `mvr frame` `0x6064a5d8`) maps the 9 key codes to their settings
  (`0x60824635`'s pairing), takes a shot when the setting is `0x3d1` and the key is still held; `shot_bmp` v2
  alone at `0x6064a680` (1,332 B). Off no longer triggers anything.
- Emulator `--cave` 15/15 (BMP byte-identical; every button on Screenshot and held: one shot with the right
  setting and key read; Off, another function, a released press, unknown keys and non-press events: none).
  A first build used `movhu (a0),a1`, an AM33 extended form (`f9 4a 98`) the emulator ran wrongly; replaced, and
  all builds are checked for `f9`/`fb` forms (none).
- Image `make_shot_ram_test.py` (2,681 B changed, all asserted) → `sd_ram_test_shot2`: 12 blocks, `hls_exit`
  last; commands in `session_cmds.txt` (D1–D12 before-images, then Q1–Q12). Do not open the menus during the
  loads (records briefly point at lists not yet loaded).

**Result (camera, 2026-12-06):** 24/24 commands `0x0000` (retries while the card was busy); D1–D12 = L6g as
flashed. "Screenshot" appears in the Button Function picker after Off with its help line; the button's row shows
an empty value (as built). A press takes **about 1 s at most** (v1: 5–10 s); presses during a shot no longer queue
shots (3 files `SHOT0012`–`0014`, no burst). Screenshots work on the shooting screen and in **playback** (INFO
screen with histograms, `0014`). **Menus are not captured:** pressed in a menu, the file shows the menu-style
background with the old shooting OSD (`0012`), so the menu is drawn into buffers we do not read (our OSD and
live-view addresses are fixed). fenykl reads the buffers each layer is showing (display-driver copies,
`osd_shadow`, and the GUI's plane record; in the menu the live view is img2). Ours: the driver initialises
`0xa1c1ab60/64/68` and `0xa1c1ab70/74/78` (7 uses each) next to the img1–img3 copies `0xa1c1ab50/54/58`, and
`VRAM_INFO` (`0x618c5600 + 0xa4`, `pData`/plane/size per slot) lists the OSD buffers. Next: a `--capture` with a
menu open (it dumps `J`, `K` = `0xa1c1ab00`, and `P` with `VRAM_INFO`) to see which buffers the menu uses, then
shot v3 reading the shown buffers instead of fixed ones.

**Shown buffers (camera, 2026-12-06, two captures: live view, then a menu just opened).** The GPI byte
`0x615e8500 + 0x5c` is the buffer being **drawn**; the driver copies at **`0xa1c1ab70/74/78`** hold the buffer
**shown** for OSD planes 2/1/0 (live view: GPI 1, driver buffer 0 of each; menu: GPI 0, driver buffer 1). The layer
copy `0xa1c1cd08` is `0x27` in live view (img1) and `0x37` in the menu (img2 on, at `0xbe47d3c0`: the menu's
background); img1 at `0xa1c1ab50` was frame B `0xbe871bc0`. `SHOT0012` used the drawn buffer: wrong OSD.
**Shot v3:** OSD planes from the driver words (GPI hide mask kept), live view from img2 when the layer word enables
it, else img1 (frame A if both are 0). 1,328 B. Emulator `--cave` 15/15 on both captures (the menu one renders the
whole Custom Menu B with its help pop-up). `osd_screenshot.py --capture` now dumps `J K P S` first with many
retries. Restaged `sd_ram_test_shot2` (12 blocks, same addresses).

**Shot v3 on the camera (2026-12-06): PASS.** 24/24 commands `0x0000`; D1–D12 = L6g as flashed. `SHOT0015`–`0018`,
each complete: live view with histogram; Custom Menu B with its help pop-up over the gears background (twice); the
Super Control Panel ("Classic Neg", our look name) over live view. Menus now come out as on screen. Left: plane 0's
out-of-palette pixels (magenta marks at top left), the button row's empty value cell, the colour-wheel ring (img3?).

**Plane 0 palette (2026-12-06):** the magenta marks were the battery and Wi-Fi icons, drawn with plane 0
indices 32–36. Plane 0 has **64 entries**: 0–31 at `+0x5b5` (index 31 clear) and 32–63 right after them at
`+0x635`, whose fourth byte is 0 but which are shown opaque. `osd_screenshot.py`, `shot_bmp.s` (TAB0 64 entries,
context 5,984 B, cave 1,372 B) and the emulator reference fixed; `--cave` 15/15 on both captures; the icons render.

**Palette fix on the camera (2026-12-06): PASS.** 24/24, D1–D12 = L6g. `SHOT0019`–`0026`: battery and Wi-Fi icons
correct in every shot; live view, menu, playback INFO, Super Control Panel and Live Control (look name) correct. The
two colour-wheel shots had a striped picture area: there img2 is on but holds the wheel's own image in another
format. Fixed: img2 is used only when it points at one of the three live-view frames (`0xbe47d3c0`, `0xbe871bc0`,
`0xbec663c0`), else img1 (the wheel screen gets live view again, without the ring). Cave 1,396 B; `--cave` 15/15 on
both captures and on a copy with img2 at a non-frame address (img1 used).

**Wheel-screen fix on the camera (2026-12-06): PASS.** 24/24, D1–D12 = L6g. `SHOT0027`–`0031`: menu (gears
background), live view, the colour-wheel screen ("06: Reala Ace", labels, clean live view; the ring itself is still
parked), Super Control Panel ("Reala Ace"), playback INFO; icons correct throughout. Screenshots are complete for
every screen tried except the wheel's ring.

**Shot v4 (built, not yet run on the camera; RAM test 3).**
- **Colour wheel ring = img2 overlay (camera, 2026-12-06).** On the wheel screen the layer word is `0x37` and img2 is
  `0xba3481c0` (same after a power cycle), not a live-view frame. Its buffer (2 MB dumped): rows 1,024 B apart, a
  **256 × 256 image, 4 bytes per pixel in the order A B G R** (the colours match the wheel only in that order: yellow
  top, red right, green left, blue bottom), a second copy further down. `shot_img2.s` (in the reclaimed `mvr dump`
  help text `0x6064ad54`, with the BMP header and alpha table moved there): when img2 is on and not a live-view
  frame, read the display window registers once per shot (img2 `0x9c0000b0/b4/b8`, img1 `0x9c0000a4/a8`, stride
  `0x9c000054`; plain loads, as the firmware does) and blend img2 over the live view, under the OSD. The origin it
  used goes into the BMP header's reserved words (bytes 6–9) so the camera test shows it.
- **OSD 1:1 (user, from the shots):** the OSD looked smaller than the live view. All drawn OSD pixels lie inside
  720 × 480 (live-view capture: plane 2 x 4–710 y 8–470, plane 1 46–673 / 3–476, plane 0 8–492 / 11–407): on the
  LCD the OSD is **720 × 480 at 1:1** with the live view (fenykl's note), not an 800 × 600 canvas. `shot_bmp`, the
  reference and `osd_screenshot.py` now sample it 1:1; the text is sharp and the layout matches the screen.
- Emulator `--cave` 15/15 on the wheel, live-view and menu captures (wheel: ring composited between "Color" and
  "Vivid" with simulated window registers). Image 13 blocks (`mvr dump` block added), `hls_exit` last.

**Correction: planes 0 and 1 use the low 5 bits of the index (user, 2026-12-06).** On the screen the Wi-Fi icon is
green and the battery red, without the white outline we drew. Both icons use indices 32 (background), 33 (outline),
35 (battery) and 36 (Wi-Fi); with `index & 31` they are plane 0's own entries 0 (transparent), 1 (black), 3 (`ff6900`)
and 4 (`00ff00`): exactly what the camera shows. The "64 entries at `+0x635`" reading above was wrong (those bytes only
look alike). `shot_bmp` (1,272 B), the reference and `osd_screenshot.py` mask instead; 15/15 on the three captures.

**RAM test 3 on the camera (2026-12-06): PASS.** 26/26 commands `0x0000`; D1–D13 = L6g as flashed. `SHOT0032`–`0038`,
all complete and, per the user, as on the screen: Custom Menu B (with and without its help pop-up), live view with the
level gauge, **the Color Creator wheel with its ring** ("04: Classic Neg"; the header's img2 origin **(432, 112)** from
the real window registers, ring between "Color" and "Vivid"), playback INFO, the Erase Selected dialog, the Super Control
Panel; Wi-Fi green and battery red throughout; OSD 1:1 with the live view. Every screen tried is now captured
correctly. Still open: the button row's empty value cell (copy of the 41-entry cell table needs a cave), and a flash step.

**RAM test 4 (built): the button row shows "Screenshot".** A 41-entry copy of the row value cells (`0x60f904a0`, 40
entries + `{0x3d1, kind 5, "Screenshot"}`) in the reclaimed U_SHELL `file` help text `0x6065703f` (965 B, kept as
`"file
"`: `file help` prints less, `file memdump`/`memload` are separate code), at `0x60657048`; the 11 button rows
(`0x60f92ad4 + 0x24·k`, the `0x9e` row skipped) repointed with count `0x28` → `0x29`. The builder now starts each cave
after its own prefix and NUL (a 6-byte prefix had overlapped the data). Shot code unchanged. 17 blocks, `hls_exit` last.

## 7. Things learned on the way

- U_SHELL cannot print memory: the system shell's `mdump4` / `mem_get*` (help text `0x6009f288`, group
  handler `0x600706b1`) is a different shell; U_SHELL answers "unknown Command.". `file cat` prints with
  `%s` (`0x60589f80`), so binary stops at the first NUL.
- `0xa1c1cd14` is not the live-view address: it holds an address only while an update is pending
  (`0x6030245f` writes the img1 register directly). `0xa1c1cd08` = `0x27` in live view is the layer-enable
  copy.
- `ushell.py` now refuses `mem_put*` and any memory read of the display controller's registers
  (`0x9c000000..`, `0xdc000000..`).

## 8. Open points and test plan

1. **Names of rows 4–6 and `0x36`/`0x37`:** read *Custom menu B › Button Function* on the camera (rows in
   the order of §4).
2. ~~Key-record counts~~: **confirmed** (§4, `0x60ce4c4d` → `0x60c76225` with the counts at `+2`/`+4`/`+6`).
3. **Presses reach the hook** and 4. **card writes from the HLS task:** RAM test 1 (§6a).
5. **Menu tables:** a RAM test of the edits (memload of the edited records), then check that the picker
   lists "Screenshot" after Off on each button, the row shows it, and the stock firmware's handling of
   `0x3d1` really is "do nothing".
6. **EVF** (1024 × 768 frames, so the routine must know the output) and which live-view frame is on
   screen: later; frame A is fine for a first version.
7. **Restore note:** after flashing back to stock, a button left on Screenshot does nothing and shows an
   empty name until another function is chosen (fenykl, camera); say so in the README.

**Flash step L6h (2026-12-06).** The two value lists moved from the `mvr trace` cave (sec2) to two sec1 caves,
the reclaimed `api init prm level…` (`0x603b9ae9`, 31-entry list at `0x603b9af0`) and `api dbglvl func level…`
(`0x603b9bf9`, 30-entry list at `0x603b9c00`), both kept as `"api\n"`: the setting records they serve are in sec1
and may be read at boot. `flash_ladder.py` step **L6h** = the flashed L6g block 0 + `make_shot_ram_test.py`'s edits
(3,532 B). New checks: base sha = flashed L6g; every replaced image pointer (50: 9 records, 30 key-record fields,
11 rows) leads to the same or an earlier-loaded section; `hls_exit` → `shot_try` (load 3) no later than
`hls_hook` (load 4); the 8 caves in the reclaim audit (three unaligned look-alikes checked by hand and listed);
shot ELFs in the store audit; om-emu `--cave` 15/15. Not cleared until the RAM test of this exact image passes and
is pinned as `build/ram_tested/shot_L6h.decoded.bin`. Staged as `sd_ram_test_shot_flash` (19 blocks, `hls_exit` last).

**L6h RAM test on the camera (2026-12-06): PASS.** 38/38 commands `0x0000`; D1–D19 = L6g as flashed. `SHOT0039`–`0042`:
live view, Custom Menu B › Button Function with the ◉ row reading **Screenshot**, the Super Control Panel ("Velvia"),
the Color Creator wheel with its ring. The image is pinned as `build/ram_tested/shot_L6h.decoded.bin` (sha in
`flash_ladder.py`); L6h can now clear the ladder.

**L6h flashed (2026-12-06): PASS** (user: "Flashed, works"). The user recipe is `patch/L6h.json`: the five stock table
copies (picker names and help, row value cells, the two value lists; 1,482 B) are `stock_copies` instructions applied
by `em5ii_patch.py` from the user's own E-M5 II file, so the recipe holds only this project's bytes (325 edits,
7,758 B). `make_patch.py` rebuilds the flashed update file byte for byte from it.
