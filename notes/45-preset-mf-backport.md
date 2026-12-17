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

## 6. Next steps

1. The zero-flash U_SHELL test of §4 (the user runs it; needs the camera).
2. Find E118's call path behind `lens focus` (the U_SHELL handler → the lens focus API) so a patch can call it.
3. Map E130's `fcs_focus_limit_drive_exec` and `_calc_ff` (the strings have no direct pointer refs; find them through
   the debug-print table or the focus task's dispatch) to see when and how it drives.
4. Map how E130's SCP shows Preset MF among the focus modes (the flag-over-MF pattern), against E118's S-AF+MF entry.
