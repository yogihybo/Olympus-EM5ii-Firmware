# 45 — Preset MF: where it lives in newer bodies, and what E118 has to build on

Date: 2026-12-18. Static reading plus om-emu screenshots: nothing built, nothing run on the camera. Asked for in issue #4 (clarence-35,
"Preset MF distance"); the user wants it as a focus mode picked in the Super Control Panel.

Addresses are run-time CPU addresses of each body's block 0 (the om-emu image, `0x50000000 + offset`). Setting ids
are each body's own store ids (they differ between bodies). Sources: om-emu `unpacked/` blocks 0 and 1, E130's block 2
decoded from `om-emu/fw/old/OLY_E_130_1200_0000_0000.BIN`, E118's block 2 `em5ii_4.1/02_0106_43160020.decoded.bin`,
E143's from `om-emu/fw/OLY_E_143_1900_0000_0000.BIN`. No firmware was downloaded for this.

## 1. Which bodies have it

| Body | Firmware | Preset MF |
|---|---|---|
| E-M5 II (E118) | 4.1 | no |
| PEN-F (E122) | 3.1 | no |
| E-M10 III (E130) | 1.2 | in the firmware but switched off (no AF mode, no menu row; §1) |
| E-P7 (E142) | 1.1 | same UI text as E130; not shown in om-emu with the stand-in lens |
| OM-1 (E143) | 1.9 | yes, shown in om-emu (§1), with debug names (`CTRL_FOCUS_MODE_TYPE_PREMF`, `fcs_limit_preset_mf_drive_exec`, "PreMF Drive") |
| OM-5 (E144) | 1.2 | yes ("PreMF Drive") |

E130's UI text (block 1, UTF-16): "Preset MF", "Preset MF distance" / "Sets distance for preset MF. Distance is
approximate.", and a button function "Changes to Preset MF mode.".

**Seen in om-emu (2026-12-18, stand-in 12-40 on E130 and E142, native lens on E143):**

- **E130 (E-M10 III):** the AF mode list is S-AF, C-AF, MF, S-AF+MF, C-AF+TR; no Preset MF, and no "Preset MF
  distance" row on Custom page A. Still none after attaching the lens by hand (om-emu does not place E130's attach
  word, `0xa2b2f408`, so S-LENS's lens is not seen; written through the debug API, the screen then read F2.8) and
  setting `MODE_FIXED_FOCUS_ENABLED_LENS` 1271 to 1 through its setter `0x50c2772d` (the lens-attach handler at
  `0x50c2b7d1` sets it from the lens object's vtable +848 answer). Reported elsewhere (the user, a web search): Olympus
  left Preset MF out of the E-M10 III. The code and UI text are in the firmware; the feature is switched off.
- **E142 (E-P7):** the same five modes, with the stand-in lens seen (F5.6). The lens capability check (the E130
  pattern) is the likely gate; not followed further.
- **E143 (OM-1):** **PreMF** is the fifth of six AF modes (S-AF, C-AF, MF, C-AF+TR, PreMF, starry AF), with a
  "Settings INFO" hint (`build/om1-premf-afmode.png`). INFO opens "Preset MF distance", GUI state `0x0205`
  `SS_REC/ID_ST_DISTANCE_SETTING` (`build/om1-premf-distance.png`): a focus mark in the middle, "[shutter]/MF to
  update distance", the distance on the right (999.9 m = infinity here), MENU to cancel, OK to set. The rear dial did
  not change the value; the distance is taken by focusing (half-press) or by the MF ring. In om-emu neither moves the
  lens, so the value stayed at 999.9 m. E130 and E142 have the same state, `0x205`, and message
  `EVT_UPDATE_FIXED_FOCUS_DIST` (`0xf81e`).

**Donor: E130 for reading, E143 for behaviour.** E130 is the closest body (om-emu ports E118 through E122 to E130),
already on disk, and its block 0 keeps many debug names, but its feature is off. E143 runs it and keeps the clearest
names (`CTRL_FOCUS_MODE_TYPE_PREMF`, "PreMF Drive"). For E118 the OM-1's flow is the model: PreMF as an AF mode, INFO
for the distance screen, set by focusing.

## 2. Internally it is "fixed focus"

E130's setting names (block 2, 52-byte records; index = id):

| id | name | role (I unless noted) |
|---|---|---|
| 1303 / 1304 | `MODE_FIXED_FOCUS_STILL` / `_MOVIE` | Preset MF on/off, beside the focus mode |
| 1272 | `MODE_FIXED_FOCUS_DISTANCE` | the preset distance |
| 1271 | `MODE_FIXED_FOCUS_ENABLED_LENS` | lens allowlist |
| 1273 | `MODE_FOCUS_LIMIT_DISTANCE_UNIT` | m / ft (shared with the focus limiter) |
| 1274, 1628 | `MODE_FIXED_FOCUS_STATE_FLAG`, `_STATE_ORIGINALLY` | state kept across mode changes |
| 1302, 1305..1307 | `MODE_FIXED_FOCUS`, `_AF_CHANGE_STILL/_MOVIE`, `_AF_HOME` | button-function (AF change / AF home) variants |

E143 has the same family (ids 1262..1296, 1835, 2128..2162), so "fixed focus" is Olympus's name for Preset MF across
bodies.

**E118 has the same shape for S-AF+MF.** E118's `MODE_FOCUS_STILL` (290) holds only `0 SAF, 1 MF, 2 CAF` (its block 2
value names), and S-AF+MF is a separate on/off, `MODE_SAF_MF_STILL` (1019; `_MOVIE` 1020, `_AF_CHANGE_*` 538 / 541,
`MODE_AF_MF_STATE_FLAG` 1016). Preset MF on E130 is the same pattern: an on/off flag over MF. So E118 already has a
working template for "a focus mode that is a flag on top of another", in its settings, SCP and rule table. No
`MODE_FIXED_FOCUS*` setting exists on E118.

## 3. E130's code, by its debug names

- **Drive: the focus-limit module.** `fcs_focus_limit_init`, `_calc_ff` (fixed focus, I), `_calc_fl`,
  `_calc_dof_pulse`, `_drive_post`, `_drive_exec`, `_drive_wait`, `_drive_cancel`, `_get_info`, `_info_clear`
  (strings at `0x506a02ac..0x506a0579`). The same module serves the AF limiter (`MODE_FOCUS_LIMIT*` 1147..1156).
- **Distance setting UI.** `SettingController::start/end/isFixedFocusSetting`, refused while a take is running, during
  rec view, on SCN, and in playback (`0x50a3dd79..`). `Shooting::getFixedFocusValue`, `...SampleShoot`,
  `fcs_get_fixed_focus_sample_result`: the distance can be measured by focusing (a "sample shoot").
- **Plumbing.** `FIXED_FOCUS_CHANGE`, `END_FIXED_FOCUS_SETTING`, `CHECK_AF_MODE_IS_NOT_FIXED_FOCUS`,
  `sendcallback_Update_FixedFocus_Distance`, `updateFocusLimitAndFixedFocusSubAppStateShooting`.
- **Setting access** (om-emu port of E143's): getter `0x502ac1d8`, property get `0x502cab1c`, GUI get `0x5079fb68`,
  GUI raw set `0x506fa2c8`. Id-load sites that are clearly real: 1274 read and written 7 times each through
  `0x502cab6f` / `0x502cb034` (e.g. `0x50715885`, `0x507a00e7`); 1303 through `0x50c276a9` / `0x50c276eb`
  (`0x50c3776c`, `0x50c3777c`); 1271 through `0x50c2772d` (`0x50c2b7eb`, `0x50c2bfad`). The other ids' immediate
  scans are noisy (the numbers also occur as unrelated constants) and are not mapped yet.

**What E118 lacks / has.** E118 has none of `fcs_focus_limit_*` or the fixed-focus setting code: the module arrived
with E130. E118 has every low-level lens move E130 builds on (`fcs_lens_mfts_move_lens`, `_move_lens_ofset`,
`_stop_lens`, `_scan_lens`, ...; 45 `fcs_` names on E118, 71 on E130, all of E118's on E130 but `fcs_cam`, which E130
names `fcs_cam_info`).

## 4. The lens can already be told a distance (E118)

E118's U_SHELL `lens focus [command] [value]` (help text at block-0 offset `0x184454`) lists the lens focus drive
modes, among them `0x0002 LENS_FOCUS_MODE_PLS_ABS` (absolute pulse), **`0x0003 LENS_FOCUS_MODE_DST_ABS`** (absolute
distance) and `0x0008 LENS_FOCUS_MODE_LIMIT`. E130's help for the same command adds: "[value] : data position[mm]",
"(LENS_FOCUS_MODE_DST_ABS:value/5[mm])", "(if value is 0xFFFFFFFF, position is infinite". So the lens protocol
E118 speaks already has "go to this distance"; the scale (mm, or mm / 5) is not confirmed on E118. The E-M5 II also
has `api_rec_Exec_Lens_Mf_Drive` (notes/06: image `0x602E8E3B`, REC-API cmd 0x28).

**Zero-flash test available.** On the camera, in MF with an electronic lens, U_SHELL `lens focus 3 <v>` for two values
(e.g. 600 and 3000) and the distance bar or the record's +0x0c (notes/29) show which scale is right and whether the
lens moves at all. One connection per power-on; commands ≤ 30 characters.

## 5. What a back-port would be

Not a copy of E130's code (different addresses and callees). What carries over:

1. **Config:** a Preset MF flag and a distance setting on E118, modelled on E130's ids 1303 / 1272 and on E118's own
   S-AF+MF flag (1019); rule-table entries that allow it (notes/39: one central rule engine); an SCP / focus-mode list
   entry and the "Preset MF distance" menu row. Open: whether E118's store has spare ids / room for new settings, or
   whether they must live in our own patch state (as the distance bar's toggle would, notes/44).
2. **Drive:** a small patch that, when the flag is on, sends `lens focus` DST_ABS with the stored distance at the
   points E130 drives (entering the mode, after the distance is set; I: also at power-on and lens attach). Gated by
   the lens checks the distance bar already has (notes/29: no electronic lens, no drive) and by the MF clutch
   (`MODE_MF_CLUTCH` 880 on E118).
3. **Not needed for a first version:** the sample shoot, the lens allowlist (1271), ft units, the AF-change / AF-home
   button variants.

## 6. The plan (decided 2026-12-18)

Design: **PreMF is an AF mode in the SCP's AF mode list**, as on the OM-1. **The distance screen reuses the distance
bar:** the rear dial scrolls the target along the bar, a half-press focuses and takes the lens's distance, OK saves,
MENU cancels. Each step passes before the next starts; nothing is flashed before steps 1-5 work in om-emu or a RAM
test, and every flash is the user's.

1. **Prove the drive, no flash.** U_SHELL `lens focus 3 600`, `lens focus 3 3000` (and infinity) in MF with an
   electronic lens: whether the lens moves, the units (mm or mm / 5), where the distance bar lands, what the 12-40's
   MF clutch does. One batched run, one connection per power-on. If the lens does not move, rethink before any code.
2. **Find the call path.** The U_SHELL `lens focus` handler down to the lens focus API a patch can call (and
   `api_rec_Exec_Lens_Mf_Drive` as a second route); confirm the command goes out in om-emu.
3. **Storage.** The PreMF value and the distance (u32 mm, as the record's +0x0c): spare ids in E118's settings store
   (kept over power-off) or our own patch state. Check the store for room first.
4. **The AF mode.** Add PreMF to `MODE_FOCUS_STILL` (290): its allowed values (descriptor DB), the SCP / AF mode
   list's entries and icon (an existing icon or text first), and the rule-table entries that allow it (notes/39). Map
   how E118 draws the list and steps through it; compare E143's `CTRL_FOCUS_MODE_TYPE_PREMF`. Under the hood PreMF
   runs as MF (the focus task must not try to autofocus).
5. **The distance screen.** Opened from PreMF in the list (INFO, as on the OM-1, if E118's list allows it). The distance
   bar drawn full screen width or in place, with a target marker: the rear dial moves it (steps that follow the bar's
   own scale), a half-press focuses and takes the record's focus distance, OK saves and drives, MENU leaves it as it was.
6. **When to drive.** Entering PreMF, after OK on the distance screen, after power-on, lens attach and wake. Not with
   no electronic lens (the distance bar's gate, notes/29), with the MF clutch pulled back, or while recording movie.
7. **Test.** om-emu first (the list, the screen, the command sent), then a RAM test (`file memload`, uncached
   aliases, 512-B slices), then a flash on the user's go-ahead.
8. **Issue #4.** A short update to clarence-35, drafted for the user's review.

Static work that does not wait on step 1: steps 2-4's mapping.

## 7. Step 1's U_SHELL batch (prepared and run 2026-12-18: PASS)

What the firmware says (E118, D):
- `lens` is a top-level U_SHELL command (notes/17, handler image `0x60154d00`); `focus` is its fourth subcommand
  (names at image `0x601a3d30`: set, reset, aperture, focus, ...), handler run-time `0x50134aba`. With 2 arguments it
  sends one (command, value) to the lens task (`0x5014bf49(96)` message, `0x50149676` post); with 4, two.
- Both numbers go through `0x5015661a(s, 8)`: **bare hex, at most 8 digits, no `0x`** (a `0x` stops at the `x` and
  reads 0). Command `3` is `LENS_FOCUS_MODE_DST_ABS`.
- The units are open: the value as mm, or as the lens's 5 mm steps (the status parser stores raw x 5 in the record,
  notes/25), or mm / 5 (E130's help, "value/5[mm]"). Two values tell them apart: `bb8` (3000) lands at 3 m, 15 m or
  0.6 m; `3a98` (15000) at 15 m, 75 m (beyond the lens: infinity) or 3 m.
- The record: `0xa1c00608` points at E118's static buffer `0xa1c00640` (om-emu fact `lens_record.static`), so the
  focus distance is the u32 mm at `0xa1c0064c` (notes/29: `0xffffffff` = infinity). One 512-byte dump from `a1c00600`
  holds the pointer (+0x08) and the distance (+0x4c).

Setup (the user): dev card in; an electronic lens (if it has a clutch ring, **forward**, not pulled back); AF mode
MF; focus set near by hand (so a move to 3 m or infinity shows); Wi-Fi on for U_SHELL. Don't touch the ring during
the run. Each command waits for the shell (`--wait`, 4 s by default), which also gives the lens time to move.

```
python cc_profiles/ushell.py "file memdump F0 a1c00600 512" "lens focus 3 bb8" "file memdump F1 a1c00600 512" "lens focus 3 3a98" "file memdump F2 a1c00600 512" "lens focus 3 ffffffff" "file memdump F3 a1c00600 512"
```

Seven commands, each 30 characters or less, one connection; nothing is written outside the card's four new dump files
(F0..F3, to be deleted by the user later). Read back: each file's u32 at +0x08 (`a1c00640`) and +0x4c (the distance,
mm). Watch also: whether the lens visibly moves and where the focus scale / a half-press distance bar ends up.

**Result (X, 2026-12-18, lens not recorded (an earlier version said 12-40, which the user doesn't have), two runs: F0..F3, and G0..G3 after a power cycle; logs and dumps in the
gitignored `build/premf-step1*`).** The lens moved to each target (seen by the user). The record pointer read
`a1c00640` in every dump.

| dump | after | distance +0x4c (mm) | lens position +0x68 | shell's RESULT |
|---|---|---|---|---|
| G0 | focus set near by hand | 700 | `0x1256` | |
| G1 | `3 bb8` (3000) | **3000** | `0x090c` | `0x090c` |
| G2 | `3 3a98` (15000) | **15065** | `0x06dd` | `0x06dd` |
| G3 | `3 ffffffff` | **`ffffffff`** (infinity) | `0x0656` | `0x0656` |

F1..F3 read the same (F0 read infinity: the lens was left there earlier).

- **The value is in mm.** DST_ABS drives to the nearest lens position, and the record then holds that position's
  distance (15000 -> 15065). `ffffffff` is infinity. The shell's RESULT is the lens position (+0x68; the word at
  +0x64 holds it in its upper half).
- The record's focus distance follows the drive with no half-press, so the distance bar reads a preset distance
  as it is.
- Also moving: +0x44 (`a000` / `a020`), +0x48 and +0x50's top byte (I: drive and status flags).

Step 1 passes. Next: step 2, the code behind `lens focus` (handler `0x50134aba`: a message `0x5014bf49(96)` with
{`0x60155b6e`, 0, command, value} posted by `0x50149676`), so a patch can send the same.

## 8. Step 2: the call path behind `lens focus` (2026-12-18; D unless tagged, E118 run-time addresses)

**The request.** A 16-byte head, the rest result space (the shell allocates 96 bytes):

| offset | field |
|---|---|
| +0 | callback, `fn(a0 = request)`; 0 for the sync path |
| +4 | 0 |
| +8 | u16 command (`3` = DST_ABS) |
| +10 | u16 result (written back; the sync wrapper returns it) |
| +12 | u32 value: for DST_ABS the distance in mm, `0xffffffff` = infinity |

**The calls.**
- **`0x50149676(a0 = request)`, post.** Allocates a 148-byte lens message (`0x5014bf49(148)`): +0 the request,
  +4 the done-handler (`0x50149581` when the callback is 0, else `0x501496d5`), +12 type 3, +14 0, +16 the command,
  +18 the value as u16. **For DST_ABS the value is divided by 5** (the lens's 5 mm units; `-1` stays `0xffff`), which
  is why step 1's values were plain mm. Hands the message on with `0x5012a275`.
- **`0x501496d5`, the async done-handler.** Copies the lens's answer into the request (+0x38.., +0x3c, +0x40, +0x44..,
  +0x5c..), calls `request->callback(request)` with `calls`, then frees the message (`0x5014c00c`). The shell's
  callback `0x50134b4e` prints the answer (STATUS, RESULT, ...) and frees the request (`0x5014c00c`, `0x50134c30`).
- **`0x5014955a(a0 = request)`, the sync wrapper.** Clears +0, posts, and waits on an event (`0x50048118`, timeout
  from `0x60040f22`); its done-handler `0x50149581` copies the answer, sets the event and frees the message. Returns
  the u16 at +10. The firmware's callers build the request on their own stack: `0x5014a157` (command 8, LIMIT, value
  0) and a dispatcher at `0x50ac3a91..` that maps codes 1..15 to commands 1, 2, 3, 4, 8, 10 and `0x2000` with the value
  from its argument (which service it is: not traced).
- **Memory.** `0x5014bf49(size)` allocates (pools by size: up to 256, up to 8192, ...), `0x5014c00c(a0)` frees. Both
  take a plain `call` (no prologue of their own).

**For the patch: the async path, as the shell does it.** Allocate 96 bytes with `0x5014bf49`, write {callback, 0, 3,
mm}, call `0x50149676`. The callback must be our own short function (prologue, `call 0x5014c00c` with a0 = the
request, `ret`): `0x5014c00c` has no prologue, so `calls` straight to it would not return cleanly. The post returns at
once and the lens moves on its own, so the GUI never waits. The sync wrapper would block the caller (the GUI task) for
the whole drive.

**Not checked in om-emu.** E118's lens there is S-LENS's stand-in (the record filled, no lens task), so a posted
message would test nothing; the camera is the test (step 7's RAM test).

Next: step 3, where the PreMF setting and the distance are kept.

## 9. Step 3: where PreMF and the distance are kept (2026-12-18; D unless tagged, E118)

**The store.** E118's property map (getter `0x502b5ba4`, slot lookup `0x502b5cd5`) takes ids 0..1045 through the table
at image `0x603c612c`, `{u16 kind, u16 index}` per id; kind >> 4 names a data object, kind & 3 its width (1 u8, 2 u16,
0 / 3 u32). Objects are created at boot by `0x500550f8` (registry banks `0xa1bf01f4`, `0xa1be81f4`; E143's
`0x50040990`, error `0x1c005002`) from layouts `{u32 n, u32 0, n x {u16 kind, u16 count, data}}`. E118 has E143's F,
B and E layouts (`0x600b4dbc`, `0x600a162c`, `0x600fac88`) and two large ones: `0x600fdae4` (153 entries, begins as
E143's M `0x600e6034`) and `0x60114070` (255 entries; E143's counterpart `0x60113b6c`).

**PreMF's own value is kept already.** `MODE_FOCUS_STILL` (290) is object `0xc02` (kind `0xc021`, u8, 4 entries:
ids 25, 290, 537, 291) in layout `0x60114070`. The camera keeps its AF mode over power-off, so that layout is a saved
one (I, from behaviour; the save path is not traced on E118). A PreMF value of 290 is saved with no new storage.

**The distance has no obvious free slot.** 411 ids live in the two large layouts. None is 16 or 32 bits wide and
unreferenced. The least referenced wide ones (immediate-load counts, a noisy measure) are unnamed ids past the name
table: 998 (u16, 3 sites: `0x504f8b8d`, `0x507c2b0c` -> `0x506a51a5`, `0x50b307e6` beside an errlog call), 954 and
966 (u16; both read through the getter, so in use). The lightly used u8 ids (869 `MODE_BRACKET_MF_STEP`, 885
`MODE_FOCUS_LINKAGE`, 982 `MODE_AF_TARGET_SIZE`, ...) are referenced too.

**Units.** The distance fits a u16 in the lens's own 5 mm units (what `0x50149676` sends; `0xffff` = infinity, up to
327 m), or a u8 as a step on the distance bar's scale.

**Options (the user's call):**
1. **Patch memory only (no save).** The distance lives in our patch's RAM; after power-on it starts at a fixed default
   (e.g. infinity) until set again. PreMF itself is still saved (290). Simplest, no risk to stock settings.
2. **Reuse a saved stock slot.** Trace one candidate (998 first) until nothing reads it on E118, then a camera check:
   set it, power off, read it back (U_SHELL). Saved over power-off, and Myset / Reset handle it; costs the tracing and
   a test session, and carries the risk of a reader we missed.
3. **Our own file on the card** (as LOOKS.BIN is read): saved, but writing a file from a patch is new ground.

**Decided (the user, 2026-12-18): option 1 for the first version.** PreMF is a value of 290 (saved by the camera);
the distance is a u16 in our patch's RAM, in the lens's 5 mm units (`0xffff` = infinity), starting at infinity after
power-on until set. Option 2 (a saved stock slot, 998 first) stays open for a later version; nothing else depends on
where the distance lives.

Next: step 4, PreMF in `MODE_FOCUS_STILL` and the SCP's AF mode list.

## 10. Step 4 (part 1): the AF mode is a group, and PreMF is one more record (2026-12-18; D unless tagged)

`MODE_FOCUS_STILL` (290) is a **group descriptor** (type 6; om-emu settings spec section 11): 64-byte records of
member values, a value table, and a member row `{u16 group id, u16 member[16]}`. The group's value is the value-table
entry of the first record equal to the members' current raw values; setting a value writes each member.

| | E118 | E143 (OM-1) |
|---|---|---|
| descriptor | image `0x603ad020` (DB `0x603ace90`) | `0x60615f38` |
| records | `0x6039fa20`, 5 x 64 | `0x60601c90`, 6 x 64 |
| member row | image `0x6034671e`: 290, 1019, 1024, **2000** | 290, 1808, 1813, 1293 |

Records (members in row order) -> value, the same on both bodies apart from the last line:

| 290 (raw: 0 S-AF, 1 MF, 2 C-AF) | S-AF+MF flag (1019 / 1808) | tracking (1024 / 1813) | 4th (2000 / 1293) | value | mode |
|---|---|---|---|---|---|
| 0 | 0 | 0 | 0 | 0 | S-AF |
| 2 | 0 | 0 | 0 | 1 | C-AF |
| 1 | 0 | 0 | 0 | 2 | MF |
| 0 | 1 | 0 | 0 | 3 | S-AF+MF |
| 2 | 0 | 1 | 0 | 5 | C-AF+TR |
| 1 | 0 | 0 | 1 | **9** | **PreMF** (E143 only) |

- **PreMF is MF plus a flag.** The raw 290 stays 1 (MF), so the focus system runs as MF with nothing else to change.
  E143's flag is member 1293 (I: E143's `MODE_FIXED_FOCUS_STILL`, the E130 family's 1303).
- **E118 already has the 4th member, as a placeholder.** Id 2000 is in none of E118's property ranges (0..1045,
  1500..1518, 3000..3022, 4000..4021, 10000..10120, 15000..15262; lookup `0x502b5cd5..0x502b5f22`), so it reads 0 and a
  write keeps nothing. No E118 record uses it.
- **Correction to step 3.** PreMF is not a raw value of 290: it is MF with the flag. So the flag, not 290, decides
  whether PreMF survives power-off. With the flag in patch RAM (as the distance), PreMF comes back as MF after
  power-on. Keeping it needs a saved u8 for the flag (step 3's option 2 again, now for one byte).

**What adding PreMF to E118 takes (data):**
1. A flag with storage: member 2000 replaced by an id that has a slot (a saved u8 to keep PreMF over power-off; or a
   stand-in id whose reads and writes our patch serves from RAM).
2. A sixth record `(1, 0, 0, 1)` and a value-table entry 9: the records and value table move to patch space (the
   descriptor's pointers +4 / +8 and byte count +12 = 384 change).
3. The SCP's AF mode bar showing a sixth item with a name and icon (next).

**Open (part 2):** how the SCP's AF mode bar (FUNC_DIRECT `0x0407`, panel 452 on E143) turns the group's values into
items, names ("Single AF") and icons; om-emu's spec has no decode of a cell's value -> image / string mapping. To
trace in om-emu on E118: open the bar, then follow the item loop from the panel's draw. Also what reads 290's group
value (a value 9 must not upset code that expects 0..5).

## 11. Step 4 (part 2): the AF mode bar is data-driven, and a sixth record shows up (2026-12-18; om-emu E118, X unless tagged)

**How the bar builds its items.** OK on the SCP's AF Mode cell opens FUNC_DIRECT (`0x0407`). Its builder
`0x50c4ca54..0x50c4cc63` (D) asks the settings interface (`0x50723fb7`, vtable) for the group's item count (+24),
the value of each item index (+28) and whether a value can be chosen (+36). All three come from 290's descriptor,
records and value table (read probes on them hit only inside this builder, through `0x5028ec25` / `0x5028ec2f`). So
the number of items follows the record count; nothing in the code is fixed at five.

**Where each item's label and icon come from.** The panel's item table is image `0x60f63f48`: 52 records of 52 bytes
`{u32 key, ptr icons A, ptr icons B, u32 n, ..., +36 ptr labels, +40 n, ...}`, under the descriptor `0x60f64a0c`
(52 records; used by `0x50c5def5..`, D). Key 11 (`0x60f64184`) is the still AF mode, and key 12 is likely its movie
twin (the same lists). Each list is rows of 12 bytes `{u32 value, u16 kind, u16 id, ptr 0x60f5ef74}`. Kind 3 is an
icon and kind 4 a string:

| value | 0 | 1 | 2 | 3 | 5 | 9 (E143) |
|---|---|---|---|---|---|---|
| label (kind 4) | 259 Single AF | 89 Continuous AF | 1619 MF | 260 Single AF + MF | 90 AF Tracking | 2965 Preset MF |
| icon A / B (kind 3) | 406 / 401 | 407 / 402 | 405 / 400 | 408 / 403 | 399 / 404 | 6670 / 6670 |

A second set of the same lists sits at `0x60f6c160` / `0x60f6c4cc` / `0x60f6c508` (I: another panel). **E118 has no
"Preset MF" string** (search of the English table: nearest are "MF", "MF Assist", "Preset Destination") **and no
PreMF icon.**

**Experiment (om-emu E118, stock image, RAM pokes only).** I put a copy of the five records plus `(1, 0, 0, 1)` and
the values `0, 1, 2, 3, 5, 9` in the blank sec1 tail (`0x603f8130`). I pointed the descriptor at them (+4, +8, +12 =
384), and replaced member 2000 by 998 (an id that has storage; **for the test only**, because 998 is a real setting).
I also extended key 11's three lists with a value-9 row (the MF icons, and "MF Assist" as a stand-in label). Result:

- The bar shows **six items**, the sixth with the MF icon. Selecting it shows "MF Assist". The small AF icon at the
  top left of the bar screen goes blank on that item, because another table has no value-9 row (one of the
  `0x60d7c670` / `0x60f77940` / `0x60f77968` maps; I).
- OK: **998 reads 1, and 1019 and 1024 read 0.** The group write sets each member, the flag included. The SCP cell
  then shows MF (value 9 found in the extended list).
- The shooting screen shows **MF**: its indicator follows the raw 290 (1 = MF), not the group's value.
- Read probes on the value table and records found **no reader outside the SCP**: none during idle, half-press,
  MENU or the INFO screens. Nothing else recomputes the group value, so a 9 does not reach code that expects 0..5.
  Not checked: the menu's AF Mode row (Custom Menu A), the Myset/reset paths, and movie mode.

**What this settles for the build:**
1. The AF list needs data only: 6 records, a value table and the descriptor's three fields, in patch space.
2. The flag needs a member id with storage. 998 works mechanically but belongs to another setting. Still to choose:
   an id we serve from patch RAM (a getter/setter hook on 2000), or a truly unused saved slot (step 3's search found
   no free wide slot; a 1-byte one is the question now).
3. The label and icon need a value-9 row in key 11's lists (and key 12 if movie gets PreMF; also the second set).
   For the text, choose between reusing an existing E118 string and adding "Preset MF" to the string tables
   (one per language). For the icon, reusing the MF icons is the simple start.
4. PreMF runs as MF everywhere else (raw 290 = 1). What makes it "preset" (driving the lens to the stored distance)
   is steps 5–6, keyed off the flag.

## 12. Step 5: the distance screen's design (2026-12-18; om-emu E118 = X, code reading = D, choices = I)

**Where it lives: a set mode of the distance bar, on the live view.** E118 has no distance-setting GUI state
(E143's is `0x0205` ID_ST_DISTANCE_SETTING), and adding a state is far more work than the bar needs. The distance bar
(`hud_dof.s`) already draws on Panel 10 at every live-view tick, and its hook `hud_hook` replaces the global event
filter call at `0x60bb43dc`. It sees every menu message before the filter, and the stock caller treats a
return of 1 as "consumed" (notes/42 §3). So the screen is the live view with the bar in a **set mode**, and while
that mode is on `hud_hook` takes the dial and the keys itself.

**Facts it rests on (X unless tagged):**
- Message record: `a3` = `0x6123671c` (menu task stack). Code at +0; **main dial direction at +12, -1 or +1 per
  detent** (om-emu `detents: 1` gives -1). Ids (D, notes/42): half-press `0x9000`, OK `0x900c`, MENU `0x900e`,
  INFO `0x9014`, main dial `0x9032`, sub dial `0x9031`.
- **The AF bar applies the highlighted mode as the cursor moves.** INFO on plain MF left the flag at 0, so INFO
  on PreMF finds PreMF already set. INFO in the bar today only returns to the SCP (`0x0407` -> `0x0403`); its GUI
  table entry (`0x60dccfcc` entry 25, handler word `0x60dcd168`) is stock 0, the same as UP's before L6k.
- **A half-press in the AF bar goes straight to live view** (`0x0407` -> `0x0108`).

**How it opens (two routes, to try in om-emu in this order):**
- A. In `hud_hook`: on INFO (`0x9014`) with GUI state `0x0407`, the bar being AF Mode's (setting 262 = 289, the
  SCP item id) and PreMF set: set mode := pending, and rewrite the record's code to the half-press `0x9000` so the
  bar closes to live view. Risk: a half-press ON with no OFF; check the focus/metering state afterwards.
- B. As L6k: a handler in INFO's GUI table word `0x60dcd168` with the same gate. It sets pending and makes the
  bar leave the way a half-press does.

Pending becomes on at the first Panel 10 tick. Leaving live view (any other GUI state at a tick), the lens going
away, or a movie starting cancels it. Optional, I: also open it when PreMF is chosen with OK, so a first-time user
sets a distance at once.

**In set mode (on the live view):**

| Input | Action |
|---|---|
| main dial | target one stop nearer / farther, along a fixed list of stops (below); the marker moves on the bar |
| half-press | target := the lens's own focus distance (record +12 mm), so the user can focus by eye with the ring and take it |
| OK | save target as the PreMF distance (patch RAM, u16 in 5 mm units, `0xffff` = infinity), drive the lens (step 2's DST_ABS post), leave set mode |
| MENU | leave set mode, distance unchanged, no drive |
| other keys / sub dial | pass through unchanged (I: or swallow the sub dial too, to avoid exposure changes while setting) |

Consumed messages return 1 from `hud_hook` without calling the filter. Messages that pass go to the filter as now.

**Stops** (I, following the bar's labels; 31 values, u16 in 5 mm units, 62 bytes): 0.25, 0.3, 0.35, 0.4, 0.45, 0.5,
0.6, 0.7, 0.8, 0.9, 1.0, 1.2, 1.4, 1.6, 1.8, 2.0, 2.5, 3, 3.5, 4, 5, 6, 7, 8, 10, 12, 15, 20, 25, 30 m, infinity.
A dial step from a value between stops goes to the next stop in that direction.

**Drawing (in `hud_update`, set mode only; layout chosen by the user 2026-12-18, after a mockup):** a screen of its
own over the live view, as the OM-1's:
- **The shooting info is hidden** (mode, exposure, ISO, battery, the panel's other items): only the live image, the
  bar and our items show. How is open: hide Panel 10's own children while set mode is on and show them again after,
  or switch to the display mode with no info and back (to find).
- A title strip at the top, "Preset MF distance" (our text; E118 has no such string).
- The distance bar as now (focus box, depth of field), plus a **target marker** at x = the bar's own scale of the
  target (infinity at INF_X), in a colour the bar does not use yet (I: yellow-green, the colour of the bar's end
  arrows; palette index to find).
- A line above the bar: a hint (half-press / MF ring takes the lens's distance) on the left, the target ("3.5 m", "∞")
  on the right.
- **The stock bottom bar: ✕ MENU on the left, OK on the right**, as the stock menus draw it (the key icons through
  their font codes: `@A025@` is MENU, L6m; OK's to find; or the stock guide-bar items if one can be reused).
- When set mode closes, all of these hide and the shooting info comes back. Outside set mode with PreMF on, the
  marker could stay as a small tick at the stored distance (I: decide after seeing it).

**Gates:** set mode needs an electronic lens (the bar's own `LensInfoGet` test), like the drive (step 6). The MF
clutch (880) only stops the drive on OK; the target can still be set.

**State:** set mode, target, saved distance and previous distance in the HUD state block (P + 7360, after +120;
the block is zeroed once per boot by the magic). The saved distance starts at infinity after power-on (step 3).

**Build notes:** code goes in `hud_dof.s` (set mode, input, marker, text) and a small drive routine (step 2's post
with our own free-callback). Space in the sec4 / sec2 tails is to be checked before writing. Everything is built
on the `premf` branch.

**Open:** how to hide and restore the shooting info; the OK key's icon code and the stock bottom bar; the marker's palette index; whether route A's half-press leaves a stuck S1 state;
and whether sub-dial and INFO should be swallowed in set mode.

## 13. Step 5: hiding the shooting info, the Color Creator way (2026-12-18; om-emu E118 = X, code = D)

The user wants the set mode to look like the stock Color Creator screen: the live image, the screen's own items, and
a bottom bar. That screen (Fn2 = Multifunction on Color Creator, notes/42 §8) is GUI state `0x0202`
SS_REC/ID_ST_SETVAL; its bottom-left label is string 1259 "Quit @A025@".

**How stock hides the info: by swapping the panel.** While the Color Creator screen is open, the current panel id
(`0x615f7be0`) is 129, not 10, and the GUI's panel pointer (GScreen + 412) holds a different object (X). The
GUI shows one panel at a time over the live image. Making our own panel (a new screen type) would be the stock way,
but is far more work than set mode needs.

**What set mode uses: the live view's own "image only" info mode.** INFO in live view cycles setting 28
`MODE_RECINFO` (the panel stays 10). On E118 with the stock INFO choices the values are 4 (basic) -> **3 (image
only)** -> 19 (histogram) -> 20 (level) -> 4 (X). (The value names from the descriptor do not match E118's use;
read them as numbers.) **Writing 28 through the GUI's settings interface switches the screen at once**:
`0x50723fb7` (frame `[],4`) returns the interface; its vtable +4 (`0x50724f6a`, run-time `0x60745f8a`) takes
d0 = id, a1 = value. 28 = 3 from the level view blanked all the info, and 28 = 20 brought it all back (X). The
distance bar's items are not part of the info pattern and stay visible in every mode (notes/29's known issue,
which here is what we need).

So set mode: **on entry**, keep 28's value and write 3; **on exit** (OK, MENU, or any cancel), write the kept value
back. Our items (title, bar, marker, readout, bottom bar) are shown only in set mode.

Cautions:
- 28 is a saved setting. If the camera powers off in set mode, it comes back in image only; one INFO press restores
  the user's view. (I: also restore at boot if our state says set mode was on; the state is zeroed at boot, so
  the kept value would need saving elsewhere. Not worth it for v1.)
- If the user has switched image only off in the INFO choices (Custom Menu D), does writing 3 still work? Test on the camera.
- The write runs in the menu task (hud_hook); the SCP's writes go through the same interface from the same
  task (I: check on a RAM test).

**The bottom bar: stock strings, with the key icons in the font.** `@A025@` is the MENU key icon and `@A026@` OK
(D: string pairs). E118 has: 192 "Back@A025@", 194 "Cancel@A025@", 913 "Exit@A025@", 197 / 980 "Set@A026@",
1259 "Quit @A025@". Set mode's bar: **"Exit [MENU]" (913, or "Quit [MENU]" 1259 to match Color Creator) on the left,
"Set [OK]" (197) on the right**, through GetString (`0x60bc57e0`, d0 = id -> a0 wide string) and the text setter
`0x60bf4071` (a0 widget, a1 string). Its dark strip can be one more RLE image item in the track colour (C_TRACK,
black at alpha 140), as the bar's own track.

**The title** "Preset MF distance" has no stock string; it is ours (ASCII through SetText8013, as the bar's labels).

## 14. Step 5 revised: a screen state of our own, as the OM-1 (2026-12-18; D unless tagged)

**Decision (user, 2026-12-18):** set mode is a **GUI state and screen of its own**, as the OM-1's `0x0205`
SS_REC/ID_ST_DISTANCE_SETTING, not the live view in image-only mode (§13 stays as a fallback). E118's SS_REC has four
children (`0x0201` DIRECT_PREPARE, `0x0202` SETVAL, `0x0203` OSD_OFF, `0x0204` CURSOR); E143 added the fifth
(om-emu state names, X).

**How a GUI state is defined (menu task, `0x50ba4dd5..0x50ba4ecb` + `0x50ba4f2a`; tables read live in om-emu, X).**
The machine `*0x615e9970` (byte 0 parent, byte 1 child, +4 a pointer to an array of per-parent descriptors, index
parent - 1). A parent's descriptor:

| offset | field | SS_REC (parent 2), descriptor `0x60f871c4` |
|---|---|---|
| +0 (u8) | number of children (the dispatcher refuses a child above it) | 4 |
| +2 / +6 (u16) | number of key codes | 35 |
| +8 | handler-index table: one row of n codes per child, u8 (u16 if +28 is set) | `0x60f87118` (4 x 35 B) |
| +12 | handler pointers (index from the row) | `0x60f870c8` (20) |
| +16 | key codes {u32 message id, u32 index}, stride 8 | `0x60f86fb0` |
| +20 / +24 | enter / exit hooks, one per child | `0x60f871a4` / `0x60f871b4` |
| +28 (u8) | the row width flag | 0 |

SS_REC's 35 codes include the main / sub dial (`0x9032` / `0x9031`), OK `0x900c`, MENU `0x900e`, INFO `0x9014`, the
arrows, and their OFFs; not the half-press (`0x9000`; taken before the keymap). Enter hooks: `0x60ccd78b`,
`0x60ccd05a`, `0x60ccd40c`, `0x60ccd60c`; exit: `0x60ccd9cf`, `0x60ccd456`, 0, `0x60ccd6c0`.

**So the state `0x0205` is data plus our handlers:** child count 4 -> 5; the index table copied to patch space with a
fifth 35-byte row (our keys -> new handler indices, the rest -> the stock "ignore"); the handler table extended with
ours; the enter / exit arrays with a fifth entry (our enter hook builds and shows the screen; our exit hook takes it
down). A handler returns the next state (0 = stay; e.g. `0x0108` to go back to the live view). The state's name
(om-emu only) is not needed by the camera.

**The screen.** A stock setting screen is a "screen builder" object; the Color Creator one (`0x50c56373`, notes/41
§16 on the `archive/plugin-structure` branch) runs its init methods (a3 + 4, a null-ended list), calls `0x50b94a2c(179,
a3 + 32, 82, ...)`, and shows its panel with `showpanel(129, 1)` (`0x50ccc90c`; the current panel id at
`0x615f7be0`). The GUI shows one panel at a time over the live image (§13). **Open, and the next trace:** where
`showpanel` gets the panel for an id (a resource layout table, so a new panel needs resource data; or objects
registered at run time, so our enter hook can make one with CreateInstance / GPanel_AddChild as the HUD already
does), and what E143's `0x0205` shows (its panel id and builder; om-emu E143: AF bar -> PreMF -> INFO).

**Plan for step 5 (revised):**
1. Trace `showpanel`'s id lookup on E118, and E143's `0x0205` enter hook and panel.
2. Choose the panel route: reuse a stock panel id whose content we replace, a new panel registered at run time, or
   a new resource panel.
3. om-emu prototype with RAM pokes: the fifth SS_REC child (tables in a scratch area), an enter hook that shows a
   panel, and the AF bar's INFO -> `0x0205`. Pass = the state is entered, a blank screen over the live image,
   MENU returns to `0x0108`.
4. Then the content (title, bar, marker, readout, Exit [MENU] / Set [OK]) and the keys, as §12.

## 15. Step 5: how a panel is made, and where ours goes (2026-12-18; om-emu E118 = X, code = D)

**Panels are made at run time from descriptors in the main image; no resource data.** Probes while Fn2 opened the
Color Creator screen (X):
- `showpanel(129, 1)` (`0x50ccc90c`, d0 = panel number, d1 = 1).
- `CreateInstance` (`0x50bbb5e8`; run-time `0x60bdc608`, the factory the distance bar uses) with d0 = `0x6071`
  (object id), d1 = GScreen (`0x619bf8dc`), a1 = **panel descriptor `0x60df33c0`**: the panel object, the one GScreen
  + 412 then points at (§13).
- 13 more `CreateInstance` calls for its children (kind `0x8003`, one `0x8010`), each from an 88-byte item
  descriptor (`0x60e15f48`, `0x60e15fa0`, ...), added by code after the panel exists (callers `0x50b941e3`,
  `0x50b9a38f`).

**The panel switch (D).** The function around `0x50bbf195..0x50bbfe6d` takes a panel number d3 in 0..253 and jumps
through the table **`0x60df59c8` (254 words)**. Each case is the same 5 instructions: `call 0x50bbb5d1`
(GetGScreen), `mov a0,d1`, `mov (8,sp),a0`, `mov <object id>,d0`, `mov <descriptor>,a1`, then the shared
`call CreateInstance` at `0x50bbfe3c` (run-time `0x60be0e5c`). Slot 129 is Color Creator's (`0x50bbf872`, object
`0x6071`, descriptor `0x60df33c0`); slot 10 is the live view's (object `0x600a`).

**100 slots are spare** (they jump to the default `0x50bbfe5e`, D): 1, 2, 3, 7, 8, 14, 20-23, 26, 29, 34, 40, 48,
78-94, 100-105, 113, 115, 122-128, 136, 137, 140, 143, 145, 146, 148-157, 159-162, 166, 167, 169, 172, 185, 187,
189, 191-200, 208-210, 213-218, 221-226, 240.

**Panel descriptor** (44 bytes, D/X): `{u16 object id, u16 next id?, ptr 0x60df1874, 7, 0, 1, 0xfffe, 0x1f, 0x1f, 0,
100, 100}` (the fields after the pointer are layout/flags, not decoded). It does not list children. The next
descriptor in the image starts right after it (`0x6072`, `0x6073`, ...: a packed array).

**So our screen needs:**
1. **A panel:** one spare slot's jump-table word -> our 5-instruction case (our object id, our descriptor: a copy of
   129's 44 bytes with our id), in patch space. Data edit + a few bytes of code.
2. **A state:** `0x0205` as §14 (SS_REC's tables in patch space with a fifth child).
3. **Enter hook:** `showpanel(ours, 1)`; then add our items (title, bar, marker, readout, Exit [MENU] / Set [OK])
   to the new panel with the factory and GPanel_AddChild, as `hud_update` does on Panel 10; keep the target.
   **Exit hook:** nothing to free if the GUI destroys the panel's children when it shows another panel (to check);
   otherwise hide ours.
4. **Handlers:** dial (target), OK (save, drive, return `0x0108`), MENU (return `0x0108`), half-press in the global
   filter (`hud_hook`) while the state is `0x0205` (take the lens distance).
5. **Entry:** INFO on PreMF in the AF bar returns `0x0205` instead of going back to the SCP (§12's routes A / B,
   now to the new state).
6. **Live image:** check that the image keeps running under our panel (it does under 129).

Not traced (not needed to build): E143's own `0x0205` enter hook and panel number; the panel descriptor's fields.

**Next: an om-emu prototype with RAM pokes** in the blank sec1 tail (`0x603f8128`, 1752 B of `ff`): our case code and
descriptor on a spare slot, then from the debug API `showpanel(slot, 1)` from the live view. Pass = a blank panel
over the live image (the shooting info gone) and a return to panel 10 with `showpanel(10, 1)`. Then the state
tables and hooks.

## 16. Step 5: blank panel prototype (2026-12-18; om-emu E118, RAM pokes only = X)

**Result: a panel of our own works.** `showpanel(240, 1)` from the live view gives a blank screen with the shooting
info gone; `showpanel(10, 1)` brings the live view back; repeated round trips balance on the heap (4 malloc / 4 free,
the same as Color Creator's 129 <-> 10); afterwards Fn2 still opens Color Creator (`0x0202`, panel 129) and MENU
returns to `0x0108`. The GUI state stays `0x0108` while 240 shows, so keys still go to the live view: the state of §14
is still needed.

**One more table than §15 said: the object factory.** `CreateInstance` (`0x50bbb5e8`, D) looks the object id up in a
hash table at **`0x60df49c8`**: 512 x `{u32 id, u32 constructor}`, slot = `id & 511`, linear probing, an empty slot =
unknown id (returns null). The panel jump table `0x60df59c8` follows it. 265 slots are used. With only the §15 edits,
`CreateInstance(0x60f0, ...)` returned null and the screen did not change.

**Every panel id has its own class.** Each constructor stub (57 B, D) allocates the object, calls its class init, sets
the id and the descriptor, and jumps to the factory's shared exit `0x50bbf141`. Color Creator's class init
(`0x50be4ce1`) calls the **base panel init `0x50bc9728`** (method table `0x60df7a04`, fields to +791; ~250 callers),
installs its own method table `0x60e163cc` and creates its 13 items itself: with `0x60f0` registered to Color
Creator's constructor, panel 240 came up as a full Color Creator clone (X). With a constructor that calls only the
base init, the panel is blank (X).

**The prototype (patch space = the blank sec1 tail, run-time addresses):**

| What | Where | Bytes |
|---|---|---|
| Panel case: GetGScreen, `mov 0x60f0,d0`, `mov premf_desc,a1`, `jmp 0x60be0e5c` | `0x603f8130` | 26 (+2 pad) |
| `premf_desc`: panel 129's 44-byte descriptor (`0x60df33c0`) with id `0x60f0` | `0x603f814c` | 44 |
| `premf_ctor`: `malloc(800)`, `call 0x60bea748,[],4` (base init), set id (`0x60bb5365`), set descriptor (`0x60bb95d7,[a2,a3],12`), `jmp 0x60be0161` | `0x603f8178` | 61 |
| Jump table slot 240 -> `0x603f8130` | `0x60df5d88` | 4 (data edit) |
| Hash slot `0x109` = `{0x60f0, 0x603f8178}` (first empty slot from `0xf0`) | `0x60df5210` | 8 (data edit) |

Object id `0x60f0` is free (ids in use run `0x6000`-`0x60ee`). Code 131 B; data edits 12 B in the main image.

**Not checked in om-emu:** the live image under the panel (om-emu has no sensor feed; the screen was already dark).
To check on the camera with the first RAM test of the screen.

**Next:** our state `0x0205` (§14) whose enter hook calls `showpanel(240, 1)` and adds the items, with MENU -> `0x0108`;
then the items themselves (first a title text and the bottom bar, reusing the distance bar's `CreateInstance` +
`GPanel_AddChild` + `OnCreate` sequence, which worked on panel 240 in this test with Color Creator's item
descriptors).

## 17. Step 5: the state 0x0205 works (2026-12-18; om-emu E118, RAM pokes only = X, code = D)

**Result (X):** live view -> OK (SCP `0x0403`) -> OK on AF Mode (AF bar `0x0407`) -> INFO -> **`0x0205`, panel 240**
(blank); OK and the arrows are ignored; MENU -> **`0x0108`, panel 10** (the live view with its info). Three cycles
in a row; afterwards the SCP, the Fn2 screen (`0x0202`) and a half-press all work; the GUI task idle, no errors.

**How the dispatcher works (D, `0x50ba4db0`; corrects §14).** For a message, the code's index `x` (codes table,
+16) and the current child `c` give the handler index `idx[x * children + (c - 1)]` (one row per *code*, one column
per child). The handler (via `calls`) returns the next state `(parent << 8) | child`, 0 = stay. On a change: the old
child's exit hook, then the new state's enter hook. Codes not in the parent's list never reach a handler (dropped).
The descriptor's +4 (u16) is the handler count. Handlers 0-2 of SS_REC are `clr d0; retf` (ignore).

**Leaving a screen for the live view is a handshake with the camera app (X, from the GUI's own log lines, read by
probing the log function `0x50cc9ab3` and decoding its format string).** The stock exits (the AF bar's half-press
`0x60cb7cf9`, Color Creator's MENU) do `PostEventToCA(14, 3)` (`0x50ccc796`, run-time `0x60ced7b6`) and return
**`0x0104`** (SsCommon_StBlackScreen), not `0x0108`. The camera app answers with `0xf000`
(`guiEventFilter::check_Rec_Disp_Event`), whose `0x0104` handler moves to `0x0108`; its enter hook rebuilds the rec
info and the camera app's display path calls `showpanel(10)`. Returning `0x0108` directly, or `0x0104` without the
post, leaves the GUI waiting with our panel up and the keys dead (X; first two attempts).

**What was built (patch space, after §16's panel; run-time addresses):**

| What | Where |
|---|---|
| SS_REC descriptor copy: 5 children, 22 handlers, our index table / handler table / enter / exit arrays; stock codes table | `0x603f81b8` |
| enter `[4 stock, premf_enter]`, exit `[4 stock, 0]` | `0x603f81d8`, `0x603f81ec` |
| handlers `[20 stock, premf_menu (20), premf_goto (21)]` | `0x603f8200` |
| index table 35 x 5 (child 5 = Color Creator's column with handler 5, the builder key passer, -> 1 ignore; MENU -> 20) | `0x603f8258` |
| `premf_enter`: `showpanel(240, 1)` | `0x603f8308` |
| `premf_menu`: `PostEventToCA(14, 3)`; return `0x0104` | `0x603f831a` |
| `premf_goto`: return `0x0205` | `0x603f832e` |
| Parent table entry 2 (`0x60f39ab8`) -> our descriptor | data edit, 4 B |

```
premf_enter:	add -12,sp; mov 240,d0; mov 1,d1; call SHOWPANEL(0x60ced92c),[d2,d3,a2,a3],80; ret [],12
premf_menu:	add -4,sp; mov 14,d0; mov 3,d1; call POST_CA(0x60ced7b6),[d2,d3,a2],48; mov 0x0104,d0; ret [],4
premf_goto:	mov 0x0205,d0; retf [],0
```

**The test entry** (to be replaced by step 5's real gate): SS_MENU_LV (parent 4: 20 children, 72 codes, 118
handlers) copied with a 119th handler = `premf_goto`, and INFO (`0x9014`) in child 7 (the AF bar) pointed at it.
It needs to be in place before the AF bar opens (poking while the bar was open did not take). The copy is 1.5 KB
(`0x603f8340..0x603f8ae0`; the sec1 tail is `0xff` up to at least `0x603f9000`); the real entry will be a gate in
`hud_hook` or a wrapper on the one handler (§12), not a table copy.

**Ignored for now:** the half-press in `0x0205` (`0x9000` is not in SS_REC's codes; §12's set route takes it in
`hud_hook`); the system events in child 5's row (power, mode dial, playback: Color Creator's handlers 3, 4, 6, 7, 8,
9, 12, 13 kept as they are; to test).

Prototype sources (scratch, not committed): `premf_panel.s`, `premf_ctor.s`, `premf_state.s`, and the poke scripts.

**Next:** the screen's content on panel 240 (title, bar, marker, readout, Exit [MENU] / Set [OK]) from the enter
hook, then the dial and OK handlers.

## 18. Step 5: the screen's title and bottom bar (2026-12-18; om-emu E118, RAM pokes only = X, code = D)

Panel 240 now shows "Preset MF" at the top left and the stock bottom bar, "Exit [MENU]" on the left and "Set [OK]"
on the right, the same layout as Color Creator (X; screenshot `build/premf-screen5.png`, not committed).
The panel's own constructor builds the items, so the enter hook stays one `showpanel` call.

**Items are built in the panel constructor, not the enter hook.** `showpanel(240, 1)` does not create the panel
right away. Right after the call, `GScreen+412` still holds the old panel (`0x61a0b75c` = live view), and items
added to it go when that panel is taken down (X; probe in `premf_enter`). Stock classes build their items in their
constructor, and ours now does the same: `premf_ctor` calls `premf_build(a0 = new panel)` after its set id / set
descriptor, then the stock `CreateInstance` tail. Three exit and re-entry cycles from the AF bar ran clean, and the
SCP and the half-press worked afterwards (X).

**Text colour comes from the class init, not `showpanel`.** At first the labels drew yellow and broken up. The
palette choice in `showpanel` (`0x50cccb06..0x50cccb82`, by panel number) gives nothing to panels 65 and up, 129
included. Color Creator's palette comes from its class init `0x50be4ce1`, which calls:

| Call | Run-time | What |
|---|---|---|
| `0x50cb8a7b(4)` | `0x60cd9a9b` | palette 4 ("Shooting") |
| `0x50ba93d8()` | `0x60bca3f8` | the draw control |
| `0x50ba955a(1)` | `0x60bca57a` | draw mode 1 |

`premf_ctor` makes the same three calls after the base init (X: white text, as stock). The class init also writes
Color Creator's vtable `0x60e163cc`, which differs from the base panel's `0x60df7a04` in slots 0, 91, 100, 102, 103
and 106. Slot 106 (`0x50be4d6d`) is its item builder, and slot 91 (`0x50be4e67`) calls `0x50ccd44c(0xfff8, 1, 2)`
and `0x50cccbcd`, which draw the colour wheel (X: calling them on our panel put the wheel up; it cleared on exit).
We keep the base vtable.

**Labels.** The bottom labels are text items (class `0x8010`, as Color Creator's "Quit [MENU]"). Each is created
with `CreateInstance`, `GPanel_AddChild`, `OnCreate` and `SetVisible`, plus two fields copied from the stock label:
item +32 = `0x0101` and +132 = 22, the font and style. Without these the text came out broken up.

| Text | How |
|---|---|
| Exit [MENU] | `SetStringId` `0x60bf3968`, string 913 |
| Set [OK] | `SetStringId`, string 197 |
| Preset MF | `TEXT_SETTER` `0x60bf4071` with our own UTF-16 string, called with `[d2,d3,a2,a3],24` as in `cc_stub.s` |

E118 has no "Preset MF" string, so the title is ours. `SetText8013` (`0x60bef5d0`) with an 8-bit string left the
title blank; `TEXT_SETTER` with UTF-16 works (X).

**The strip is 640 px.** The stock strip item `0x60e161b0` has a 720-wide rect, but its image (resource 4153) is
640 px and the item doesn't stretch it. Text draws fine past x 640, so nothing clips the panel; its rect is 800 x 600.
A second item covers x 640..719 with the same image: the stock descriptor word for word, with id `0x303` and rect
640,439,80,42 (X: full width, as Color Creator). The descriptor's image list is at +56 (`0x60e15e04` =
{`0xffff`,0,7,0,7,0,4153,0}), not +12.

**Built (om-emu RAM pokes, run-time addresses; see §19 for where they moved and why this space is om-emu only):**

| What | Where |
|---|---|
| `premf_ctor` (§16 plus palette / draw calls and `premf_build`), 94 B | `0x603f8d00` (hash entry `0x60df5214` -> here) |
| `premf_enter` (`showpanel(240, 1)`), `premf_build` and its item table, 648 B | `0x603f8e00` |
| items: strip, strip x 640, Exit, Set, title | table `{descriptor, kind 0 plain / 1 string id / 2 wide text, argument}` |

`premf_goto` moved to `0x603f831c` when the enter hook left `premf_state.s`.

**Next: the bar and marker.** The design (§12) reuses the live-view distance bar, so this means `hud_dof`'s renderer: an
RLE bitmap built at run time into a `scheap_phyalloc` buffer and handed to an image item with `SetHandle`. Its code
is not in the stock image, so this needs om-emu booted on our patched main (`--main`, as the `om-emu-e118-l6n`
config) with the PreMF pieces built into the patch. That is where the prototype moves from scratch pokes to a
source file.

**Correction (§19):** `0x603f8128..0x603f8800` is the L6 blob's sec1 tail, and `0x603f8800..0x60411000` is the
sec1→sec2 gap, which the camera does not load at boot (notes/22). om-emu loads it, so it serves the prototype only.

## 19. Step 5: the distance bar and target marker on the screen (2026-12-18; om-emu E118 + L6n, RAM pokes only = X, code = D)

The Preset MF screen now shows the live-view distance bar (labels, focus box, depth of field, as last drawn) and a
**target marker**. The marker is 3 px wide and the full height of the bar, in palette entry 47 (229, 255, 0), the
colour of the stock bars' end arrows. It sits at the saved distance (X; `build/premf-marker.png` at 3 m,
`premf-marker-inf.png` at infinity). MENU returns to live view with its own bar and no marker. The half-press
afterwards is clean (X).

**om-emu on our patched main.** The bar's code is ours, so om-emu now boots `build/L6n-ph2/main.decoded.bin` (the
`om-emu-e118-l6n` config; patched main sha256 `dd2f81b0…`, as flashed). The L6n bar draws in om-emu's live view
after the first half-press (X).

**Where the prototype lives.** §16–18's pokes at `0x603f8130..0x603f8f00` worked on stock but crashed L6n at its
first half-press. The fault was in `CreateInstance` reading `0x020001f8`, and the same build without the pokes did
not crash (X). `0x603f8128..0x603f8800` is the L6 blob (`build_and_patch.py`: `BLOB_BASE`, `TAIL_END`). Beyond it,
`0x603f8800..0x60411000` is the sec1→sec2 gap, which is **not loaded at boot on the camera** (notes/22). om-emu loads
the whole image, so the gap stays usable for om-emu tests: still `0xff` after 40 minutes' running, apart from our
pokes (X). The prototype moved up by `0x1000`:

| What | om-emu address |
|---|---|
| panel case + descriptor | `0x603f9130` |
| state descriptor and tables, `premf_menu`, `premf_goto` | `0x603f91b8`, `0x603f9308`, `0x603f9330` |
| test route (parent 4 copy) | `0x603f9340..0x603f9ae0` |
| `premf_ctor` | `0x603f9d00` |
| `premf_enter`, `premf_build`, `premf_xt`, `premf_colour`, items | `0x603f9e00..0x603fa18c` |

Where it goes on the camera is a separate space question.

**The bar on our panel.** `premf_build` repeats `hud_update`'s widget loop on panel 240, with `hud_dof`'s own state
(P + 7360) and data: the 12 `hud_items`, `create_hud_widget`, `SetHandle` / `SetText8013`, then `render` and
`set_vis_all`. It stores our panel in `S_PANEL`. `hud_update` runs only on Panel 10 (vtable check), and back there
`S_PANEL` no longer matches, so it rebuilds its own widgets with no extra code (X). Nothing is drawn if the bar has
no buffers yet (`S_BUF` = 0: the bar hasn't run since power-on) or the state has no `HUDB` magic. The bar keeps
live view's position (x 160..560, y 398), just above the bottom strip.

**Preset MF fields** follow `hud_dof`'s block. P + 7360..8015 is free (`probe_guievt.s`); the plugin markers start
at P + 8160.

| Offset (from P + 7360) | What |
|---|---|
| +124 | `PMF1` once set up this boot (`hud_dof` zeroes only +0..+123) |
| +128 | saved distance, u16 in the lens's 5 mm units, `0xffff` = infinity (set to infinity on first use) |
| +130 | target while the screen is open (= saved on entry) |
| +132 | marker x on the bar, `0x10000000` = none (set by `premf_xt`, cleared by `premf_menu`) |

In the real build, `hud_dof`'s once-per-boot zeroing could cover these fields if 0 means "no marker" and
"infinity", which saves the separate magic.

**The marker is drawn into the bar's bitmap.** `premf_colour(d0 = x, d1 = row)` returns 47 for x in xt-1..xt+1 and
otherwise jumps to `colour`. `mdr` still holds `render`'s return, so `colour`'s `retf` goes straight back.
`render`'s two `call colour` (`0x60d94e45`, `0x60d94e60`) are repointed to it in om-emu RAM. The real build would add
the test to `colour` itself, or call through a pointer. `premf_xt` converts the target to mm (×5; `0xffff` → `-1`)
and calls `pos_of`. It needs a 4-byte frame of its own, because `pos_of`'s call writes the return slot at `(sp)`.

Prototype sources (scratch): `premf_screen.s`, `premf_state.s`, `premf_ctor.s`, `premf_panel.s`, `build_all.sh`,
`poke_all.sh`, `afbar_route.mjs`, `marker_poke.mjs`.

**Next:** the main dial moves the target along §12's stops (`premf_xt`, then `render` and `SetHandle`); OK saves it
(+128) and MENU leaves it; a readout of the target ("3.5 m", "∞"); then the half-press through `hud_hook`.

## 20. Step 5: the main dial, OK and MENU (2026-12-18; om-emu E118 + L6n, RAM pokes only = X, code = D)

On the Preset MF screen the main dial moves the target marker along §12's stops, OK saves the target, and MENU leaves
without saving (X; `build/dial-3m.png`, not committed):

| Test (om-emu dial steps) | Result |
|---|---|
| from infinity, 1 step farther | stays at infinity |
| 1 step nearer, then 11 more | 30, 25, 20, 15, 12, 10, 8, 7, 6, 5, 4, 3.5 m |
| OK | saved 3.5 m, back to live view with its own bar, no marker |
| back in | target starts at the saved 3.5 m |
| 3 steps nearer (2 m), MENU | saved still 3.5 m; back in at 3.5 m |

No faults, and the half-press afterwards is clean (X).

**Event codes in 0x0205** (seen in `hud_hook` before the filter, X): main dial `0x9032`, sub dial `0x9031`, OK
`0x900c` (press) / `0x900d` (release), MENU `0x900e`, INFO `0x9014`. In SS_REC all four (dial, sub dial, OK, MENU)
go to handler 5 in child 2 (`0x60ccd287`, the key passer). It hands the code to a controller object at
`*(0x615f7724)` (`0x50c40d8e`), not to the panel.

**Where the direction is.** The message (`0x6123671c` here, on the GUI task's stack) carries no direction when it
is made (`GESetEvent [0x9032] [0x0]`, the same bytes for both ways, X). `guiEventFilter::changeEventMainDial`
(`0x50ccb74d`) reads the dial count and writes the direction to **message +12**: -1, 1, or 2 for a fast turn (log
`changeEventMainDial number=%d`). om-emu's
`detents: +1` comes out as -1 (nearer) and `-1` as +1 (farther); the camera's physical direction is to check.

**The handler gets no message.** The dispatcher calls handlers with `a0` = the machine, `d0` = the code, and its own
`d1` / `a1` (0 and 1 here; X: reading `(12,a1)` faulted at address `0xd`). The message pointer sits at `(32,sp)` on
handler entry: the slot where the dispatcher saved its caller's register (X, both directions). The prototype reads
it there and acts only if the message's first word equals `d0`. The real build should not rely on that: `hud_hook`
already reads `(a3)` (the message) before the filter, so it can store the pointer in the state for our handler.

**Built (om-emu, run-time addresses):**

| What | Where |
|---|---|
| SS_REC copy: 24 handlers (22 `premf_dial`, 23 `premf_ok`) | `0x603f91b8` (handlers `0x603f9200`, index `0x603f9260`) |
| child 5's column: `0x9032` -> 22, `0x900c` -> 23, MENU -> 20, the rest as §17 | index table |
| `premf_menu` / `premf_ok` / `premf_goto` | `0x603f9310` / `0x603f9338` / `0x603f9358` |
| test route (parent 4 copy), moved up | `0x603f9400..0x603f9ba0` |
| `premf_dial` and the 31 stops (u16, lens 5 mm units; 62 B) | `0x603f9f95` |

`premf_dial`: target -> the first stop above it (farther) or the last stop below it (nearer). A value between
stops goes to the next stop that way; infinity and 0.25 m are the ends. Then `premf_xt`, `render` and
`SetHandle` on the bar widget. It returns 0 (stay). A fast turn (2) is one stop, as 1. `premf_ok` copies the target
(+130) to the saved distance (+128) when the fields are set up, then exits as MENU (`PostEventToCA(14, 3)`, return
`0x0104`, marker cleared). The lens drive on OK is step 6.

Setup for a fresh om-emu (scratch): `setup.sh T B` (pokes, test route, one half-press so the bar has buffers, and the
marker hook); `pmf.mjs T B` prints the fields; `keys.mjs` takes `md+N` / `sd-N` for the dials (om-emu ids `main` /
`sub`).

**Next:** a readout of the target ("3.5 m", "∞") on the screen; the half-press (take the lens's own distance) through
`hud_hook`; then step 6, the drive on OK.

## 21. Step 5: the half-press takes the lens's distance (2026-12-18; om-emu E118 + L6n, RAM pokes only = X, code = D)

On the Preset MF screen a half-press sets the target to the lens's own focus distance. The marker moves there and
the screen stays open, so OK can save it or the dial can adjust it. The half-press does not move the lens; only OK
will (step 6). Results (X; `build/halfpress-8m.png`, not committed):

| Lens record +12 | Target after the half-press |
|---|---|
| 8000 mm (om-emu's lens) | 8 m: the marker on the bar's focus box; then one dial step nearer = 7 m, OK saved 7 m |
| 1502 mm (written into the record) | 1.5 m (rounded to 5 mm units) |
| `0xffffffff` | infinity |

MENU afterwards kept the saved 7 m. In live view the half-press still reaches the bar as before (X).

**The half-press never reaches the state machine** (`0x9000` is not in SS_REC's codes; §17), so it is taken in
front of the filter. In 0x0205 the half-press is `0x9000` and its release `0x9001`, both seen by `hud_hook` (X).
`premf_hook` sits at the filter's hook site (`0x60bb43dc`, `jmp hud_hook` repointed in om-emu RAM). With panel 240
up (`(0x615f7be0)` = 240) it calls `premf_take` on `0x9000` and swallows `0x9001`. Both leave without the filter,
with `d0` = 1 (consumed), through `hud_hook`'s exit (`0x60d94b37`, which L6l sends on to `arrow_post`, then
`EVF_RESUME`). Every other message jumps to `hud_hook` unchanged. In the real build this test goes at the top of
`hud_hook`, next to the message-pointer store §20 needs.

**`premf_take`**: `LensInfoGet(0)` (0 without an electronic lens, then nothing happens), record +12 in mm; `-1`
gives `0xffff` (infinity), otherwise (mm + 2) / 5, capped at `0xfffe`. Then `premf_xt`, `render` and `SetHandle`, as
the dial. Both functions are in `premf_screen.s` (`0x603fa05a`, `0x603fa08e`); `hook_poke.mjs` repoints the site and
`setup.sh` now runs it.

**Open:**
- **The focus box doesn't follow the ring while the screen is open.** `hud_update` only runs on Panel 10, so the
  bar's white box shows the distance from when the screen opened. A user focusing by eye on the MF ring wants it to
  move. Fix: on the live-view tick (`0xf001`) with panel 240 up, re-read the lens and redraw when it changes (the
  same test `hud_update` makes).
- **Swallowing the half-press in the GUI may not stop the camera app's own S1 (AF, metering).** To check on the
  camera, with §12's open question about a stuck S1 state.
- **Physical dial direction** (§20).

**Next:** the focus box following the ring, the target readout ("3.5 m", "∞"), then step 6 (the drive on OK).

## 22. Step 5 + 6: the lens drive on OK, and the whole prototype as a camera RAM test (2026-12-18; om-emu = X, code = D)

**OK drives the lens.** `premf_ok` saves the target, then, with an electronic lens (`LensInfoGet(0)` != 0), posts
one async DST_ABS request exactly as the U_SHELL `lens focus` handler does (`0x60155b40..0x60155b61`, D):
`alloc(96)` (`0x6016cf69`, `call [d2,d3,a2],28`, returns `a0`), {callback `premf_done`, 0, u16 3, u32 mm},
`post` (`0x6016a696`, `call [a2,a3],12`). mm = target x 5, or `0xffffffff` for infinity; the post divides by 5
again for the lens (§8). `premf_done` (called by the done-handler with `calls`, `a0` = the request) frees it
(`0x6016d02c`, `call [d2,d3],20`) behind an 8-byte frame. The GUI task never waits.

om-emu can check only up to the post: E118 there has S-LENS, not the lens driver, so the request pool
(`0x6182dd20`, base `(0x6182dd1c)`) is never set up and `alloc` returns 0 (error `0x14009004`). Probes (X): `premf_ok`
reached the alloc with 96 and 4000 mm for a 4 m target, got 0, and left cleanly through MENU with the target
saved. On the camera the pool is the shell's, which step 1 used.

**The marker only on panel 240.** P is not cleared at boot, so before the first visit `premf_colour` would read
garbage. It now draws the marker only while `(0x615f7be0)` = 240. It may use `d1` because both of render's call
sites set `d1` from `d2`, and it restores it before `colour` (X: no marker in live view before or after a visit).

**The camera RAM test.** The gap is not boot-loaded, but RAM test 2 already ran code there after `memload`
(notes/22), so the prototype can run on the camera without a flash. Six slices (`build/premf-ram`, gitignored; made by
scratch `mkslices.mjs` from an om-emu that ran `setup.sh`). Each image sector was checked against the flashed L6n
main (`build/L6n-ph2/main.decoded.bin`): only these bytes differ.

| File | Where (uncached) | Bytes | What |
|---|---|---|---|
| PA | `a03f9000` | 5120 | the gap: panel case and descriptor, SS_REC copy + handlers, the AF bar's route copy, ctor, screen |
| PB | `a0df5200` | 512 | object factory slot `0x60df5210` = {`0x60f0`, `premf_ctor`} (5 B differ) |
| PC | `a0df5c00` | 512 | panel jump table slot 240 (`0x60df5d88`) -> `premf_case` (3 B) |
| PD | `a0f39a00` | 512 | GUI parents 2 (SS_REC, `0x60f39ab8`) and 4 (the AF bar, `0x60f39ac0`) -> our copies (6 B) |
| PE | `a0d94e00` | 512 | render's two `colour` calls -> `premf_colour` (6 B) |
| PF | `a0bb4200` | 512 | the GUI event filter's hook site -> `premf_hook` (4 B), last |

**Dry run (X).** A fresh om-emu boot with these six slices written and nothing else:
- the screen opens from the AF bar's INFO;
- the dial steps the target (infinity -> 20 m in 3 steps);
- a half-press takes the lens's 8 m, and one more step gives 7 m;
- OK saves 7 m; MENU after two more steps keeps 7 m;
- live view shows no marker, before or after;
- no fault.

**The batch** (the user runs it; dev card in D: with PA..PF at the root, U_SHELL enabled):
1. L6n as flashed, an electronic lens (a clutch ring, if any, **forward**), AF mode **MF**, Wi-Fi on. Open the Menu (as notes/22).
2. One connection:
   ```
   python cc_profiles/ushell.py "file memload PA a03f9000 5120" "file memload PB a0df5200 512" "file memload PC a0df5c00 512" "file memload PD a0f39a00 512" "file memload PE a0d94e00 512" "file memload PF a0bb4200 512"
   ```
   Each status should read `0x0000`.
3. Leave the Menu. Open playback and come back, and open and close the Menu once more: the hook site and `render`
   run all the time, and `memload` writes through the uncached alias, so stale I-cache lines must go (notes/16b).
4. Half-press once in live view (the bar needs its buffers before the screen can show it).

**The test** (SCP -> the AF mode cell -> OK opens the AF bar -> **INFO** opens Preset MF; the test route, not yet
the real entry):

| # | Do | Expect / note |
|---|---|---|
| 1 | open the screen | title, Exit MENU / Set OK, the bar with the marker at infinity |
| 2 | one dial click each way | which way is nearer (om-emu can't tell) |
| 3 | focus near by hand, half-press | the marker jumps to the focus box; note any AF, beep or metering, and whether the next half-press is normal |
| 4 | a few clicks, OK | back to live view; **the lens moves to the target**; a half-press puts the bar's box there |
| 5 | open again, change, MENU | starts at the saved distance; MENU leaves it and does not drive |
| 6 | dial to infinity, OK | the lens goes to infinity |
| 7 | after the test | playback, a shot, Color Creator: as before |

If the marker never shows or a half-press on the screen does nothing, the I-cache is the first suspect (step 3 again).
A power cycle removes everything. The dev card's PA..PF are left for the user to delete.

**Result (X, 2026-12-18, the camera, L6n flashed; lens not recorded): PASS.** The six memloads all read `status = 0x0000`
(PA needed one retry, as RM did in RAM test 2; log `build/premf-ram/ushell-run1.log`, gitignored). The user
reported that every check worked: the screen, the dial, the half-press taking the lens's distance, **OK driving
the lens to the target** (and to infinity), MENU leaving without a drive, and the camera as before afterwards.
This is the first time the lens drive has run from patch code on the camera, and the first run of the screen,
state and hook on the camera. **The dial turned the wrong way** (the user). `premf_dial` now negates message +12 (`not`, `inc`), so on the camera a
clockwise turn should move the marker right, towards infinity. om-emu dry run on a fresh boot with the rebuilt slices
only (`build/premf-ram2`): om-emu `md+1` now stays at infinity, `md-1` x3 reaches 20 m, then the half-press and OK
work as before (X). Only PA and PF changed (`premf_hook` moved 4 bytes to `0x603fa070`); PB..PE are the same. To
check on the camera.

**Next:** the real way in (PreMF as the AF list's sixth record, with its own storage, the MF icon and a label, in
place of the AF bar's INFO route); then the rest of step 6 (drive on selecting PreMF, power-on, lens attach); then
camera placement with the space findings, for a flash.

## 23. After the camera test: layout, half-press, power (2026-12-18; om-emu E118 + L6n = X, code = D)

**Bottom bar (the user's mock-up 2).** All controls in one row at the bottom: Exit MENU at the left,
`@A01D@Distance  @A020@Lens` (the dial icon, then the half-press icon) in the middle, Set OK at the far right (x 616).

**Half-press with an unknown distance.** On the camera a half-press on the screen always took the target to infinity
(the user). The handler now leaves the target alone when the lens's distance reads as unknown, instead of treating
that as infinity. Why the camera's lens reported no distance there is still open (om-emu's stand-in lens gives 8 m).

**Power switch (on hold, the user).** With the screen open the camera does not turn off; it must be left first (the
user). E118's event map is at `0x60de19b8` (D): `0x9033` (`EVT_KEY_POWER_ON`, the switch moving) is index 2,
`0x903f` (`EVT_KEY_POWER_OFF`) index 3. The AF bar handles `0x9033` (handler 58: `PostEventToCA(14,3)`), SS_REC does
not, so our state dropped it. Our state now has its own code list: the 35 stock codes + `0x9033` and `0x9030` (the
mode dial), both routed as MENU (the list at `0x603fa400`, its index rows at `0x603fa530`). Posting `0x9033` from the
screen now returns to live view (X), but om-emu's power switch still leaves the screen up, so the switch reaches the
state as some other message, not yet captured: om-emu ends the session as it powers off.

Staged as `build/premf-ram4` (gitignored, not yet on a card): PA is now 5632 B (`file memload PA a03f9000 5632`);
PB..PF as before. Superseded by §24's AF-mode build before any camera run.

## 24. Step 4 for real: PreMF as the sixth AF mode (2026-12-18; om-emu E118 + L6n, RAM pokes only = X, code = D)

All in a second patch block, `premf_af.s`, linked at `0x603fa600` after the screen's code, plus tables placed after
it at load (`premf_af_poke.mjs`); up to `0x603fb500` in all.

**The setting.** The AF mode is group 290 (§10): a descriptor at `0x603ad020` (+4 records, +8 values, +12 byte
count), records of 5 x 64 B at `0x6039fa20`, each holding its members' values. The members come from 34-byte rows
`{u16 group, u16 member[16]}` (`0x60346520`, 95 rows, found by `0x602a6b22`); 290's row at `0x6034671e` lists
290, 290, 1019, 1024, then **2000, which ends the list** (it is not a member: a member written there is skipped, X).
PreMF adds member **2001** in place of that 2000 (`0x60346726`: `{2001, 2000}`; writing at `0x60346724` overwrote
1024 and made 2001 follow the tracking value, X). Our records are the five stock ones copied plus
`{1, 0, 0, 1}` (raw 290 = 1, MF, with the flag 2001 = 1: §10), the values `[0,1,2,3,5,9]` (9 = PreMF, as E143), and the
descriptor's +4/+8 point at the copies with +12 = 384.

Setting 2001 does not exist in the store, so the getter and setter wrappers are hooked (`0x602d6bcd` -> `premf_get`,
`0x602d6c2e` -> `premf_set`, D): id 2001 reads and writes one byte, `premf_flag`; every other id re-runs the stock
code they replaced and goes on (`0x602d6bd2`, `0x602d6c35`). om-emu's `prop_get` stand-in passes these ids to the
native code, so the hooks run there too (X). Choosing P-MF gives group 9 and flag 1; any other mode clears the flag
(X). **The flag is RAM only: PreMF comes back as MF after a power cycle** (next to fix).

**The bar.** Key 11's item lists (`0x60f64184`: +4 icons A, +8 icons B, +12 n, +36 labels, +40 n; rows of 12 B
`{u32 value, u16 kind 3 image / 4 string, u16 id, ptr}`) are copied with a sixth row each: image 4400, string 3300.
Setting 290's own icon lists (`0x60f6c6f4`) and the SCP's short names (`0x60f9f278`, the three `{ptr, 7}` records in
`0x60f9f400..500` -> 8) are extended the same way; neither changed anything visible, but they keep the lists
consistent.

**Images and strings without touching the stock tables.** The image lookup `0x60bc57a3` (a0 = table + 4 x id; the
only reader of the table, D) is hooked: 4400 and 4401 return our own entries (records `{0x0e, w, h, 8, 0, size,
bitmap}` with RLE type 3 bitmaps, uncached pointers), anything else the stock lookup. GetString `0x60bc57e0` is
hooked in front of L6's `osd_name_hook` (`0x605f6440`): 3300 = "Preset MF@A028@" (the INFO hint), 3301 = "P-MF".

**The icons** are drawn from scratch (our own bytes): the bar's P-MF, 50 x 38, white with grey anti-aliasing and an M
with sloped sides (image 4400), and a thin P-MF for the SCP, 64 x 48, in the SCP's thin font colours (image 4401).

**The SCP cell** is an image item (descriptor `0x60ec3cc4` = {mode 2, count 5, list `0x60ec0b7c`}, entries
`{ffff,0,7,0,7,0,image,0}`: 3330, 3327, 3329, 3331, 3328). Its index comes from a code no table maps PreMF to, so
the list is copied with a sixth entry (4401) and the item's set-index function `0x60cd8fa0` (about 700 callers) is
hooked: when the item's list (+136) is our copy and the flag is set, the index is 5. Every other call costs one
compare (X: P-MF in the cell; C-AF+TR shows the stock image again).

**The top-left icon of the bar screen** (descriptor `0x60f03204`, list `0x60f02608`: 406, 407, 405, 408, 399). Its
1-based code is 0 for a mode the stock table lacks, and 0 hides the icon before the list is used (`0x60c53a6c`, D).
The list is copied with a sixth entry (4400); a hook at `0x60c53a6c` turns code 0 into 6 while the flag is set, and
otherwise hides as stock (X: P-MF shows; C-AF+TR as stock).

**INFO only on P-MF.** The AF bar's INFO now goes to `premf_info` instead of straight to the screen. It opens the
Preset MF screen only when the flag is set **and** setting 262 is 290 (the bar showing is the AF mode's; inferred
from the values seen there, I); otherwise it jumps to the stock INFO handler (`0x60cb7ddd`) with the registers it
came in with. X: P-MF highlighted -> `0x0205`; another AF mode, or the ISO bar with PreMF set -> stock (`0x0403`).
The test route (INFO with Color Creator -> the screen, §22) is removed; Color Creator's routing matches stock (X).

**Revised: PreMF kept by the stock store (same day).** Member 2001 and its RAM byte are gone. PreMF is now the
record `{290 = 1, 1019 = 1, 1024 = 0}`: MF with the S-AF+MF flag set, a combination no stock record makes (S-AF+MF is
`{0, 1, 0}`), so the group read tells them apart and both values sit in the camera's own settings store (1019's byte
at `0xa1b526d3`, X). No getter or setter hooks and no member-row edit any more; `premf_on` (raw 290 = 1 and
1019 = 1, through the stock getter `0x602d6bc4`) replaces the flag in the three hooks. Every direct stock read of
1019 (`0x60afcd4c`, `0x60afcdf6`, `0x60afce3b`, `0x60afd093`, `0x60b46f62`, `0x60b4ac7d`, D) saves or restores
290 / 1019 / 1024 together; the `mov 1019,d1` sites are line numbers passed to an allocator, not reads. The AF
system may still read 1019 through a table (not checked): to watch on the camera in MF. Fresh boot (X): P-MF ->
1, 1, 0, group 9, the SCP cell and bar icon show P-MF, INFO opens the screen; S-AF+MF -> 0, 1, 0, group 3, INFO
stock; MF -> 1, 0, 0, group 2; P-MF again -> group 9; C-AF+TR -> 2, 0, 1, group 5. om-emu keeps no settings over
a power cycle on E118, so survival is for the camera to show. **The distance is still in patch RAM.**

**Still to do:** keep the preset distance across a power cycle; new slices (PA grows to `0x603fb500`, plus the hooked and edited
stock sectors) and a camera RAM test; the rest of step 6; the power switch (on hold).

## 25. The screen's half-press runs AF (2026-12-18; om-emu E118 + L6n, RAM pokes only = X, code = D)

**Why the camera's half-press gave infinity.** `premf_take` read the lens record's distance (+12) on the half-press
and swallowed both the press and its release, so AF never ran; the lens reads -1 until AF has run (notes/29), which
§23's fix now keeps out. In PreMF (MF underneath) a half-press would not run AF anyway.

**Now (the user: AF on the screen, the result becomes the distance):**
- `premf_enter` switches the AF mode to S-AF (290, 1019, 1024 = 0) through the bar's own member write `0x602a6050`
  (`0x602d70dc` posts the property notice, then the setter `0x602d6c17`), and sets `premf_saf`.
- The half-press (`0x9000`) is no longer consumed: `premf_hook` passes it to L6's `hud_hook`, which runs the stock
  event filter for every message and only draws on panel 10, so the camera app gets it as in live view.
- The release (`0x9001`) first runs `premf_take` (the distance AF left the lens at), then goes on as well.
- `premf_exit`, our state's child-5 exit hook (its slot in `ss_exit` was 0), writes PreMF back (1, 1, 0) when
  `premf_saf` is set, whichever way the screen is left (MENU, OK, the power switch's `0x9033`, the mode dial).

X (fresh boot): the screen sets group 0 (S-AF); after a half-press the marker is at the stand-in lens's 8 m; MENU
and OK each leave group 9 (PreMF). om-emu does not model AF: a half-press in live view in S-AF posts no lens request
there either, so whether AF runs from the screen is for the camera to show. **If the camera is switched off with the
screen up and the exit hook does not run, S-AF is what gets saved** (the power-off issue, on hold).

Layout: the screen code grew to `0x603fa414`, so the state's code list moved to `0x603fa440` / `0x603fa570` and the
AF block to `0x603fa700` (its tables now end at `0x603fb5e0`); `build_all.sh` checks the screen's end.

## 26. The preset distance in the settings store (2026-12-18; om-emu E118 + L6n = X, code = D)

**How the store is built (D, X).** A setting's table entry (`0x603c612c + 4 x id`) is {u16 descriptor, u16 index}.
The descriptor is (property << 4) | type: bits 0-2 the element size (1, 2, 4), bit 3 signed. Properties are arrays:
the table at `0xa1be81f4` (8 B each: +0 the descriptor, +2 the element count, +4 the object) - read by `0x60076bc6`
(d0 descriptor, d1 index, a0 object or 0; `call [d2,d3],12`), written by `0x60076c9d` (the same plus a1 = value;
`call [d2],28`), which is what the setter `0x602d6c2e` ends in; the write stores the object and a second copy
(`0x6008095d`). Ids can share a property: 290 is `0xc02`[1], and the movie AF mode 25, 537, 291 and 540 are its
elements 0, 2, 3, 4 (these change with the mode dial, X). 1932 properties have objects; only 666 hold settings.

**Where the settings live.** Every settings property is packed, with only 1-3 byte alignment gaps, into one arena
from `0x61b3cac8` (X). The store handles `0x61b3cac0` + 128 KiB as one block: `0x6007654f` passes exactly that
address and size to `0x6007676b`, `0x600763fc` clears its header, and `0x60076b60` classifies addresses by that range
(D). The AF mode (290, 1019, 1024) is in it, and it survives a power cycle on the camera.

**The slot: property `0xe22`, element 3** (u32 at `0x61b5297c`, inside the block). `0xe22` has 5 elements; settings
name only 0-2 (851, 852, 853); the only direct loads of its descriptor `0xe224` (`0x6055605a`, `..65`, `..71`) read
elements 0, 1, 2 (D); elements 3 and 4 were 0 at mode-dial positions 0-7 (X; om-emu stops at position 8, the movie
position, on an SCPU command it does not model). Other spare elements (`0x919`[2,3], `0xed0` / `0xed1`[6..9],
`0xf63`) are fallbacks; `0x8f2`[0] = 2000 and `0x981`[0] = 540 hold defaults, so something uses them.

**Use.** The value is `0x504d0000 | distance` (5 mm units, `0xffff` = infinity): "PM" in the top half, so the zero of
a fresh camera or anything foreign reads as infinity. The screen's entry reads it through `0x60076bc6` into
`S_PMF_SAVED`; OK (`premf_ok`) writes it through `0x60076c9d` as well as to `S_PMF_SAVED`. X, fresh boot: the element
0 -> the screen at infinity; 4 dial steps and OK -> `0x504d0bb8` (15 m); reopened at 15 m; 2 steps and MENU -> still
15 m. om-emu cannot keep settings over a power cycle on E118, so the camera has to show that the distance comes back.

Open: whether a stock "settings changed" step has to run for the save to happen at all (the bar also calls
`0x602d70dc`, which writes the changed setting's id into property `0x8b5`; our element has no id). If the distance
does not survive while the AF mode does, that is the first thing to look at.

## 27. The power switch on the screen, found (2026-12-18; om-emu E118 + L6n = X, code = D)

**om-emu as a test.** om-emu does not model the E-M5 II's power-off (`power_runs` needs facts E118 lacks): the
lever's off runs one step and then the session closes. That one step is enough: its record shows the GUI's move.
Stock live view (`0x0108`), the AF bar (`0x0407`), the SCP (`0x0403`) and the main menu (`0x1102`) each go to the
black screen `0x0104` within the step, on UI_IN `0x0202000c` (`EV_POWER_SW_OFF`) (X). Our screen stayed at `0x0205`:
the camera's bug, reproduced.

**The message.** The debug API refuses once the session is off, so a diagnostic build (om-emu only, not kept) had
`premf_hook` write every message on our panel to the firmware's error log (`0x600241ae`, `0x7e000000 | code`), which
the step's record keeps: at the power-off our screen gets **`0x9734`** (a dial step logs `0x9032`, as a check). The
AF bar's children route `0x9734` to handler 59, `0x60cb7375` = `PostEventToCA(14, 3)` and return `0x0104` (D), what
`premf_menu` does; SS_REC's code list has no `0x9734`, so our copy of it dropped the message. (`0x9033`, §23, is the
switch moving, not the power-off.)

**The fix.** `0x9734` -> MENU (handler 20, `premf_menu`) in our state's own code list, now 38 codes at `0x603fa480`
with its index rows at `0x603fa5b0` (moved up from `0x603fa440` / `0x603fa570` to give the screen room). X, fresh
boot: the power-off from the Preset MF screen goes to `0x0104` like the stock states, and a second diagnostic marker
in `premf_exit` showed the exit hook running in that step, so PreMF is written back before shutdown. To confirm on
the camera: the camera turns off with the screen open, and comes back in P-MF.

## 28. Step 6: when the lens is driven (2026-12-18; om-emu E118 + L6n = X, code = D)

**One rule for every trigger.** `premf_tick` (`premf_af.s`) runs on each GUI message, from `premf_ev`, which the
event filter's hook site now jumps to before `premf_hook`. In live view (panel 10) with the still AF mode in use
(setting 262 = 290; movie has its own AF setting, 25), when PreMF is set and `LensInfoGet(0)` reports an
electronic lens, it reads the saved distance from the store (§26) and posts one DST_ABS request (`premf_drive`,
§22's code moved out of `premf_ok`). A byte, `premf_armed`, stops repeats: the drive sets it once posted, and it
falls to 0 when PreMF, the lens or the still AF mode goes, and on every exit from the Preset MF screen. So:

| Event | Why it drives |
|---|---|
| PreMF chosen in the AF bar or the SCP | PreMF was off, armed 0; drives back in live view, not while the bar's cursor passes (the bar writes the mode as the cursor moves, X) |
| OK on the screen | `premf_ok` only saves; `premf_exit` clears armed, so the drive goes to the new distance back in live view |
| MENU on the screen | the same, to the saved distance (a half-press on the screen may have moved the lens) |
| lens attached | the lens check was 0, armed 0 |
| power-on, wake | armed starts at 0 (wake: only if the lens reads as absent while asleep; to see on the camera) |
| no request free | armed stays 0 and the next message tries again |

No drive with no electronic lens, in another AF mode, in movie, in menus, playback or the AF bar. The clutch is not
checked: with a clutch ring pulled back the lens is in its own MF and a request should do nothing (to see).

**Timing.** The check runs per message, and om-emu shows no timer messages in idle live view (a diagnostic build
logged only inputs, e.g. `0xf001` for Fn3), so after power-on or a lens attach the drive may wait for the first
button, dial or half-press. If the camera shows the same, a half-press in PreMF would start the drive just before
a shot; a lens-ready event is the fix to look for then.

**om-emu (X).** om-emu's E118 has no lens request pool (§22), so `alloc` returns 0 and each check retries; a
probe counts `premf_drive` calls and reads the distance. Fresh boot, setup: S-AF, no calls; cursor onto P-MF in the
bar, none; OK to live view, calls with infinity (nothing saved). With armed set by hand (a posted request): no
calls in live view; the screen at 20 m + OK, calls with 20 m; the screen + a dial step + MENU, calls with the saved
20 m; MF selected, armed 0 and no calls; P-MF again, 20 m. Not in om-emu: movie (mode dial 8 is unmodelled), a lens
attach, the camera's own power-on (the slices load after boot; armed 0 stands in for it).

**Sizes.** state 461 B (the drive moved out), screen 1608 B (end `0x603fa448`, under the code list at
`0x603fa480`), af 3188 B at `0x603fa700`, its tables after it to `0x603fb6e0`.

**RAM-test slices** (`build/premf-ram3`, gitignored, scratch `mkslices.mjs`). The prototype now also edits stock data
and four jump sites (§24), so each edited image sector is its own slice, every one checked against the flashed L6n
main: only our windows differ. 16 slices, in load order:

| File | Where (uncached) | Bytes | What |
|---|---|---|---|
| PA, PG | `a03f9000`, `a03fa400` | 5120 each | the gap: all our code and tables (RAM only) |
| Q0, Q1 | `a0df5200`, `a0df5c00` | 512 | object factory slot, panel slot 240 |
| Q2 | `a0f39a00` | 512 | GUI parents 2 and 4 |
| Q3 | `a0d94e00` | 512 | render's colour calls |
| Q4 | `a03ad000` | 512 | the AF group descriptor |
| Q5, Q6, Q7 | `a0f64000`, `a0f6c600`, `a0f9f400` | 512 | key 11's lists, setting 290's icon lists, the SCP name records |
| Q8, Q9 | `a0ec3c00`, `a0f03200` | 512 | the SCP cell and top-left icon descriptors |
| QA, QB, QC | `a0bc5600`, `a0cd8e00`, `a0c53a00` | 512 | jumps: image lookup and GetString, set-index, icon code |
| PF | `a0bb4200` | 512 | the event filter's hook site -> `premf_ev`, last |

Dry run (X): a fresh boot with only these 16 written: P-MF chosen through the SCP and the bar, the screen from INFO,
four dial steps to 15 m, OK: calls with 15 m in live view; MF and back to P-MF: 15 m; playback and menu round trips;
no fault.

## 29. Camera tests 3-5: the half-press turns things into MF (2026-12-18; camera = C, om-emu = X, code = D)

**Test 3 (`build/premf-ram3`, P-MF = {290 1, 1019 1, 1024 0}) (C).** Selecting P-MF and OK on the screen drive the
lens; the power switch now works from the screen (§27). But a live-view half-press in P-MF ran AF: the camera reads
1019 as "AF on half-press", as in S-AF+MF.

**Test 4 (`premf-ram4`): P-MF on MF's own values.** P-MF became `{290 1, 1019 0, 1024 0}` plus our flag **2001**,
a fourth member of 290's group (member row `0x60346726` -> `{2001, 2000}`, as §24's first version), now kept in
the store: property `0xe22` element 4, "PM" + 0 / 1, read and written by hooks in the getter and setter wrappers
(`0x602d6bcd` -> `premf_get`, `0x602d6c2e` -> `premf_set`; the setting-changed notice skips ids over 1045, D).
The screen's enter clears it with the other members and its exit sets it. C: no AF in live view any more, and
the focus ring works as in MF; but a half-press turned the SCP's P-MF into MF, and on the screen the half-press
ran no AF and the marker went back to the old preset.

**Test 5 (`premf-ram5-diag`): a readout in the P-MF label.** At each message in live view or on the screen,
the label became `D` + one digit each for 290, 1019, 1024, 2001, 1016, 1518, then the group and a count (C):

| When | Label | Reading |
|---|---|---|
| P-MF, before a half-press | `D100100 9` | as set |
| after a live-view half-press | `D100000 2` | the group rewritten as MF (flag 0), 1016 = 0 |
| on the screen, after a half-press | `D100010 2` | **1016 = 1, 1518 = 0**: `startMFsetting` ran from the screen's S-AF |
| S-AF chosen, half-press (with and without a P-MF drive before) | `D000000 0` | no change: neither the drive nor a plain S-AF half-press does it |

**The camera's temporary MF (D).** `startMFsetting` (`0x6076f662`, camera-app method +96, shell command `B25`;
log "startMFsetting()") reads the AF group: MF (2) -> saves 2 in 1518, sets S-AF; anything else -> saves it in
1518, sets **MF**; then 1016 = 1 or 2. `endMFsetting` (`0x6076ec61`) does nothing unless one is active
(`0x6076f047`), else puts 1518 back and clears 1016. Its neighbours `getLensMfMode` / `setLensMfMode` only read and
write setting 599, which stock code sets from a lens property (`0x02021019`): the lens's MF / clutch state, not a
control. What calls `startMFsetting` on the screen's half-press was not found (om-emu models no AF, so it does not
happen there).

**User's decisions (I).** P-MF as the OM-1's: the lens goes to the preset on selection, power-on and lens attach,
the half-press does nothing more, and **the focus ring is inactive**. The screen keeps **real AF**: the half-press
focuses, the bar's marker takes that distance, OK saves it.

**Changes (X, not yet on the camera; slices `build/premf-ram7`, 22, dry run passed):**
- **The flag only clears from a chooser.** `premf_set` ignores 2001 := 0 unless the panel is the AF bar (190), the
  SCP (27) or a menu (211+). X: a stock group write of MF in live view, and the return from playback (which also
  rewrote the group), keep P-MF; choosing MF in the bar clears it.
- **The ring (a candidate).** `api_rec_Exec_Lens_Mf_Drive` (`0x602e8e3b`, its one caller `0x607ac390` from
  `0x608516b5`, which scales a step with floating point) is hooked: in P-MF it returns 0 without driving
  (`premf_mfd`). Whether it is the ring's path or the remote's MF drive is for the camera to show.
- **The screen's AF.** `startMFsetting` is hooked (`premf_mfs`): with panel 240 up it returns 0 and changes
  nothing, so the screen's S-AF stays for the half-press; elsewhere the stock code runs. X: called with the
  screen up, 7 steps, S-AF and 1016 unchanged.
- The `D…` readout is still in the label for the next test.

## 30. Camera tests 6-8: AF on the screen still missing (2026-12-19; camera = C, om-emu = X, code = D)

The prototype's source is now in `cc_profiles/premf/`.

**Test 6 (`premf-ram7`) (C).** P-MF now survives the half-press and playback (§29's chooser rule). The focus ring still
moves the lens: `api_rec_Exec_Lens_Mf_Drive` is not its path. The screen's half-press runs no AF, but it does take the
lens's distance: after S-AF in live view, opening the screen and half-pressing moves the marker to the subject. So
**focus in S-AF, open the screen, half-press, OK** already sets the preset by AF.

**Test 7 (`premf-ram8`) (C): no AF.** It called `0x60b939c5` on the press and `0x60b93c2c` on the release, as the stock
AF Fine Tune state does. That was a misreading: they are `startCtrlReleaseSubAppModuleRelease` / `endCtrlRelease...`,
and the log strings say AUTO_RELEASE_ENABLE / DISABLE. They allow the camera's automatic release; they start no AF.
The flag is `0x61983c58`. X: opening the SCP clears it, it stays 0 through the AF bar, live view sets it again.

**Test 8 (`premf-ram9`) (C): no AF.** Auto release on for as long as the screen is open (enter / exit hooks; X: the flag
is 1 there). So auto release being off is not the (only) reason.

**Image stores removed.** The builds up to ram8 kept `premf_saf`, `premf_armed`, `premf_req` and the test readout inside
our code block, i.e. CPU stores into image RAM, which notes/22 rules out. No crash was seen. ram9 keeps two bits in the
`.bss` byte `0xa1c18afa` (bit 0 armed, bit 1 S-AF to undo; no direct reference in the image) and drops the readout; X: no
byte of `0x603f9000..0x603fc000` changes in use. Branch `flash-ext-loader` uses the same byte as its latch: one must move.

**Seen on the way:**
- The GUI task looks keys up in a table per state (`0x60ba4554`; notes/42). In live view the half-press goes to
  `0x60dc9068` (handler `0x60ba3bb4`), in AF Fine Tune to `0x60dd5590` / `0x60dd57c0` (`0x60b98c34`), on our screen to the
  menus' `0x60dccfcc`: event 4, no handler (X). Not shown to be what stops AF.
- `startMFsetting`'s GUI caller is `0x60b9b63f`, which toggles the temporary MF.
- The AF bar applies a mode with the same member writes and notices as `premf_enter`, then 65, 924 (1 for the C-AF modes)
  and sometimes 15260; it never calls `api_rec_Control_Focus` (`0x602e3ead`) (X).
- The focus sequence copies its ring action (`set_ring_action`, `0x60223241`) from property `0x98b1`, setting 978. It is 4
  in every AF mode (X); what the values mean is not known.
- om-emu runs no AF in live view either, so it can't settle this. The camera's `fcs seq hist` may (output over U_SHELL
  not tried).

**Next (the user's go-ahead): P-MF on S-AF's values** (290 = 0, 1019 = 0, 1024 = 0, flag 2001 = 1), nothing else changed.
AF did run on the screen in test 3, when P-MF was raw MF with 1019 = 1 (AF allowed), and not once it was plain MF: the
half-press may use the mode from before the screen opened (I). S-AF should also leave the ring dead. The cost: a live-view
half-press runs AF and moves the lens off the preset until that is blocked without blocking the shutter
(`api_rec_Judge_Af_Enable`, `0x602e899a` on, is a candidate, not tried).

## 31. Camera tests 9-12: P-MF holds the preset (2026-12-19; camera = C, om-emu = X, code = D)

P-MF is now S-AF's own values (290, 1019, 1024 = 0) plus the flag 2001 = 1.

| Test | Build | Result (C) |
|---|---|---|
| 9 | `premf-ram10` | the screen's half-press **runs AF**, OK saves that distance; in live view the half-press also runs AF and loses the preset |
| 10 | `premf-ram11` | live view still runs AF; its AF icon says S-AF |
| 11 | `premf-ram12` | the icon is right, the **focus ring is dead** in P-MF; live view still runs AF |
| 12 | `premf-ram13` | **the live-view half-press leaves the lens on the preset** |

So §30's guess was right: the screen's AF needs a mode that has AF. Its candidate `api_rec_Judge_Af_Enable` was not needed.
The user also tried the full press, AF on the screen with OK, S-AF and the AEL/AFL button on `ram13`: no faults (C).

**Where the half-press decides (D).** The focus task (dispatcher `0x6046c9b1`, state pointer at `0xa1c1ce60`) takes a
snapshot of the settings (`0x6047d4d0`) before a half-press. The handler, `release_ready_start` (`0x60471ff2`), picks
its branch from two of the bytes:
- `+6`, the AF mode (setting 25): 0 S-AF, 1 MF, 2 C-AF;
- `+5`, the lock byte (setting 65, property 35937): 1 makes S-AF and C-AF start no AF on the half-press. It fits the
  stock AEL/AFL mode 3, where AF sits on the AEL button (I).

S-AF with `+5` = 0 goes to `0x604721f5` (AF); MF, or S-AF with `+5` = 1, to `0x604723c8` (no AF). The focus ring is only
switched on when `+6` or `+7` says MF (`0x6047bd10(256)`), so S-AF with the lock byte set is what P-MF wants: no AF and
no ring.

**The hooks.**
- `premf_lock` at `0x6047d4f0`, where the snapshot stores `+5`: 1 in P-MF, else the setting's own value. Stills only
  (setting 262 = 290; wrong, see §32). Setting 65 itself is not written. On the Preset MF screen the flag is off, so AF runs there.
- `premf_judge` at `0x6047e226`, in the release judgement (`0x6047e20a`): P-MF may release without focus, as MF may.
- Five more live-view icon descriptors (`0x60e888d8`, `0x60e89194`, `0x60e8a5b8`, `0x60eb3504`, `0x60eb96b8`).

**Check in om-emu (X; `locktest.mjs`).** om-emu never runs the focus task, so the snapshot, the judgement and the handler
are called directly on a state of our own. The handler waits for the AF engine and never returns there, in any mode;
probes show the branch it took.

| Mode | `+5` | `+6` | Branch | Release without focus |
|---|---|---|---|---|
| S-AF | 0 | 0 | AF | no |
| MF | 0 | 1 | no AF | yes |
| P-MF, live view | 1 | 0 | no AF | yes |
| Preset MF screen | 0 | 0 | not run | no |

**Tried and dropped.** Answering 0 from the `fca` check `0x60412f0c` (`ram11`): the task then starts AF itself. Setting
the mode byte of the engine packet (`0x6047c757`, `ram12`): AF has been chosen by then. The old hook on
`api_rec_Exec_Lens_Mf_Drive` is gone too: it is not the ring's path.

**Open.** The AEL/AFL button's `lock_start` (`0x6046d1d0`) is not hooked; no fault was seen with it on the camera. The
P-MF icon hides during a half-press, where MF's stays (X; cosmetic). Power-off, power-on and a lens change need a flashed
build, so the code has to move out of the gap first (notes/31).

**The SCP icon redrawn (`premf-ram14`; X, not yet on the camera).** On the camera the thin P-MF looked finer than the stock
text (C). Stock strokes sit on whole pixels: verticals 2 ink pixels plus a faint edge, horizontals 2 full rows. Ours
were 1.9 px wide and fell between pixels. The new `pmf_thin.rle` follows the stock weights; nothing else changed.

## 32. Fixed: P-MF stopped working after another settings bar (2026-12-19; om-emu = X, code = D)

Setting 262 is the setting whose bar was **last open**, not "stills". After the flash, drive or ISO bar, `premf_lock` and
`premf_tick` took P-MF for movie: the half-press ran AF and the lens was no longer driven to the preset. Seen in om-emu
(262 = 17 after the flash bar: lock 0); the camera tests always came straight from the AF bar, so it did not show there.

Both now use setting 44, as the stock choice of AF bar does (`0x60ccd9dc`: 0 -> 290 or 537, else 291 or 540, the movie
ones). Same steps after the fix: 262 = 17, 44 = 0, lock 1 (X). `premf_info` keeps 262, which is right there: it asks which
bar is open. `ram13` / `ram14` still have the fault. Not checked: movie mode itself (om-emu has no movie dial position).

**Towards the block.** With all of P-MF's table edits back at stock and the replacements of notes/31 in their place, the
bar, the SCP cell, the live-view icon, the Preset MF screen, the lock byte and the way back to S-AF all worked as before (X).

**In the block (2026-12-19, X).** Preset MF and the distance bar now run from one loadable block; build, sizes and the tests with
the block missing or damaged are in notes/31 ("Built"). The camera RAM test of this version passed the same day.

**Flashed (L6o, 2026-12-19): PASS.** Preset MF works from flash, and the saved distance is restored after power-off and on, so the save
slot (§28-29) and the drive at power-on are proven on the camera. Details and what is still unreported: notes/31 "Built".

## 33. P-MF and the Fn lever (2026-12-19; issue 4; om-emu = X, code = D, camera = C)

Report (clarence-35, L6o, AF-ON on Fn1, lever up = AF, lever down = MF): stuck in P-MF, S-AF could not be chosen; AF-ON and touch AF
move the lens off the preset.

**The fault (X).** The camera keeps two still AF modes: 290 and 537. Setting 536 says which is in use (0 = 290, 1 = 537; the AF bar's
choice, `0x60ccd9dc` / `0x606e4e64`), set from the Fn lever when its function (535) is 4. P-MF is a value of 290 only, but `premf_on`
tested 290 and 2001, not 536. With 536 = 1 the SCP and live view said P-MF and the half-press AF stayed blocked, while the bar
listed 537's five modes: choosing S-AF there wrote 537 and left 2001 = 1. With 536 = 0 again, S-AF in the bar left P-MF as it should.

**The fix.** `premf_on` reads 536 in place of 290 (its 290 test was a repeat: `premf_get` gives 2001 = 0 unless 290 = 0). The flag
stays set while the lever is away. `premf_tick` then sees P-MF off and clears the driven bit, so the lens drives to the preset
again when the lever comes back. Size unchanged; against L6o 2 bytes of the block and its CRC differ.
`cc_profiles/premf/levertest.mjs`: 7 of 7 (the lever moved with the camera's own setter `0x602a296d`, so setting 25, the mode in
use, follows). om-emu has no E118 lever input and no focus task, so the lever itself and AF are for the camera.

**Open:** AF-ON (`lock_start` `0x6046d1d0`) and touch AF in P-MF.

**Flashed (L6p, 2026-12-19): PASS (C).** The lever switches between P-MF and S-AF. 536 = 0 is the lever up: P-MF is offered there and not with the lever down.

## 34. P-MF with the Fn lever down, and touch (L6q, 2026-12-19; om-emu = X, code = D; flashed, PASS)

**Both AF modes.** 537's group (descriptor `0x603ad4bc`, members 537 / 538 / 539 / 2000) has the same five records and values as
290's, so its copy (`w_afdesc2`) shares our extended ones; member 2000 becomes 2002 (row `0x60346e74`). Flags and the second distance
share property `0xe22` element 4: "PM", bit 0 = 2001, bit 1 = 2002, bits 2-15 = the lever-down distance in 5 mm units (0 = infinity;
82 m and over is saved as infinity). An L6o / L6p store reads the same: bits 0 and 1 only. `premf_on` gives the side in use (1 up, 2 down), each side
has its own driven bit (`PMF_FL` bits 0 and 3), and the Preset MF screen keeps the side it was entered from (bit 2).
`levertest.mjs` 21 of 21 (X).

**Touch.** `getTouchAction` (`0x606e80a1`) answers a tap on live view: 2 = move the AF frame and focus, 1 = the frame only, 0 = target AF
(C-AF tracking). It gives 1 when setting 25 is MF (`0x606e8176`); the tap handler (`0x60d02478`) goes by that answer alone (D). Its read
of 25 (`0x606e80ef`) now goes through `premf_touch`, which says MF in P-MF stills. `touchtest.mjs` 8 of 8, called by itself (X): om-emu's
tap handler takes every tap as outside the AF area. Touch shutter takes another way: §35.

**Camera (2026-12-19, update `38a8d38b333147f0…`):** all working: both lever positions with their own distances, power-off and on, taps, half-press. Touch shutter still refocused (§35); AF-ON still focuses (no decision yet).

**Space:** block 9,904 + 6,396 B, 68 B left; `.s2` stubs 191 of 301 B.

## 35. Touch shutter (L6r, 2026-12-19; om-emu = X, code = D; flashed, PASS)

**Cause (D).** Every half-press reaches the focus task with a type (message byte 37, state byte 56). The way there:
- The capture code (`0x608405ad`) passes 0 or 4; `0x607acd0c` adds one, so `Take_Start_Shoot_Ready` gets 1 or 5 (`0x602eb4d4` lets 2 to 5 through, anything else is 1).
- `0x60245a44` fills the message (base `0x618489c4`): 5 gives 4, 2 gives 3, the rest 1. It sends id `0x300` to the focus queue `0x60041154`. The dispatcher adds one to every id
  before its table lookup, so `release_ready_start` is listed there as `0x301`.
- In `release_ready_start` type 1 looks at state byte 5 (`premf_lock`'s 1 = no AF). Type 4 (`0x60472abe`) does not: it starts AF whenever the mode byte is S-AF or C-AF.

That the touch shutter is the 4 in `0x608405ad` was not read from the code alone; it follows from the camera, where L6r stopped it refocusing.

**Fix.** `premf_lock` runs inside the settings snapshot (`0x6047d4d0`), after the handler stored the type and before it reads it. In P-MF it now also turns 4 into 1. MF's branches for types 1 and 4 make the same
calls and meet at `0x60472d1a`, so nothing the touch shutter needs is lost, and the later messages (ready end, take) see type 1 too.

**Tests.** `touchshoottest.mjs` 16 of 16 (X): the handler run by itself with types 1 and 4, four AF modes, both lever positions; S-AF and C-AF focus, MF and P-MF don't. `touchtest.mjs` 8 of 8, `levertest.mjs` 21 of 21.
**Camera (update `fdf8477edce68792…`):** PASS ("working perfectly").

**Space:** block 9,912 + 6,396 B, 68 B left; stubs unchanged.

**AF-ON stays as it is:** it still focuses in P-MF. Asked for in issue 4: a button that returns the lens to the preset. It needs room in the block first.

## 36. A lens that drops out, never answers or isn't ready (2026-12-20; step L6s, flashed)

Issue 4: with the Panasonic 12-32 (collapses by hand, no focus ring) on 1.1.1, the SCP and playback took 5 s or more and
AF-ON did nothing in S-AF. **Not reproduced; the cause is not known.** What the code shows:

- **The lens request pool** (`0x6182dd20`, set up by `0x6016cef2`): 16 slots of 256 B (free count at +6), shared by the lens
  commands. One P-MF drive takes three: the request (96), its message (148, `0x6016a696`) and the dispatcher's own (24,
  `0x6014b48a`). The last two are not checked for 0 by the stock code.
- **1.1.1's drive was sent again each time the lens info came back.** X: with a lens that never answers, eight drives
  emptied the pool (two slots each there, the dispatcher being stubbed out), and then `LENS_ALLOC` gives 0 to anyone.
  Whether a real lens ever leaves a request unanswered is open: refused and failed commands are answered with a
  code `0x64xx` (D), which frees the slots.
- **Lens ready: `0x6014d7b2`** (call `[d2,a2],12`; the GUI's own checks use it through `0x602e71d1`). d0 = 0 when ready; bit 0
  is set in every "not ready" result. From the lens record's flag word (`0xa1c00644`), used when bit 15 (ready) is clear:
  bit 20 collapsed by hand (35), 21 by motor (37), 22 stepped out (41), 23 actuator trouble (49), none (33). No
  connection or no lens power (`0x6182dcd6` = 0): 33. The names are those of the debug command `lens trouble set`. X: each
  value checked; the camera's dumps of §7 (lens not recorded) read `0xa000` / `0xa020`, ready. No collapsed lens has been read yet.

**The safeguards** (`premf_tick`, `premf_drive`, `premf_done`; two bytes in the block, `premf_lost` and `premf_busy`):
1. No drive while one is unanswered, so a silent lens holds three slots at most. The cost: if a request is ever lost, P-MF
   doesn't drive again until power-off.
2. No drive to a lens that isn't ready; one once it is.
3. No more drives after the lens has gone (or become not ready) eight times since P-MF was last off.

68 B: the block has 4 B left. X: `lensdroptest.mjs` 17/17, `levertest` 21/21, `touchtest`, `touchshoottest` pass. Camera (update `81dbc2eef7916ba2…`): PASS, "all working the same" (the user); no lens that collapses by hand was tried.

### What is different about the 12-32 (2026-12-20; code = D, not seen on a camera)

Panasonic 14-42 (no power zoom) and Olympus 12 mm on 1.1.1: no fault (camera, the user; the 12 mm's ring pulled back gives MF). The 12-32 has
no focus ring and collapses by hand. Panasonic's firmware notes say the body can focus it (G6 / GF6 1.2); its own firmware 1.1 and 1.2 add Dual I.S.

- **Lens commands run one at a time.** The one in hand is at `0x6182da54`; the rest wait in a ring of 16 (count `0x6182da10`; full = error
  `0x6504`). The completion (`0x6016011a`) starts the next (`0x60164c34`). So a single command that never completes holds up every later one,
  AF included, in any AF mode: the reported symptoms. **The safeguards above don't prevent that**, they only stop a second one.
  A command does have a time limit: see "Time limits" below.
- **A lens that isn't ready:** the gate `0x60164b48` tests the record's bit 15 and answers most commands with error `0x650a` instead of
  sending them; a few command classes (by the message's byte +18) pass. DST_ABS is not one of them (message +18 = `0xb0` / `0xb1`, +19 = `0xa3`), so it is
  refused: a lens whose bit 15 is clear never gets it. 1.1.1 took the refused drive as
  done and didn't repeat it when the lens was extended; L6s waits and drives then.
- **Suspect now:** the lens's handling of DST_ABS itself. First question for the reporter: did the 12-32 ever move to the preset?

**A second review of the causes, checked in the code** (2026-12-20; D unless marked; nothing here was seen on a 12-32):

- **Who sends DST_ABS in stock:** of the callers of `0x6016a696` (two in U_SHELL's `lens focus`, and `0x6016a57a`), only the shell and the test
  command handler `0x60ae43ec` pass command 3. `0x6016b177` passes command 8, not 3. Autofocus has its own senders. (Corrected below: PLS_ABS, 2, `0x6044f005`, is only sent by the
  test routine `0x604208f0`; normal AF moves the lens with `0x60` action 3.) So normal shooting doesn't show whether a lens handles DST_ABS.
  PLS_ABS takes the same path (`0x60161400` against `0x6016140b`): same class byte, `0xa2` in place of `0xa3`.
- **Autofocus waits without a limit.** Its senders wait through `0x604562c8` with -1: 10,000 (ms, by its use) first, then an error is logged
  (`0x604562f6`), then a wait with no limit. AF behind a held-up command waits until that one ends (see "Time limits" below). Why the SCP
  and playback would be slow: §43.
- **Retries:** a failed command is sent again, up to 2 times (`0x6016047a`, count `0x6182da04`), then answered with its error. A lens that says
  nothing counts as a failure once its time is up ("Time limits" below).
- **Distance below the lens's nearest focus:** neither `0x6016a696` nor `premf_drive` limits it. The dial goes down to 0.25 m. Can be tried
  with any lens whose nearest focus is further than that (Olympus 45 mm: 0.5 m).
- **Panasonic commands:** live-view status is asked with `0x54` in place of `0x51` / `0x45` (`0x60147dc9`) when `0x601526cb` is true: a test of
  the lens record (`0x601529b0`) and bit 1 of record + 8468 (from `l_func_flag_pana`). No link to DST_ABS found. Whether the 14-42 sets that bit was not read.
- **Bytes not set in the message:** ruled out on the path read. For commands 2, 3 and 4 the builder (`0x601611d1`) reads only +16 and +18, both set.

**The reporter's results** (issue 4, 2026-12-20T05:12Z; lens firmware 1.2): in P-MF the 12-32 never moves to the saved distance, on 1.1.1 and on
1.1.2-alpha.1, extended before or after power-on; the alpha is still slow; S-AF in both lever positions after a restart is fine, AF-ON too. Fits
DST_ABS not being answered by this lens (not seen directly). One command is enough, so L6s's safeguards don't help.

**Telling the lens apart** (D; no camera has been read for it): the lens record (`0xa1c00640`) holds the lens's identity at +572:

| Record | Content |
|---|---|
| +576 (`0xa1c00880`) | maker: 0 Olympus, 1, 2 and 3 others (`0x60152980`, `0x60152998`, `0x601529b0` = 2 or 3) |
| +577 | 0 in all three tests |
| +578 | model, read as two decimal digits (`0x601536d9`) |
| +579 | high half of the model word (`0x60153590`) |
| +582 | name, up to 32 characters |

ExifTool's lens list gives the 12-32 as `2 20 10` (maker, model, last byte; the 14-42 is `2 07 10`, its version II `2 18 10`). If the record has the
same bytes, the 12-32 is the word `0x10200002` at `0xa1c00880`: one load and one compare, about 14 B, and the block has 4 B left. No
general "takes DST_ABS" flag was found among the fields the shell names.

**MF and a lens without a ring** (D; not run): P-MF is MF plus a flag (raw 290 = 1), so anything MF does to the 12-32 happens in P-MF too.

- With live view's lens polling active (`0x60174071`), `0x6016a8e9` sends command `0x60` with focus action 6 (`LENS_FCS_ACT_MODE_MF`): the lens is to
  act on its own ring. Off is action 255 (stop). Without the polling, `0x6016aa54` sends a plain mode message (type 1).
- No test for a ring was found on this path.
- Once the command is answered, `0x6016abdb` looks at bit 7 of the lens flags (set = in MF). If it isn't as asked, an error is logged (`0x6016ac42`)
  and the camera goes on. So a lens that answers but ignores MF does no harm; one that never answers would hold the queue until the time limit.
- **Plain MF has not been tried on the 12-32.** If that is slow too, DST_ABS isn't the (only) cause and leaving out the drive won't cure it.
- Stock can step the focus from the body: `api_rec_Exec_Lens_Mf_Drive` (`0x602e8e3b`: direction, amount), called from `0x608515e9` (who uses it, not traced).
- The `0x60` command also has a distance action (5, `LENS_FCS_ACT_MODE_DST`): another way to ask for a distance, not tried.

**Time limits** (D; the unit is taken to be ms). The send `0x6016fca2` starts a timer (`0x6008a1f2`) by the message's class byte (+18); when it runs out,
`0x6016ffb7` fails the command with `0x6c20` and works the lens lines (`0x6016bdc9`):

| Class | Limit |
|---|---|
| `0xb0`, `0xb1`, `0xb2`, `0x70` (DST_ABS is `0xb0` / `0xb1`) | 3,500 |
| `0xf0`, `0x90` | 31,000 |
| others (the `0x60` MF action is here) | 1,500 |

A failed focus command is sent again up to 2 times (`0x60161d1e`), unless it was refused with `0x650a`. So one DST_ABS the lens never answers holds the queue
for about 3 x 3.5 = 10.5 s; an unanswered MF action about 4.5 s. Both then end: neither blocks for good. That is the size of the reported
"5+ seconds". For the lag to go on, something must send again. Possible, not shown: the failure makes the lens look lost, then ready, and P-MF drives
again. 1.1.1 has no limit to that; the alpha stops after 8. **Test:** on the alpha, does the lag end after a few minutes in P-MF?

**Is the missing ring known to the camera?** No check for one was found in the lens code or in the fields the shell names. The nearest is `0xa1c0037a`,
set from bit 28 of the lens's state flags (`0x6014d554`; protocol 0x110a or later): taken to be a focus ring pulled back to MF (I; `mfcd` "MF clutch disable" belongs
to it). Only lenses with such a ring have that state, so it doesn't separate the 12-32 from the 14-42.

**Lens lists and what a lens reports** (D):

- The table at `0x601a369e`, by Panasonic model 0 to 25 (12-32 = model 20): a value per model, used when the lens gives none (I: current draw, from
  the name of the record's field). `0x6015133f` knows Panasonic models up to 20. `0x601685ef` treats Panasonic 1 to 4 apart at lens firmware 1.0. None concerns focus distance.
- `0x601685ef` compares the identity as `0x00021001`: maker 2, mount `0x10`, model 1. So the record has the same bytes as ExifTool's list, and 12-32 = `2 20 10`.
- The lens's function word is at record + 572 (`0xa1c0087c`). Focus code tests bits 1, 4, 18, 19, 24 and 27. No test was found before DST_ABS, and no bit named for it.

**How the OM-1 drives PreMF: by motor position, not DST_ABS** (D, E143 1.9, main block at `0x60021020`; `fcs_limit_preset_mf_drive_exec`, `0x60993a2d`, called from
"PreMF Drive" `0x609d0eb3`). It reads the saved distance (9999 = infinity) and the lens record, for the current zoom step:

- infinity: the lens's infinity position (record + 8288 + 36 x zoom step);
- at or below the nearest focus (`dst_min` / 100): infinity position + `ld_max_min`, so it stops at the nearest focus;
- between: infinity position + `ld_max_min` x `dst_min` / distance (both in mm; the code works in m, or feet), so linear in 1 / distance;
- it moves only if the lens is further off than a tolerance, through the AF module's own lens move (`0xa33d8b60`, kind 2). The command that ends up on the wire was
  not traced.
- `0x60993613` first checks that the lens's position data make sense. A newer kind of lens (`0x6098e829`) takes a second path.

So Olympus doesn't rely on DST_ABS for this, which fits a lens that ignores it. E118's record has `ld_max_min` and `dst_min` per zoom step too (record + 640 + 16 x step, at +12 and +14;
`0x60157453`). Traced next.

**The same on E118** (D unless marked). Record = `0xa1c00640`, n = zoom step, the byte at record + 8:

| Value | Where |
|---|---|
| infinity position (s16) | record + 7312 + 36 n, if the byte at record + 34138 is not 0 (else 0) |
| focus range `ld_max_min` | record + 652 + 16 n |
| nearest focus `dst_min`, mm | record + 654 + 16 n |
| position now (s16) | record + 38 |

`0x60165c8c` builds the two ends from them: infinity, and nearest = infinity + `ld_max_min`. So
**position = infinity + `ld_max_min` x `dst_min` / distance**, and the nearest end at or below `dst_min`.

Check against step 1's dumps (lens not recorded; X): infinity `0x0656`. Steps from it x distance (m): 0.700 m 3072 -> 2150; 3.000 m 694 -> 2082; 15.065 m 135 -> 2034. Constant within about
3% of the middle, so linear in 1 / distance holds. `ld_max_min`, `dst_min` and the infinity entry themselves haven't been read from a camera yet.

**The move.** Normal AF (`0x6044e7ce` -> `0x60452680`, micro four thirds lenses) sends command `0x60` with action 3 (`LENS_FCS_ACT_MODE_ABS`) and the position. The 148-B message, zeroed first:
+0 owner, +4 callback, +12 = 3, +14 = 0, +16 = `0x60`, +24 = 3, +25 = 254 (aperture: keep), +26 = record + 7274 (u16; I: speed), +31 = 4 in one case, +40 = position, +42 = a byte from the AF
state (its +10; open). It is posted with `0x6014e751`, not `0x6014b295`. The AF task then waits; P-MF would use the callback, as now. The 12-32 autofocuses in S-AF, so it takes this
command (I: not seen on one).

**Open:** +42; whether posting this from the GUI task can meet AF's own use of `0x60`; zoom (n changes, so the position has to be sent again, which DST_ABS lenses do by themselves).
Room: a second memory block, 4 B are left.

**First test, no flash** (dev card; the Panasonic 14-42 only; plain MF, not P-MF; one connection). Reads, plus three focus moves with the shell's own command:
`file memdump K0 a1c00600 1536`, `file memdump K1 a1c022c0 1280`, `file memdump K2 a1c08b00 256`, `lens focus 3 3e8`, `file memdump K3 a1c00600 512`,
`lens focus 3 bb8`, `file memdump K4 a1c00600 512`, `lens focus 3 ffffffff`, `file memdump K5 a1c00600 512`.
K0 and K1 hold the tables for every zoom step; K3 to K5 give the position at 1 m, 3 m and infinity to check the formula against. K0 also holds the lens's identity.

**Result (X, 2026-12-20, the camera, L6s, Panasonic 14-42, plain MF, zoom step 0 = 14 mm; dumps as `QL0`..`QL5`, copies in the gitignored `build/lens1442`): the static
formula above is wrong for this lens; the lens's live position table is right.**

- Identity at record + 576: `02 00 07 10`, mount `0x10`, name `LUMIX G VARIO 14-42/F3.5-5.6`: the ID reading is confirmed. 32 zoom steps.
- `lens focus 3` at 1 m, 3 m, infinity: position 1261, 1065, 974.
- Step 0 in the static tables: infinity 968, `ld_max_min` 2631, `dst_min` 300. Infinity + `ld_max_min` x `dst_min` / distance gives 1757 at 1 m: 496 too far.
- The OM-1 has two paths (its check `0x6098e829`). The static one is for the lenses that fail that check; those that pass use positions in the live record
  (infinity and nearest, OM-1 record + 24 and + 34). E118's are 2 lower: record + 22 to + 32, six u16.
- The 14-42's table: 974, 1161, 1366, 1593, 1844, 2124 (then 2877 at + 34, I: the end of travel). **It is infinity, then five positions evenly spaced in 1 / distance, the
  last at `dst_min`** (I, from the fit). Straight lines between the entries, x = 5 x `dst_min` / distance:

| Lens | Distance | Real steps from infinity | Table | OM-1's single straight line |
|---|---|---|---|---|
| 14-42 | 1 m | 287 | 290 (+0.9%) | 345 (+20%) |
| 14-42 | 3 m | 91 | 94 (+2.7%) | 115 (+26%) |
| step 1's lens (`dst_min` 200 assumed) | 0.7 m | 3072 | 3121 (+1.6%) | 3732 (+21%) |
| same | 3 m | 694 | 708 (+2.1%) | 871 (+25%) |
| same | 15.07 m | 135 | 141 (+4.5%) | 173 (+28%) |

So a drive by position should use all six entries, not only the two ends as the OM-1 does; it then lands slightly nearer than asked (3 m -> about 2.9 m).

**Still open:** the table at other zoom positions (it should follow the zoom); whether action 3 lands on these positions; whether the 12-32 fills the table in.

### Rolling back to 1.0 and forward again (2026-12-20; camera, the user)

L6s -> L6n (1.0, update `8920666cdbf98f5e...`) -> L6s: PASS both ways. The saved distances were still there afterwards: L6n leaves property `0xe22`
elements 3 and 4 alone. Not tried: rolling back with P-MF still chosen.

## 37. L6t: the lens moved by position (flashed 2026-12-20)

**Camera (the user, Panasonic 14-42): flashed, P-MF works.** The details (distances, zoom speed, AF-ON) weren't reported one by one. One fault, older than L6t: §38.

**What changes.** In P-MF the lens is sent to a focus motor position from its own table (above), with the command autofocus uses, not to a distance with DST_ABS. All
native lenses take this path, so the 14-42 tests the code a 12-32 would run. Without a usable table (no nearest focus, not rising, or a lens for which the stock
check `0x6014d6a3` fails) DST_ABS is sent as before.

- `premf_target`: units of 5 mm -> position, by straight lines between the six entries; at or inside the nearest focus, the last one.
- `premf_go`: the 148-B message of `0x60452680` (command `0x60`, action 3, aperture 254 = keep, exposure delay `0xffff` as the stock MF sender `0x6016a8e9` has it), posted
  with `0x6014e751`, which locks for itself (the MF sender uses it from outside the AF task too). +42, open before, is the hysteresis direction (0 = near to far; help text of `lens ctrl`).
  If it answers non-zero (lens power off) no callback comes, so the message is freed there.
- `premf_tick` works the position out on every GUI message and drives again when it is more than 3 steps from the last one sent. That covers the zoom, which the lens handled by itself with DST_ABS.
  L6s's safeguards stay: one at a time, none to a lens that isn't ready, none after eight drop-outs.

**The second heap block.** `ext_init` allocates 4,144 B for the two largest tables (the setting bar, the menu index); without it the block declines and the camera stays
stock. 10,270 B stored, 3,824 B left of 16,384 (was 4).

**Tests (X).** `premf/postest.mjs` 29 of 29 (the 14-42's real table), `lensdroptest` 17/17, `levertest` 21/21, `touchtest`, `touchshoottest`, `verify_flash_ext.mjs` 35/35, all of `preflash.py`.
Update `b4db369b483a0a4f...`. Only the block differs from L6s.

**Only the camera can show:** that action 3 lands where the table says; that the table follows the zoom, and how fast; that nothing else (AF-ON, half-press on the Preset MF screen) is disturbed.
A RAM test isn't practical on a camera with L6s flashed: its block is already loaded and its tables are in use before the shell can connect. `lens ctrl`, which can send action 3, needs 34
characters, over the shell's 30.

## 38. L6u: the Preset MF screen takes infinity (flashed 2026-12-20)

**Report (the user, L6t):** a half-press on the Preset MF screen, pointed into the distance, didn't register infinity.

**Cause (D).** `premf_take` kept the old target when the lens's distance read `0xffffffff`, as "unknown". That rule came from before §25, when no AF ran on this screen. But
the value is infinity (step 1's dumps; `QL5`: position 974, the table's infinity), and AF on a distant subject leaves it. The same in 1.1 to 1.1.2-alpha.1.

**Fix.** `0xffffffff` is taken as infinity. So is 82 m and over, which the lever-down side already saved as infinity. 0, no distance, still keeps the target.

If AF stops a little short, the lens reports a real distance and that is what is taken: at 14 mm on the 14-42, 10 m is only about 28 steps from infinity (the table).

**Tests (X).** `premf/taketest.mjs` 10/10, `levertest`, `postest`, `preflash.py`. Update `2c3564717ec0631b...`; only the block differs from L6t.

## 39. The lens ends up off the saved distance (open, 2026-12-20)

**Report (the user, L6u, Panasonic 14-42):** the distance looks right on the Preset MF screen (the yellow marker); back in live view the bar's mark is 1/4 to 1/3 of the scale away, "several
meters". The zoom position wasn't given.

**Ruled out (X, om-emu, `build/bar/cmp.mjs`):** the drawing. 8 m gives bar x 269 on both screens, with the numbers in the same places. So the lens reports another distance than the saved one.

**Known (D).** `0x60154219` stores the lens's status: position, zoom step and distance (u16 x 5 mm, the lens's own number), and the table at + 20..+ 34 when the request asked for it (flag 2).
The request built at `0x60162e81` (commands 50 / 52) always does; `0x60151814` takes a short status without the table. At 14 mm the table fits within 3% (§35), and 10 m is only
about 28 steps from infinity there, so a miss of a few tens of steps is meters. Infinity itself goes from 968 at 14 mm to 225 at 42 mm.

**Open:** whether action 3 lands short, whether the table is wrong away from 14 mm, or whether it is out of date when P-MF reads it.

**Camera reading (no flash, dev card, L6u).** P-MF at 5 m (the dial: infinity, then 10 clicks nearer), at the zoom that shows the fault; then one batch:
`file memdump QM0 a1c00600 512` (where P-MF left the lens), `lens focus 3 1388`, `file memdump QM1 a1c00600 512` (the lens's own 5 m), `lens focus 3 3e8`, `file memdump QM2 a1c00600 512`,
`lens focus 3 ffffffff`, `file memdump QM3 a1c00600 512`.

**A likely cause (the user, later the same day): "the yellow didn't follow when the white box moved from the af".** `premf_take` read the lens's distance once, at the release of the half-press. If the
lens reports its new distance after that (I), the old one is kept and saved, and P-MF drives the lens back to it. The reading above is only needed if L6v doesn't settle it.

**L6v (flashed 2026-12-20; its camera result is in §40).** On the Preset MF screen the white focus mark now follows the lens (it stayed where the lens was when the screen opened), and after a half-press so does the yellow
target, until the next half-press or a dial turn. `hud_hook` does both on every GUI message with panel 240 up (PMF_FL bit 4 = the bar is built, bit 5 = the target follows).
It needs messages: the live-view tick (`0xf001`, 6.6 Hz) was only seen with panel 10 up, so whether it also comes on this screen is for the camera to show. Without it the marks move at the next
button; OK reads the lens first, so what is saved is right either way.

**Tests (X).** `premf/followtest.mjs` 6/6 (a distance reported late; OK right after; a dialled distance stays), `postest`, `taketest`, `lensdroptest`, `levertest`, `touchtest`, `touchshoottest`, all of `preflash.py`.
Block 10,392 B stored, 3,696 B left. Update `e9fc2a8028d51623...`; only the block differs from L6u. om-emu must be restarted after a build: it starts from `emu.bin`.

**Camera check:** (1) a half-press on something near, then far: white and yellow move together on the screen; (2) OK: the white box in live view settles where yellow was; (3) the dial to 5 m, OK: the same;
(4) zoom: it returns. If (3) is off, the fault is the landing position: take the reading above.

## 40. L6w: the distance command again, positions only where it isn't answered (flashed 2026-12-20)

**Camera (the user, L6w, the Panasonic 20 mm): the distance on the Preset MF screen and in live view "match every time".** So the 20 mm doesn't report in coarse steps: the positions from its table
were off. The 14-42: "seems to be working" (zoom and AF-ON not reported one by one).

**Camera (the user, L6v, the Panasonic 20 mm; read off the bar):** infinity set: infinity. 10 m set: 4.75 m. 0.5 m set: 0.47 m. A near distance, OK, then infinity, OK: the lens goes to infinity. So
moves do reach the lens, and the position is off, or the number it reports is.

**What it says.** In 1 / distance the two misses are alike: + 0.11 and + 0.13 per m, always too near. So it isn't the bar's scale. Not settled which of these it is: the lens's table isn't what it is on the
14-42 (the 20 mm's hasn't been read), the hysteresis direction (+42; P-MF always sends 0, near to far), or coarse steps in the distance the lens reports. The OM-1 always goes by position, with one
straight line between infinity and the nearest end, so it would be no nearer on the 14-42 (§35: + 20 % to + 26 % of the travel).

**Change.** DST_ABS is the default again, as up to L6s: the lens finds the position, holds it over the zoom, and reported exactly 1 m and 3 m for them on the 14-42. By position go only
- the Panasonic 12-32, by its identity (`02 00 20 10`; model `0x14` too, as the notes read the number both ways), and
- a lens whose DST_ABS ends in the time-out `0x6c20`: at the next message, for as long as it stays on (`premf_by`, cleared when no lens is there).

**Also:** `premf_go` now asks `0x60174071` (live view polls the lens) before it posts, as the stock MF sender `0x6016a8e9` does. Without the polling nothing works the queue `0x6182d324` (D, I), so the
request would never be answered and every later one would wait for it. Not sent then; the next message tries again.

**Tests (X).** `postest` (by distance, refused, never answered, lens changed, not polled, then as before with the 12-32's identity), `followtest`, `taketest`, `lensdroptest`, `levertest`, `touchtest`,
`touchshoottest`, all of `preflash.py`. Block 10,516 B stored, 3,568 B left. Update `6504213db2dba30a...`; only the block differs from L6v.

**Open:** whether the position path lands right on a 12-32. None of the user's lenses takes it now, so only its owner can tell. The 20 mm's table (QM0, §39) would help if it doesn't.

## 41. P-MF (L6w) against the OM-1's PreMF (2026-12-20; E143 1.9, D unless tagged)

Manual = E-M1 Mark II manual, pp. 44, 69, 112 (same feature; the OM-1's own manual wasn't readable from here).

**Side by side** (OM-1: read from its firmware, not tried on one; details below)

| | OM-1 (1.9) | P-MF (L6w) |
|---|---|---|
| Moving the lens | always a calculated motor position | distance command (DST_ABS); motor position only for the 12-32 and lenses that don't answer (§40) |
| Accuracy | straight line in 1 / distance between two ends; "approximate" (manual p. 112) | the 20 mm matches every time (X); motor positions landed too near on it |
| Distance steps | 0.1 m (or ft) | 5 mm |
| When it drives | live view starts or the focus settings change, if the lens is off by more than a depth-of-field allowance | once each: choosing P-MF, power-on, lens attached, Fn lever, leaving the setting screen |
| After zooming | no drive found | the lens keeps the distance; by position, sent again when more than 3 steps off |
| Shutter while the lens moves | waits for the drive | no wait, by decision (§42) |
| Focus ring | as in MF (I) | off, by decision |
| Half-press | no AF (I: MF underneath) | no AF |
| Setting the distance | half-press or focus ring, shown as a number; also a menu entry in m or ft (manual) | half-press or main dial, shown on a scale with the depth of field |
| Saved distances | one | two, one per Fn lever position |
| Button to switch to it | yes, again to go back (manual p. 69) | no; the Fn lever |
| Movies | yes | no, stills only |

On the 14-42's table the OM-1's straight line gives 345 steps from infinity for 1 m and 115 for 3 m, against 287 and 91 measured (§36): about 0.8 m and 2.4 m. Calculated, not measured.

**When the OM-1 drives.** "PreMF Drive" `0x609d0eb3` (runs only with the PreMF flag `0x8791` = 1) is called from five events of its focus task:

| Event | Handler | Note |
|---|---|---|
| MODE_UPDATE | `0x609c295d` | the focus settings changed (twice: two lock states) |
| LV_START | `0x609cc6ba` | live view starts; I: also after playback and menus |
| LV_UPDATE | `0x609ccb4a` | only when a drive was under way: `fcs_limit_drive_cancel` `0x60993e7a` stops it, then it is sent again |
| FIXED_FOCUS | `0x609cd578` | the saved distance changed |
| MOVIE_MODE_UPDATE | `0x609ce2f0` | so movies have it too |

No drive was found on a zoom event.

**Skip rule.** It moves only if |position now - target| > "dof_pulse": a depth-of-field allowance, from the lens record per zoom step (OM-1 record + 1776 + 2 x step), or worked out (`0x60993cfa`).

**The shutter waits.** LOCK_START (half-press) and RELEASE_READY_START call `fcs_limit_clear_after_drive` `0x60993eb1`, which goes through `fcs_limit_drive_wait` `0x60993fca`: up to 10,000 (I: ms) for the drive to end. **P-MF has no such
wait**; whether a shutter press during our drive can expose while the lens moves isn't known.

**Settings.** Distance 22082 in tenths of a metre or foot (unit 22097), 9999 = infinity. One distance (one property read). P-MF: 5 mm steps, one per lever side.

**Base mode.** OM-1: MF plus a flag, so the ring works as in MF (I; not tried). P-MF: S-AF plus a flag and the lock byte, so the ring is off, by the user's choice.

**Worth taking over:** (1) drive again on return to live view when the lens isn't at the preset, which brings it back after AF-ON (decided against for now: it only matters with back-button focus, and the lever brings it back); (2) hold the shutter until the drive has ended (decided against, §42); (3) a button function for P-MF (manual p. 69:
press to switch, again to go back).

## 42. Can the shutter fire while P-MF moves the lens? (2026-12-20; D unless tagged): yes, just; left as it is

- **P-MF has no wait.** `release_ready_start` (`0x60471ff2`) with the lock byte at 1 takes the branch at `0x604723c2`: no AF, nothing that asks whether a lens move is under way. `premf_busy` is only read by `premf_tick`.
- **MF has a step there that P-MF skips.** `0x6047bd10` ("manual:", 256 / 257) does nothing unless the mode byte (+6) is MF or +7 is 1. P-MF's mode byte is S-AF.
- **One lens command that could hold it back isn't certain to run.** `0x6047d171` ("limit:") reaches `0x6016b177`, which sends lens command 8 through `0x6016a57a`, only when `0x6182dbce` is not 0. Who sets that in P-MF wasn't traced.
- **The queue:** lens commands run one at a time (§36), so an aperture command behind our drive would wait for it. Where a still shot sends its aperture command, and whether it sends one at all with the aperture wide open, wasn't found.
- **Also open:** the drive is sent by the first live-view message after the lever moves (about 0.15 s apart), so a press before that finds nothing to wait for.
- om-emu can't show it: its focus task never runs.

**Camera test** (Panasonic 20 mm, wide open, fast shutter speed, distant subject): P-MF in both lever positions, 0.5 m and infinity. Flick to infinity and press fully at once, five times; then the same with a 2 s wait.
Quick shots soft and waited ones sharp = it fires during the move.

**Result (X, the user, L6w; lens not stated):** very hard to time, but it looks just possible to flick the lever and fire before the lens has reached its final focus.

**Decision (the user): leave it.** The shutter stays immediate, which suits a mode made for quick shots. No wait is added, unlike the OM-1.

**If it is ever wanted:** in `premf_lock`, which the focus task runs before every half-press, wait while a drive is pending or unanswered, with a time limit, as the OM-1 does at LOCK_START (§41).

## 43. Why one unanswered lens command slows the SCP and playback (2026-12-22; D with the Ghidra decompiler unless tagged)

Issue 4's 12-32 on 1.1.1: the SCP and playback took 5 s or more. §36 left this open. The decompiler (`build/ghidra/decompile.ps1`, ghidra-mn103) made the chain
quick to follow. Every link below was read in the code, except the first one, which is marked.

| Step | Who waits | For what | Limit |
|---|---|---|---|
| 1 | the SCP, playback (I: through the camera's control layer, `mode_start` `0x6046c6cd` and the `iaf_*` functions; reached by state tables, so not followed call by call) | the AF task's answer | |
| 2 | `iaf_exe8` `0x6047ccf0` -> `0x60411dcd`: sends to the AF task (queue `0x600410c4`), then reads its answer queue `0x600410c6` (`0x60411ef1`, `OlyQeRdCpu`) | the AF task | none (-1) |
| 3 | the AF task `0x604554f3`: one request at a time; a focus move (`0x60452680` and the like) posts to the lens and waits in `0x604562c8` | the lens queue | 10 s, then error `0xf8010d0` is logged and it waits with no limit |
| 4 | the lens queue (§36): one command at a time; the next starts only when the current one ends | the lens's answer | 3.5 s for DST_ABS (class `0xb0`/`0xb1`), sent up to 3 times |

So one DST_ABS the 12-32 never answers holds the lens queue for about 10.5 s. Any AF move behind it waits that long, and so does anything that asks the
AF task for an answer, the SCP and playback included (I for step 1). After 10.5 s everything carries on: no hang, only lag, as reported. A second unanswered
command adds another 10.5 s. 1.1.1 had no limit on sending again after a failed drive (§36), which fits a lag that came back.

**Also seen on the way** (D):
- The asynchronous AF requests (`0x60411a8c`) go to the same queue but don't wait for the answer. Only the queue write waits, and only when the queue is full.
- The lens's own request task `0x60168cf7` (queue `0x600410ec`) also waits with no limit (`OlyEvWtCpu` -1, functions `0x601693a7` to `0x6016a57a`). Only test
  commands (`ADJ_WaiF`, `adj_p15740`) and an AF helper (`0x60456136`) use it, not the GUI.
- AF's own move `0x60452680` checks afterwards that the lens's position (record + 38) is within 5 % of the target. If it isn't, it logs `0xf806002`. Lenses with
  bit 1 of the record's flag word (record + 4) are exempt. P-MF sends the same move but doesn't check. A ready-made test of whether a lens landed.
- The reply handler `0x60161941` fills the six-entry position table (§36) only from one particular lens reply. A request whose second class byte (+19) is `0xff`
  is followed by a request for that table. So a lens that never sends it has no table.

**What 1.1.2 (L6w) changes, for a 12-32** (D, from `premf_af.s`):
- With a position table: the 12-32 is moved by position (§40) with the `0x60` command, which it answers (S-AF works on it). No DST_ABS, so no 10.5 s hold.
- Without one: `premf_target` gives NO_POS, so one DST_ABS is sent. If it times out (`0x6c20`), `premf_by` is set, and without a table nothing more is sent
  until the lens is lost and comes back. That is at most 8 times (`premf_lost`), each about 10.5 s of lag, against no limit on 1.1.1.

**For the 12-32's owner:** lag of about 10 s right after P-MF moves (or fails to move) the lens, then normal, means the lens has no table and ignores DST_ABS.
No lag and the lens moves: the position path works. Nothing to flash for this; it is what the current alpha already does.

## 44. L6y: P-MF in the menu's AF Mode list (2026-12-22; D, om-emu = X, camera = C)

**Report (issue 4, clarence-35, 2026-12-21, on 1.1.2-alpha.2):** the 12-32 now moves in P-MF, the lag is gone and AF-ON works (so the 12-32 has a
position table, and §43's fallback isn't taken). The OM 12-45 seemed fine too. One fault: Custom Menu A > AF Mode > Still Picture shows a blank row
after C-AF+TR. The SCP shows P-MF.

**Cause (D).** The SCP's AF cell gets its six entries from our copy of the setting bar (record 11). The menu doesn't use the bar: it looks up a setting
group's 20-B record in the table at `0x60f94328` (`0x60cddb0f`), and group 15 (AF Mode: 290, 291, 537, 540) at `0x60f94454` points at four 36-B rows
(`0x60f92990`). Each row has two pointers to copies of the same 5-entry value list (+12 and +28, counts at +16 and +32; `0x60f903b0` and `0x60f8e2b4`,
identical). With P-MF set, 290 holds a sixth value the list doesn't have: a blank row.

**Fix (from the other agent's `custom-menu` branch, taken on its own).** At load, the block copies the record, the four rows and the list, adds a sixth
value (9, with the SCP cell's string 3301, as `row_text`), and points the Still Picture rows (290, 537) at it with count 6. Movie (291, 540) stays stock. A
hook at `0x60cddb23` (5 bytes, at the match: d1 = the record, d3 = the group) hands back our record for group 15 (entry 14, `ext_afmenu`). Setting
bar record 12 has its own copy of record 11's lists (byte for byte the same), so it gets our six entries too.

The rest of `custom-menu` (the Custom Features tab) waits for the next release: its state words `0xa1c18b2c`/`0xa1c18b30` lie in a stock table
(`0xa1c18b10`, 8-B entries; stock writes `0xa1c18b30` at `0x6021f224`), it writes into the loaded icon sheet at a fixed heap address, and its emulator image
no longer matches the flash image.

**Checks (X).** `make_ext.py` (block 10,798 B stored, 3,076 B left; emulator image within 4 B of the flash image), `preflash.py` all pass (against L6w only
the hook and the stubs' sections differ; the loader suite now also checks record 12). In om-emu: Still Picture lists P-MF as its sixth entry, Movie keeps its five;
choosing S-AF and then P-MF there sets Still Picture to each; on fresh starts `postest`, `followtest`, `taketest`, `lensdroptest`, `touchtest`, `touchshoottest`, `levertest`.

**Camera (C, flashed 2026-12-22, released as 1.1.2-alpha.3).** The menu's AF Mode › Still Picture lists P-MF; choosing it there sticks after power-off and
on and shows in the Super Control Panel. The Super Control Panel and the distance setting work as before.

## 45. L6z: correcting a lens that lands off the distance set (2026-12-22; om-emu = X, camera = C, inferred = I)

**Report (issue 4, clarence-35, 2026-12-22, alpha.2, Panasonic 12-32 at 12 mm).** Set 10 m: the bar shows about 15 m. Set 0.5 m: about 0.75 m. Infinity: infinity.
The miss changes as the lens zooms; at 32 mm it usually lands on the distance.

**Reading (I).** The same ratio (1.5) near and far means the scale in 1 / distance is off, not the table's shape or timing. P-MF spaces the six table entries
from infinity to the nearest focus the lens reports for the zoom step (record + 654 + 16 n). The 12-32 focuses to 0.2 m at 12-20 mm and 0.3 m at 21-32 mm, and
0.3 / 0.2 = 1.5. A table spaced for 0.3 m at every zoom would fit all three readings. Not checked: we have no 12-32.

**Fix: check after the move (`premf_fix`, called from `premf_tick`).** Only for lenses moved by position (the 12-32, and lenses that never answered DST_ABS).
Once the lens has got there (record + 38 within 3 steps of the position sent), its own distance (record + 12, mm; what the bar shows) is compared with the
one set. More than 1/16 off: a factor `premf_k` (x 1/1024, 0 = none) becomes k x reported / set, and `premf_target` scales the nearest focus by it. The new
position differs from the last, so the existing check sends it.
- At most two corrections per drive and zoom step; `premf_k` stays between x 1/2 and x 2.
- Kept while the lens stays on, so the next distance starts corrected. It is cleared when the lens goes.
- Not for infinity or the nearest end, which the table holds exactly, nor for reports of 0 or past 65 m.

**Checks (X).** `make_ext.py` (block 11,046 B stored, 2,820 B left). `preflash.py` all pass (against L6y only the block differs). The new
`fixtest.mjs` (the 12-32's identity, the 14-42's table): lands 3% off, left alone; lands at 15 m for 10 m, k = 1536 and moved to the table's 10 m with
the nearest focus x 1.5; the next distance (0.5 m) is sent corrected; infinity, far-off reports and lenses moved by distance are left alone; the factor stops
at x 1/2; lens off and on clears it. On fresh starts: `postest`, `followtest`, `taketest`, `lensdroptest`, `touchtest`, `touchshoottest`, `levertest`.

**Camera (C, flashed 2026-12-22, released as 1.1.2).** P-MF works with the Panasonic 14-42 and 20 and the Olympus 12 and 45. The distance shown for the same
subject varies a little between lenses (I: each lens's own distance report). None of them is moved by position, so the correction itself wasn't exercised.

**Open (C).** Whether the 12-32's reported distance is as reliable as its table. If it is coarse, the correction could still miss. clarence-35's bar readings suggest it
tracks.
