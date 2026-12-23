# 25 — Back-port and unlock candidates (2026-12-05)

Static check only: nothing built, nothing run on the camera. Addresses are E-M5 II 4.1 block-0 CPU addresses
(base `0x60021020`; the PEN-F 3.1 block 0 uses the same base).

## Method

1. **PEN-F vs E-M5 II:** every printable string (≥ 6 chars) of all four decoded blocks of both firmwares, set-diffed
   (4,047 PEN-F-only, 3,996 E-M5 II-only), then grouped by feature.
2. **Upstream Caduceus (E-P7):** each feature in `caduceus-ep7/README.md` and `docs/FEATURE_GAPS.md`, checked for an
   E-M5 II counterpart in code (byte patterns, strings, UTF-16 menu text).
3. **Look-file fields:** every non-zero byte in the official `LOOKS.BIN` v0.36 (v4, 32 looks) compared with what
   `cc_stub.s` reads.

## Results

### A. Look-file fields: nothing missing

Every byte the official pack sets is read by the port: hue/light 0–23, grain 24, WB 25–27, effect 28–29, flags 31,
tone 32–44 (blacks/whites/H/M/S + saturation nibbles), class 45, mask 46, halation tint 47, and v4 ext curve + matrix.
Byte 30 (`vignette`) is 0 in every look. Art effect, VigFix and Sharp are **profile** settings in upstream's
`BUNDLES.BIN` and the on-camera editor, not `LOOKS.BIN` fields, so a look pack never carries them.

### B. Ranked candidates

| # | Candidate | Source | Evidence | Effort | Value |
|---|---|---|---|---|---|
| 1 | **Focus stacking** (in-camera composite) | Hidden in E-M5 II 4.1 itself (unlock, not back-port) | Full engine present: `recordMediaFocusStacking()` combine, `EvRecRecordMediaStacking`, `Take_Check_Focus_Stacking`, `fcs_check_focus_stacking_enable` with lens allowlist `0x605e3c30` (`0x1012, 0x1019, 0x1020, 0x1023–0x1027`, `0xffffffff` end; the E-P7 list plus `0x1034`), properties `MODE_FOCUS_STACKING{,_ONOFF,_ENABLED_LENS}`, UTF-16 menu text "Focus Stacking" ×3 in block 1. The PEN-F has only `api_rec_dummy_Take_Check_Focus_Stacking`. Menu and help text are in the E-M5 II's own resources (see D), so it may be stock but lens-gated rather than hidden. | Unknown: the gate is not traced (menu row visibility, model flag, or lens list). **Zero-flash first test exists:** U_SHELL `mcon focus stacking 1` and `mcon focus lens <a> <b>` (stacking-lens flag) | High (macro) |
| 2 | **Movie recording limit** 29 min / 2 h → 9 h | Upstream (camera-tested) and the published PEN-F patch | Routine byte-identical to PEN-F `0x605662ee..` at **`0x60555855..`**: `mov 1740,d0` at `0x60555885` (imm `0x60555886`, `cc 06`), `mov 7200,d0` at `0x6055588b` (imm `0x6055588c`, `20 1c`). Upstream sets both to 32400 (`90 7e`). | **Trivial:** 4 bytes, no code space. File-size split and heat limits still apply. | Medium |
| 3 | Sharpening off per look | Upstream | E-P7 forces the sharpening job off per profile. No look-file field for it (A above), so it would need a new field or a rule (e.g. B&W/grain looks only). Pipeline site not traced on the E-M5 II. | Moderate | Low–medium |
| 4 | OM-Log400 for movies | E-M1 Mark I fw 4.x (same TruePic VII), **unverified** | E-M5 II has no log curve: no `OM-Log`/`Log400`/`MovPicMode` strings, and the port's `log` base curve already falls back to native Flat (`GAMMA_FLAT_LUT 0x60607904`). Upstream's log is an E-P7-only hidden table. A table copied from the E-M1 firmware, like the PEN-F builder, is conceivable but needs that file and a movie-path hook. | Hard, research | Medium (video) |
| 5 | Lens Info Settings (manual-lens name, focal length, aperture in EXIF) | PEN-F | `MODE_OLD_LENS`, `set/get/init_Old_Lens_Info`, `REQ_OLD_LENS_REGISTRATION`, `Take_*_Old_Lens_Info`: PEN-F only. Needs menu screens, text entry, settings storage. | Hard | Medium |
| 6 | AF Targeting Pad (touch AF while at the EVF) | PEN-F | `STS_TOUCH_EV_ACTIVATE_EVF_TOUCHPAD`, `setEVFTouchPadAreaCameraRotate`, `scrollThroughTouchPad`, "AF Targeting Pad": PEN-F only. Deep GUI/touch code. | Hard | Medium–high for EVF users |
| 7 | Monochrome Profile controls | PEN-F | `MonochromeCreatorLevel/Shading/Granular`, `MonoFilter`, `MonoColor`, `MODE_COLORTONE_MONOCHROME_CREATOR`. The port already has 10 B&W stocks and hardware grain; only the shading (vignette) effect is new. | Moderate–hard (UI) | Low |

### C. Checked and ruled out

- **Focus bracketing:** stock on the E-M5 II 4.x (Focus BKT), nothing to do.
- **Upstream log video:** depends on E-P7 hidden effect ids 2000/2001 and properties `0x4501`/`0x91b1`; none exist here.
- **Flat:** already a stock E-M5 II picture mode.
- **Color Profile Control UI** (`MODE_COLORTONE_COLOR_CREATOR_2`): the engine is already back-ported and the looks drive
  it; a manual editor duplicates the Control Panel.
- **Lens vignette correction off:** the E-M5 II has a stock Shading Comp. menu item.
- **Creative dial / PICFUNCTION keys / ISO-WB direct dials:** PEN-F hardware controls.
- **XPan / 21:9, 4K bitrate, LCD colour fix, Live ND, movie/AP colour profiles, dial/button remaps, Lowest S/S,
  vertical-video flag:** E-P7 UI or hardware work with no E-M5 II trace yet; no counterpart checked beyond strings.

### D. Hidden-feature sweep of the E-M5 II firmware itself

Method: all 3,171 `MODE_*` setting names in block 0, and all 65,561 UTF-16 menu/help strings across the four blocks
(compared with the PEN-F's 69,862), searched for features the E-M5 II does not advertise (Pro Capture, Live ND, Starry
Sky AF, OM-Log, C4K/4K movie, zebras, AF limiter, Preset MF, Bluetooth, TIFF, tethering, movie pre-capture, extra ISO).

- **The menu resources are model-specific**, not a shared multi-model pack as on the E-P7: "Focus Stacking", its help
  ("Images are then stacked.") and its error text ("Focus stacking error." / "Image composite failed.") are in the
  E-M5 II block 1 in every language and absent from the PEN-F. **So focus stacking may be a stock option that is only
  offered with a lens on the allowlist, not a hidden one.** First check on the camera, with each lens owned: Shooting
  Menu 2 › Bracketing › Focus BKT: is there a stacking choice?
- **Movie pre-capture** (`MODE_EXPOSE_PRECAPTURE_MOVIE`, `PrecapSwitch`, `PrecaptureFrameNumber`,
  `AVSCA_INF_PRECAPTURE`): identical in the PEN-F, and no menu or help text in either. Shared-library remnant; low
  confidence that a working path exists.
- **No trace at all:** Pro Capture, Live ND / digital ND, Starry Sky AF, OM-Log, C4K/4K movie, zebras, AF limiter,
  Preset MF, Bluetooth.
- **Already stock:** High Res Shot, Silent/Anti-Shock, flicker reduction, Keystone, Fisheye correction, Slate tone,
  Time code, 4K time-lapse, Live Composite/Bulb/Time, Focus Peaking, ISO 25600, USB tethered shooting (user,
  2026-12-14: works via OM Control. The firmware has a PC camera-control mode, `PC_CAM_HDMI` /
  `SUB_APPCHG_PC_CAM_HDMI`; the earlier "no trace" came from a search for a tethering name that isn't used).
- **Compact-camera scene names** (`EXPOSE_BIRD`, `AUCTION`, `3D`, `MUSEUM`, `TIFF_S`, `MEDIA_SLOT2/3`, …) are shared
  setting-name tables, not usable features.

### E. OM System bodies and the other Caduceus ports

No OM firmware is on disk here; this is from upstream's `docs/BODIES.md`, `OM3_NOTES.md` and `OMC_FEATURES.md`.

- **No code back-ports from OM bodies.** The PEN-F works as a donor because it is the E-M5 II's own generation: the
  copied builder's surroundings are byte-identical. The OM-5 is TruePic VIII (E-M5 III line), the OM-1/OM-3 TruePic X;
  even against the newer E-P7 only 22–28 % of edits match across the OM series. Their headline features (Live ND,
  Pro Capture, Starry Sky AF, OM-Log, subject detection) have no trace in the E-M5 II (D above) and depend on newer
  sensors and processors.
- **Ideas worth reimplementing, from the family ports:**
  - E-M1 Mark II port (emudojo): **focus stacking on every lens**, i.e. the allowlist removed. Directly relevant to
    B1 if the E-M5 II's stacking turns out to be lens-gated.
  - E-M10 Mark I port (Meghnus, [om10mi-mods](https://github.com/Meghnus/om10mi-mods), Apache-2.0, v94): 60-minute
    video limit (same idea as B2), and an **on-camera PEN-F-style colour wheel**
    ([guide](https://github.com/Meghnus/om10mi-mods/blob/main/docs/GUIDE-COLOR-WHEEL.md), reviewed 2026-12-06). The
    E-M10 I is the E-M5 II's generation (TruePic VII), so it is the closest precedent; its addresses do not transfer
    (notes/06). For future consideration:
    - **On-camera sector editor.** 12 sectors × H/S/L −7..+7, edited with the dials, live view matching the JPEG,
      kept after power-off. They put it on the ART dial position (art filters then only via the menu). For us: "tweak
      the current look's sectors" or a user slot inside Color Creator, keeping ART. Cost: new key handling and
      drawing, a persistent-settings write (never done here; the riskiest part), and code space (the section tails
      are full, but the reclaimable help strings hold ≈ 12 KB: notes/28).
    - **Key hint on the editor screen**, drawn with the screen's own draw call on layer 1 and its palette
      (their `docs/DEVELOPMENT.md`). Same technique could label our Color Creator wheel.
    - **Status line in the mode guide** ("COLOR WHEEL / RECIPE ON or EMPTY"). Ours could show the pack name or
      "no LOOKS.BIN" for Color Creator.
    - **Limits they report that may apply to us, to check on camera:** very dark and very pale pixels in a hard-pushed
      sector spread into neighbouring colours (sector HSL in general); and after RAW Data Edit the recipe only
      applies after a key press. Our looks have not been tested through RAW Data Edit.
  - OM-5 Mark II port (xulfr): Live ND32/64; upstream's E-P7 version averages Multiple Exposure frames (early alpha).
    The E-M5 II has Multiple Exposure; hard.
  - OM-3 port (androidfanman): Art Effects in live view, look names drawn as pictures, value labels per sector.
- **Looks already cross over:** the shared Control Panel exports the same looks to the OM-3, so one pack serves the
  whole family.

### F. Zoomed Rec View for focus checking (user idea, 2026-12-05)

**Status: parked (2026-12-05), concept recorded for later.** Open decision when resumed: on demand (OM-style) or
automatic. First step then: the zero-code `sdk macro` probe below.

After each shot, show the Rec View magnified on the focus point. Not stock on the E-M5 II as an automatic option.

- **The camera already draws a zoomed Rec View, in one place:** AF Focus Adjustment (`OlyApiAfFinetune.cpp`).
  After its test shot it shows the picture magnified: `AfFineTune: excuteZoomRecview`, `getNextZoomRate`,
  `rcvRequestDisplayRecview`, `rcvEndShootingPicture:Recview`. Same in the PEN-F.
- Playback magnification is there too (`_current_enlarge.mode/rate/...`, "magnifying power : 1 - 14",
  `getEnlargeInfo`), and Rec View state (`getRecViewState`, `getRecViewInfo`). The AF position is a capture field
  (`AF_POS`), and Olympus records the AF point in the maker notes.
- **Traced (static): that zoom is a stub on the E-M5 II.** `excuteZoomRecview` (`0x60b996ed`) gets the
  `OlyApiShooting` singleton (`0x607462fc`, object at `(0x615e0a60)`, vtable `0x609b3f18`, from
  `OlyApiShooting.cpp`), calls `getRecViewZoomRate` (vtable +632) and then `zoomRecView(rate)` (vtable +612). In this
  firmware +632 is `0x60749cd9` = `clr d0; retf` (rate always 0) and +612 is `0x60749b9e` =
  `mov 0xf0000028,d0; retf` (an error code, "not supported"). The AF-adjust component is shared code; the E-M5 II's
  shooting API never implemented Rec View zoom. Nothing to reuse there. User confirms: no zoom in the immediate review.
- **PEN-F 3.1 is the same:** `OlyApiShooting` vtable `0x609a48b8` (ctor `0x60736a4a`); its AfFineTune also calls
  +632 / +612 (`0x60ba49c3..`), and +612 `0x6073a290` is the identical `0xf0000028` stub, +632 `0x6073a3cb` returns
  0. No other firmware is on disk to compare (E-M1 Mark I / E-M10 II would be the same-generation donors to check).
- **Reference behaviour on OM System bodies (user-supplied, not verified here):** on the OM-1 / OM-1 II / OM-3 /
  OM-5 II, the Magnify button pressed during Rec View puts a zoom frame on the shot's AF point (or detected eye) and a
  second press jumps to a preset ratio; a default playback zoom ratio can be set; and the dials zoom in Rec View
  directly. So the newer bodies implement what the E-M5 II/PEN-F stub leaves out. Their code is TruePic X and not
  portable; the behaviour is the design to copy.
- **Design options:** (a) automatic zoom after every shot; (b) OM-style, on demand: Magnify (or a dial) pressed during
  Rec View jumps to the new frame in playback, zoomed. (b) costs nothing on shots that are not checked and matches the
  newer bodies.
- **Remaining route: drive stock playback zoom with key events.** The firmware has a key-event layer:
  `SEND_KEY_PLAY_ON/OFF`, `SEND_KEY_EXPANSION_ON/OFF` (magnify), `SEND_KEY_ZOOM_UP/DOWN_*`, and U_SHELL
  `sdk macro rec/play` replays recorded `0x02xxxxxx` key events (notes/17). After a shot, a hook would post Play then
  magnify, i.e. exactly the user's manual steps; a half-press returns to shooting as in stock playback.
- **Zero-code probe first:** over Wi-Fi, `sdk macro rec`, press Play and magnify by hand, `sdk macro stop`, take a
  shot, `sdk macro play`. If the camera lands in zoomed playback of the new frame, injected keys are enough. Read the
  `sdk` handler before running it.
- **Open:** where stock playback zoom centres (centre or AF frame); centring on the AF point needs the last shot's AF
  frame and the playback scroll position (`scroll_pos`, `_current_enlarge`), which is more tracing.
- **Effort:** moderate for "Play + magnify after each shot"; hard for centring on the AF point. Risk: a stuck
  playback/UI hang (battery pull), not a flash risk.

### G. fenykl, E-M10 Mark II mod loader (reviewed 2026-12-06)

[atx/fenykl](https://github.com/atx/fenykl) (MIT), E-M10 Mark II firmware 1.4, the same 2015 generation as our body.
A flashed boot stub runs a C payload (`FENYKL.BIN`) from the card; we keep fixed hooks and use only its research.
Every address must be found again in our 4.1. The user's picks are the three below, plus the free-space point.

- **Free space in the boot region (most useful now).** fenykl puts its loader stub in `0x6005B7C0..0x60060000`,
  0xFF padding that, per fenykl, `main_init` loads and nothing references. **Our stock image has the same run at nearly
  the same address: `0x6005b8c0..0x60060000`, 18,240 B of 0xFF** (then 16 zero bytes at `0x60060000` and more 0xFF to
  `0x60068000`; also `0x6011de35..0x60120000`, 8,651 B). This is the boot region `0x60021020..0x60130000`, which runs
  before the section copy at `0x60130000`, so code there would be loaded before every section, removing the
  load-order rule. Not yet known whether our boot copy includes that run (L1b showed gaps between *sections* are
  not loaded). **Zero-flash check:** U_SHELL `memdump` of `0xa005b800` (512 B) and `0xa005fff0` (64 B): 0xFF in RAM
  matches the flash bytes and means it is copied (RAM does not power up as 0xFF). Then find what loads it and its
  end, and a data-marker flash step (as L1b) before any code goes there.
- **Custom-menu tab** (`sdk/docs/ui.md`): a 12th Custom-menu tab drawn by the stock menu code (rows, value lists,
  help, paging); fenykl patches menu table words only. For us: a "Caduceus: loaded / pack name / version" row,
  and later settings (grain on/off, B&W mode). Needs our menu tables and a place to keep settings.
- **HUD text on live view** (`sdk/docs/hud.md`): text widgets in the stock live-view font and colours, placed in the
  GUI's info panel, updated every ~100 ms. For us: the current look name in live view, and fenykl's focus distance /
  depth of field and battery % ideas. Needs a periodic task, which our hooks do not have yet.
- **Screenshot on a button** (`sdk/docs/fnfunc.md`, `sdk/docs/shot.md`): a new Button Function (ID `0x3BF`, already
  listed wherever Preview is, so no rule patch) that saves a PPM of the live view. For us: check that `0x3BF` is
  equally free in our button tables; the same entry could also cycle looks. We already have screenshots over Wi-Fi
  (`osd_screenshot.py`).
  - **Fit check (2026-12-06, static).** *Space:* fits. Only two reclaimed help strings are used; loads 1–3 have
    ≈37 KB more of the same kind (first estimate; the stricter list in notes/28 counts ≈ 12.5 KB). *Writer:* tiny. The U_SHELL `memdump` handler `0x6058a26a` (`[d2,a2,a3],44`)
    takes `d0 = argc`, `a0 = argv` (`{"memdump", NAME, ADR hex, LEN dec}`), parses them, allocates its own
    buffers and writes through the file server `0x6058202f`. Our code would call it three times with argv
    built on the stack (no image-RAM stores): OSD planes `0xbfcec800` + `3225600`, palettes `0x618c5600`
    + `2048`, GPI state `0x615e8500` + `512`. `osd_screenshot.py` already turns those into a PNG. About 100–150 B.
    Live view is not included (its buffer address is not known on our body; fenykl's img1/img2 research is
    the lead). *Trigger:* the real work. `0x3BF` appears in many 8-byte rule records next to `0x3BE`/`0x3C0`
    (`0x6037696c` onward, about 240 hits), the same shape as fenykl's remap tables. Still to find: our Fn
    settings' store lists and label tables (copied with `0x3BF` appended into a cave, pointers edited in
    flash), and the press dispatch for one hook. Still to check: that `memdump` is safe from the
    button task's context.
  - **Live view: found (2026-12-06, camera, zero flash).** fenykl reads the shown frame from the display
    controller: img1, YCbCr 4:2:2 (Y0 Cb Y1 Cr), 3,840 B per row, 720 × 480 on the LCD, 1024 × 768 in the
    EVF. **Our firmware has the same controller and register layout:** `0x60302176` reads `0x9c000038`
    (programmed img1) and `0x9c001c38` (scanned-out img1), the next accessors img2 `0x9c00003c` /
    `0x9c001c3c` and img3 `0x9c001c40`; the stride is set to `60` (× 64 = 3,840) at `0x60302b38`.
    - `0xa1c1cd14` is **not** the frame address: it reads 0 in live view (camera). It holds an address only
      while an update is pending (`0x6030245f` writes the register directly). The word at `0xa1c1cd08`
      reads `0x27`, fenykl's live-view layer-enable value, so this is the driver's state block.
    - The system shell's `mdump4` (help at `0x6009f288`) is **not** reachable from U_SHELL: "unknown Command."
    - **Memory scan** (`0xbe000000..0xc0000000`, 34 dumps, `cc_profiles/find_lv_frames.py`): two frames,
      **A at `0xbe47d3c0`** (the same address as fenykl's E-M10 II, `0x3E47D3C0`) and **B at `0xbe871bc0`**
      (A + 1,080 rows); the next slots at that spacing hold no image. Each is the 4:3 picture with 40-px
      black bars at the sides. YUYV decodes with correct colours, and the OSD (scanned in the same session)
      lines up when both are stretched to the 800 × 600 canvas.
    - **Fixed across power-ons (camera, 2026-12-06):** two later captures, each after a power-on, read both
      frames at these addresses with live view in them (shooting screen; Color Creator wheel with
      "02: Astia"). Still to check: the EVF (`--evf`).
    - The colour wheel ring is not on OSD plane 2 (only its labels are), so `--capture` now dumps all three
      planes by default (12 dumps; `--main-plane-only` for the old 8).
    - **Colour wheel ring: not found yet (camera, 2026-12-06).** A 12-dump capture of the Color Creator screen
      shows live view, "03: Cl. Chrome", the Color/Vivid labels and hints (plane 2), the grey name bar
      (plane 1) and a 20 × 20 block of out-of-palette indices at top left (plane 0, the magenta square), but
      no ring. The ring is a smooth full-colour gradient, so it cannot be a 12–256-colour OSD plane; it
      must be on an image layer (img2 or img3; fenykl: MENU and the EV control take img2).
    - A second 32 MB scan with the wheel on screen (`0xbe000000..0xc0000000`): a **third live-view frame
      at `0xbec663c0`** (A + 2 × 1,080 rows) is in use on this screen (it was empty in plain live view), so
      the capture should dump all three. No other image at 3,840 B per row. Most other changed areas were
      only cleared to 0xFF. `0xbfb10000..0xbfc5d000` is an 896-wide 8-bit OSD-style work buffer
      (grid lines, Wi-Fi and touch icons, "RESET"), not the ring. The ring's buffer is outside this
      range or in another format. Next: find where the Color Creator screen sets img2/img3 (the
      `Disp_LayerCustom` / `Disp_Direct_Custom` img2/img3 paths, strings at `0x603bafdd`, `0x603c19ac`)
      to get its address and format statically; reading the controller registers stays off limits.
    - **Layer trace (2026-12-06, static).** The driver writes the img2 address (`0x9c00003c`) only in the
      full layer setup `0x60303194` (from a record: +0 img1, +4 img2, +8 img3, +0x20.. the OSD layers),
      called from the display-mode setups `0x602fd79a`..`0x602ff97d`. img3 also has a **runtime setter**
      `0x603021e1` (address != 0: write `0x9c000040`, enable bit `0x08`; 0: clear the bit), called only
      from `0x602fec48`. That takes a buffer ID, gets its address from `0x60531c12` (ID → address via the
      runtime pool descriptors listed at `0x606455a4`, 81 entries; not readable from the file) and keeps it
      in RAM at **`0xa1c1ab58`** (img1/img2/img3 copies at `0xa1c1ab50/54/58`, also written by the setups
      `0x602fd1f8`..`0x602fdb02`). `0x602fec48` is called from the message handler `0x602f11a3` (cases 1/2 set,
      4 clear). So an overlay switched on while the camera runs, like the wheel, is most likely img3.
    - **Next camera step:** `--capture` now also dumps `J` (`a1c1cd00`, 256 B: layer-enable copy at +8) and
      `K` (`a1c1ab00`, 256 B: layer address copies at +0x50..0x58), and the decoder prints them. A capture
      with the wheel on screen shows which layer is on (`0x08` img3, `0x10` img2) and its buffer address;
      a following session dumps that buffer.
  - **Tooling.** `osd_screenshot.py --capture` (one Wi-Fi session, read-only): frame A as `L`/`M`, frame B as
    `N`/`O` (EVF, `--evf`: frame A as `L`..`O`), then the OSD (`P`, `S`, `2`, `3`). `--src` writes
    `live_view.png` / `screenshot.png` and `_b` versions for frame B. `ushell.py` refuses `mem_put*` and any
    memory read of the display controller's registers (`0x9c000000..`, `0xdc000000..`).
- Also there, not picked: extra Picture Mode entries (`pmode.md`), pre-capture (`precap.md`), own image-DSP
  programs with a Python assembler/emulator (`dsp.md`), R/B swap for IR.

### H. Screenshot on a Button Function (2026-12-06, static)

Full research record: **[notes/27](27-button-function-screenshot.md)**. In short: fenykl's Button
Function design maps onto our 4.1 with flash-time data edits. Ghost function ID `0x3d1` (fenykl's `0x3BF`
does not occur here); nine button settings with their value lists, settings map and key codes; the
picker's label tables and the eleven Custom-menu rows; the press caught by our existing HLS hook; and a
screenshot routine that writes a finished 24-bit BMP with `fileif_fwrite` (`0x6058c5b7`). Open points and
the test plan are in notes/27 §8.

### I. Live readouts: focus distance, depth of field, battery %, focus meter (2026-12-06, static)

fenykl's main plugin shows these on the live-view INFO screen (`feat_focus.c`, `main_dof.c`, `main_batt.c`,
`main_fmeter.c`; `sdk/docs/hud.md`). Two halves: the numbers, and putting them on screen.

**The numbers: all present on our 4.1.**

| Value | E-M5 II 4.1 | Notes |
|---|---|---|
| Battery voltage | u16 `0xa1bf841c`: A/D channel 4, 10-bit ("vbat16"), stored by the power-source check `0x60077a03` | corrected 2026-12-08 (see below): the words at `0xa1bf8418` / `0xa1bf841a` are the body and grip battery **temperatures** (channels 13 and 25) |
| Battery level (icon) | u16 `0xa1bf840e`, `0x60079b13` (`api_system_Get_BatteryLevel` `0x602ecf6b`) | the stock coarse level |
| Focus (object) distance | `*(*(0xa1c00608) + 0xC)`, u32 mm, `0xFFFFFFFF` = infinity | lens record pointer `0xa1c00608` (lens 0; `0xa1c0984c` lens 1) via `0x6014ff1b` (`lens_info_get`); the status parser `0x6015188b..0x601518b7` stores raw × 5, `0xFFFF` → −1: fenykl's encoding exactly |
| Focal length | u32 `0xa1c1371c` "focal_length_official.current" (min `0xa1c13720`) | printed by the debug code at `0x601763cd`; unit to confirm |
| Aperture | property `0xA03A` (8 uses here, as on fenykl) | via `PROP_GET` `0x60076bc6` |
| Focus meter | AF contrast evaluation (fenykl: `fcs_af_eval_*`, a client on the contrast driver) | the hard one; ours has the `fcs_*` family (`fcs_lens_mfts_*`, `fcs_lens_iaf_chg`, ...) but it is not traced |

Battery % needs a calibration of the 8-bit reading (fenykl uses a generic Li-ion rest-voltage curve on a
calibrated millivolt scale); depth of field is arithmetic on distance, focal length, aperture and a circle of
confusion (fenykl `main_dof.c`).

**Zero-flash check of the numbers** (one Wi-Fi session each, read-only, names free on the card):
```
file memdump B a1bf8400 64        battery record (+0x0e level, +0x18 body, +0x1a grip)
file memdump R a1c00000 4096      lens record pointer 0xa1c00608 and, likely, the record
file memdump F a1c13700 64        focal length (+0x1c current, +0x20 min)
```
Repeat with focus near / far (MF), zoom wide / tele, and at two battery levels; the words that move are
confirmed. If the record is not inside `a1c00000..a1c01000`, the pointer read there gives its address for a
second session.

**fenykl's battery readout, as built (read 2026-12-07; `sdk/projects/main/feat_batt.c`, `main_batt.[ch]`,
`main_layout.h`, `sdk/lib/hud_em10ii.c`, `sdk/docs/hud.md`, branch `master`):**
- **Placement:** a separate "73%" item in the free top-left corner of the still live-view info panel (x 12, y 13,
  64 wide, 23 high on the panel's 640 × 480 layout), left of the Wi-Fi button. The stock battery icon is left alone
  (`feat_batt.c`; its README says "instead of" the icon, the code does not). Hidden on AC/DC power, in movie, menus and
  playback (the panel is gone there). The battery layout is marked "not yet checked on the camera".
- **Drawing:** a copy of the panel's ISO item record (image item, type `0x8003`), created with the GUI's own widget
  factory, appended to panel id 10, and given an image with the image-handle setter; three panel class slots replaced
  (create, destroy, GUI OnMessage). The image is a stock image record (type `0x0E`, 8 bpp, RLE fmt `0x03`, palette
  indices of OSD layer 1): digits from stock image font 14 (ids 1120–1132), "." from font 25, other characters from the
  UI font via `gpi_get_glyph`, scaled with an outline. Green > 50 %, yellow > 25 %, red below.
- **Timing:** its task computes the value about once a second and redraws only when the shown percent changes; the GUI
  swaps the image on a posted event at most every ~100 ms.
- **Value:** `vbat16` at `0xa1bf8414` (mean of 4 A/D samples, 1 Hz), only when the source check is on (`0xa1bf840a`)
  and the source word `0xa1bf8408 == 0x200` (battery). 9.77 mV per count (uncalibrated, from the E-PL3; one meter point
  7.999 V ≈ 820 counts), 2 cells, live view reads ~7 counts low; median of 5, 1/8 EMA, 1 % hysteresis; generic Li-ion
  rest curve per cell (3.20 V 0 %, 3.50 5 %, 3.62 10 %, 3.70 20 %, 3.74 30 %, 3.78 40 %, 3.82 50 %, 3.87 60 %, 3.92
  70 %, 3.98 80 %, 4.06 90 %, 4.15 V 100 %). On our 4.1 `0xa1bf8414` is unused (property `0x314A`, 0); our pack voltage
  is channel 4 at `0xa1bf841c` (below). fenykl's curve is for 4.2 V cells; ours charge to 4.35 V.

**Battery: temperature and voltage on the camera (2026-12-07/08).** Four read-only sessions, `file memdump` of the
battery-check record (`0xa1bf8380`, 512 B; three dumps ~10 s apart each time, live view on, Wi-Fi on, no grip) and
of the battery tables' pointers (`0xa16dc000`, 512 B). Raw files `BA4`–`BA10`, `PT1`; logs in `firmware/batt_probe/`.

*Which channel is which (from the code):*

| Word | A/D channel | What it is | Evidence |
|---|---|---|---|
| `0xa1bf841c` (u16, 10-bit) | 4 | **pack voltage** | printed as "vbat16" (`0x60077b07`); read and stored by the power-source check `0x60077a03`; the level code uses it (`0x60077563`, `>> 2`) |
| `0xa1bf8410` (u16) | — | power source: `0x200` = battery | set by the same check (`0x60077aab`); fenykl's `0x200`, 8 B later than on the E-M10 II |
| `0xa1bf8412` (u8) | — | source check on (1) | |
| `0xa1bf8418` (u16) | 13 `>> 2` | **body battery temperature** (thermistor) | written by "tmp body" `0x6007763a`; `0x600777d8` sorts it into three bands that pick the threshold row |
| `0xa1bf841a` (u16) | 25 `>> 2` | grip battery temperature; 240 = no sensor (no grip) | "tmp pbh" `0x60077650` |
| `0xa1bf8404` / `06` / `08` | 13 / 25 / 5 (10-bit) | full-resolution copies from the check at `0x60078fb0` (13 = body temperature; 25, 5 not identified, nearly constant) | |
| `0xa1bf840e` (u16) | — | the camera's battery **level**: 100 / 75 / 50 / 1 | setter `0x60079b1c` (also property `0x1372`) |
| `0xa1bf8414` (u16) | — | fenykl's `vbat16` address: unused here (0; set from property `0x314A`) | |

The getters named "vbat now / body / pbh" (`0x60079b62`, `0x60079b86`, `0x60079b98`) return the temperature words
`0x8418` / `0x841a`; only the voltage path prints "vbat16".

*Readings:*

| Session | Battery state | Voltage (ch 4) | ch 4 `>> 2` | Temperature (ch 13) | ch 13 `>> 2` | Level |
|---|---|---|---|---|---|---|
| `BA4`–`BA6` (12-07) | part-used, icon full | **769** | 192 | 487 | 121 | 100 |
| `BA7`–`BA9` (12-07) | icon flashing red, after long Wi-Fi use; **7.35 V at rest** by meter | **760** | 190 | 417 | 104 | 50 |
| `BA10` (12-08) | straight off the charger (charger output 8.7 V) | **766** | 191 | 482 | 120 | 100 |

Temperature reads lower when the battery is warm (after long use, and fresh from the charger): an NTC thermistor.
Battery: rated 7.6 V, i.e. 3.8 V per cell, high-voltage cells charged to 4.35 V per cell (8.7 V pack, the charger's
rating). Meter on the battery contacts after the red-icon session: 7.35 V on the pack pair, 6.56 V on a pair with the
sense contact.

*How the camera turns voltage into its level (`0x60077889`):* the 8-bit voltage `v` (ch 4 `>> 2`) is compared with a
three-byte row `(t0, t1, t2)`: `v ≥ t1` → 100 (75 in one state branch), `v ≥ t2` → 50 (flashing red), below `t2` → 1
(empty) once a second check agrees (`0x60079307`). **`t2` is the cut-off, our 0 % reference.** The rows come from
tables in the firmware image, found through RAM pointers (camera, 2026-12-08): `0x616dc1b8` → `0x60115194` (battery,
627 rows × 3 B) and `0x616dc1c0` → `0x601158ed` (the other source, `0x204`); `0x616dc1c8` → `0x60116046` and
`0x616dc1cc` → `0x60116082` (per-temperature rows). The row index comes from the camera state and the temperature band
(`0x600776e6`, `0x60077804`). Values 147–196 (8-bit); in every row `t0 = t1`. Our three readings fit only rows with
`t1 = 191` (100 at ≥ 764 in 10-bit counts); their `t2` is 161–190 (about 644–760 counts) depending on the row.

*Open:* the voltage word moved only 769 → 760 from "full" to the red icon, and the fresh battery read below the
part-used one, so either channel 4 has a narrow, offset range or it varies with load from moment to moment. To settle:
a series of dumps through one discharge (voltage word, temperature, level), and the exact row the level code uses.
*History:* the first notes on 2026-12-07 took channel 13 for the voltage and derived a 17.6 mV/count scale and a
load-sag estimate from it; both are withdrawn.

**Putting them on screen: the hard half.** fenykl runs its own task every 100 ms and adds image widgets to the
live-view info panel by swapping three GUI methods at run time (the panel's OnCreate and destroy, the GUI
app's OnMessage), copying the ISO item's widget record, rendering text in the stock font into 8-bit images,
and posting a private GUI event to swap them; it also rebuilds the panel once at boot. For us that means:
static vtable edits in flash instead of run-time swaps (allowed), the info panel's class, widget record and
image records found on our body, the GUI's font and glyph renderer (fenykl: `gpi_get_glyph`, RLE fmt 0x09),
and **a periodic driver**, which we do not have (our hooks run on events). Estimate: 2–4 KB of code (fits
the caves, notes/28) and the largest research step so far.

Cheaper routes, each with a catch:
- **Text the firmware already redraws:** our `GetString` hook can replace any string id when the GUI asks
  for it (the SCP and Live Control labels are asked on each redraw). A readout in such a label (e.g. the
  SCP's Picture Mode label: "Velvia · 2.3 m · 78 %") costs little, but updates only when that screen redraws.
- **Into the photo:** write distance, depth of field and battery into EXIF next to the look name (our EXIF
  hook), shown on the playback INFO screen we already changed. Not live.
- **On a button:** the Button Function entry (notes/27) could show a one-shot readout instead of a
  screenshot. Needs a way to draw it.

**Using the GUI's own event stream as the periodic driver (2026-12-06, static).** Instead of fenykl's task:

- **Every GUI event passes one filter.** The GUI main loop calls the event filter
  `call 0x60cec1d1,[d2,a2,a3],168` at **`0x60bb43dc`** (`a0` = `a3` = the event record, its first word the
  event code; the result `d0` decides whether the loop goes on). `0x60cec1d1` is a switch over event codes;
  one case is `guiEventFilter::check_Sync_Osd_update` (`0x60cece6f`, string `0x60fa884c`), others are
  `check_Rec_Disp_Event`, `DRAW_RECVIEW_SYNC`, dial and touch filters. The GUI also has timer callbacks
  (`GM_CB_ONTIMER`) and posts events with `GuiCallerImp::GESetEvent` (`0x60bad0xx`).
- **Hook shape:** the same as our HLS hook: the call at `0x60bb43dc` becomes `jmp stub`; the stub replays
  `call 0x60cec1d1,[d2,a2,a3],168`, does its work at most every *n*-th event or every *t* ms, and jumps back to
  `0x60bb43e3`. It runs in the GUI task, the right context to touch widgets.
- **What the live-view info draws with:** image widgets, not text (no `TEXT_SETTER` call from the live-view
  app `0x60c60be0..0x60c9e91c`; fenykl: the stock items are images, fmt 0x03). So a readout means an image
  record we render into (8-bit, the OSD palette) and an image handle set on a widget: either a stock item we
  take over, or a widget added at the panel's create (fenykl's way, static vtable edits for us).
- **Probe first (zero flash, RAM test like notes/26):** the stub at `0x60bb43dc` records the event code of each
  GUI event into a ring buffer in `P` with a counter; two `memdump`s some seconds apart in live view (still,
  half-pressed, panning, on the colour wheel) give the event codes and rates. That tells whether live view
  produces a steady event (e.g. the OSD sync update) often enough to drive a readout, before any drawing work.
- **Then:** find our live-view info panel's widget for a test item (fenykl copies the ISO item's widget
  record), the image record format and the image-handle setter (fenykl's `gui_image_set_handle`), and the
  stock font renderer (fenykl: `gpi_get_glyph`; ours has the `vgcFontState_*` family).

**GUI event probe: built, not yet run (2026-12-06).** Prompted by the live shutter speed: the live-view panel
redraws it on a GUI data event each time the exposure moves, and that event passes the filter at `0x60bb43dc`.
- [`probe_guievt.s`](../cc_profiles/probe_guievt.s), 118 B in the reclaimed `mvr trace` help text
  (`0x6064a2bb`, kept as `"mvr\n"`, code from `0x6064a2c0`; notes/28). The call at `0x60bb43dc` becomes
  `jmp evprobe` + 2 `nop`s; once `LOOKS.BIN` is loaded the probe logs the event code into `P+7360..8015`
  (`EVP1`, events seen, a ring of the last 64 codes, a table of up to 48 codes with counts), reloads `a0`
  from `a3`, replays `call 0x60cec1d1,[d2,a2,a3],168` and returns to `0x60bb43e3`.
- Emulator ([`verify_guievt_probe.mjs`](../cc_profiles/verify_guievt_probe.mjs), 6/6): nothing written before
  `LOOKS.BIN`; 190 events give the right counter, ring and table (full-table count too); the filter gets the
  record in `a0`; `d0` (its result), `d2`, `d3`, `a2`, `a3`, `sp` kept; writes only inside `P+7360..8015`.
- Image: [`make_guievt_probe.py`](../cc_profiles/make_guievt_probe.py) from L6g (asserts the stock string, its
  single reference, the 7 stock call bytes `dd f5 7d 13 00 b0 a8`, and nothing else changed: 127 B), staged by
  `make_ram_test_files.py --enable-last 0x60bb43dc` into `cc_profiles/build/sd_ram_test_evp`: `Q1`
  (`a064a200`, the probe) and `Q2` (`a0bb4200`, the call site, last). The names clash with RAM test 1's: stage
  and run the two tests separately.
- Session: [`evprobe_session.py`](../cc_profiles/evprobe_session.py) (one connection): before-images `D1` `D2`,
  the two loads, then four timed phases (default 30 s each: half-press and hold still; pan bright/dark so the
  shutter speed moves; the Color Creator wheel; MF focus near/far), each ending with three heap dumps
  (`A B C`, `E F G`, `H I J`, `K L M`: `0xa1400000..0xa1500000` and `0xa15d0000..0xa15e0000`, where `P` has been
  seen at `0xa1410580`, `0xa1470b80`, `0xa1474bc0`, `0xa14b0f80`, `0xa15d2880`; its address changes every boot
  and U_SHELL cannot print it). [`read_evprobe.py`](../cc_profiles/read_evprobe.py) finds `EVP1` and prints
  each phase's codes and counts and what the phase added.

### J. Wi-Fi upload / FTP with a send button (Reddit idea, 2026-12-06)

A photojournalist's wish (for the OM-1): the camera joins a phone hotspot or press network in **infrastructure
mode** and sends pictures to a small FTP server on a programmable button. Checked for our E-M5 II 4.1.

**Wi-Fi chip (from the firmware, 2026-12-06):** **Broadcom BCM43362**, rev a2, on SDIO. The camera downloads the
chip's firmware at Wi-Fi start; its identity string is `43362a2-roml/sdio-apsta-idsup-idauth-pno`, version
**220.10.27.0** (2012-10-29), FWID `01-2d041c50` (`0x6112259e`); the NVRAM text at `0x610f34d9` gives `BCM43362`,
`devid=0x4343`, `boardtype=0x0598`, `xtalfreq=26000`. The BCM43362 is **2.4 GHz only, 802.11b/g/n, one antenna,
20 MHz**: 65 Mb/s PHY at most (72.2 with short guard interval). The `5GHz` / `40MHz` strings in the driver are the
generic Broadcom driver printing what a chip reports. The firmware's build flags matter more:
- `apsta`: the chip firmware supports **station (client) mode** as well as access point;
- `idsup`: **WPA/WPA2 handshake in the chip** for client mode (no host supplicant needed);
- `idauth`: the same for the access point (what the camera uses today);
- `pno`: preferred-network offload (scans for known networks).

**Camera side:** the driver API has `wlanapi_connect_infrastructure`, `wlanapi_disconnect_infrastructure`,
`wlanapi_scan*`, and the debug table (below) has `join`, `scan`, `stamode` ("Change mode to STA"); the network
stack has a DHCP client (`ip mode dhcp`, `DHCPCrequest`) and an HTTP client/server. **No FTP protocol code:** no
`STOR`, `PASV`, `RETR`; the `ftp_cli_username` / `ftp_srv_*` fields at `0x60d7951f` are labels in a network-setting
printout only. So client mode looks present end to end; uploading needs new code (an HTTP POST to a small receiver
fits what exists better than FTP).

**The driver's debug commands:** U_SHELL `wifi olnet cli <cmd>` (group `wifi` `0x60ad0d11` → `olnet` → `cli` at
`0x60aca19d` → dispatcher `0x60ae1821`) reaches a 54-entry table at `0x60d81c80` ({name, function, help}, 12 B):
`init exit country scan scan_all scan_ssid scan_bssid scan_inc scan_repeat join adhoc dis get_mac rssi ps_on ps_off
multi apmode channel get_rate set_txpwr get_txpwr get_status ssid set_ch get_ch ap_open ap_wep ap_wpa ap_set_bi
ap_get_bi ap_maxassoc set_macfltr stop_macfltr start_macfltr bss_start bss_stop stalist stamode brateset ap_wmm_on
ap_wmm_off ap_11n_on ap_11n_off sta_rssi ap_info deauth set_stealth get_stealth get_chanlist get_ap_stat ver dbglog
help`. **Their output is not visible over Wi-Fi:** they print through `0x60023259`, which prints only when the
halfword `0x615dc6d8` is non-zero (0 at boot). The system shell's built-ins `dgpnton` / `dgpntof` (`0x60b6ede2`,
`0x60b6edfe`, table `0x601e2ea0`) set and clear it, but U_SHELL answers "unknown Command." to both (camera,
2026-12-06; `ver`, `get_chanlist`, `get_ch`, `get_ap_stat`, `ap_info`, `get_rate` ran with no output). Setting the
flag with `file memload` is not safe (whole 512-B sectors of live data). A RAM-test hook could set it, or route
the driver's prints to `0x60023043`.

**Next, if pursued:** a RAM-only test that joins a hotspot (the driver's own `join` path, with the network name and
password from a card file) and reports the address it got, before any upload code.

## Reassessment after the screenshot work (2026-12-06)

What changed the costs today: ≈ 12.5 KB of verified code caves (notes/28); the HLS hook already sees every key
event (`0x0200xxxx` press, `0x0201xxxx` release, notes/27 §5); the firmware's setting getter `0x602d6bc4`, settings
map `0x603c612c` and record table `0x603ad82c`; the menu's row, label and string formats (12-byte labels, kind 5 =
inline ASCII, UTF-16 strings in id order in block 1); a key-event poster `0x600424c8` (`key_appevent_queue`); the
live-view frames and OSD planes; and a file writer that runs from the HLS task (RAM test 1 will confirm).

| Candidate | Was | Now | Why |
|---|---|---|---|
| Movie limit 29 min → longer (B2) | easy, waiting | **easy, waiting** | 4 bytes; only the go-ahead is missing |
| Focus stacking (B1, E) | probe | **probe** | first the menu check with each lens, then `mcon` |
| Screenshot button (H) | design | **done: flashed L6h 2026-12-06** | notes/27 |
| **Look status in the mode guide / menus** (E, "status line") | moderate | **easy** | our `GetString` hook (hook 9) already replaces string ids at run time; point the Color Creator guide/help string ids at a P-buffer text such as "Caduceus: 29 looks (v4)" or "no LOOKS.BIN". No new hook site |
| **Button "next look"** (G, fenykl's other use of the entry) | idea | **moderate** | the same ghost-ID entry as the screenshot; the press steps the Color Creator slot through the setting layer (find its setter); a second label, or a second ghost ID if one exists |
| Custom-menu info row / tab (G) | hard | **moderate** | row records (36 B), cells and kind-5 labels are mapped (notes/27 §4); a read-only row needs a copy of one tab's row list plus a label whose text points at a RAM string; the tab records themselves are still to find |
| Zoomed Rec View (F) | moderate | **moderate, clearer** | key events can be posted (`0x600424c8`) and seen; still the zero-code `sdk macro` probe first, then a few calls after a shot |
| Colour-wheel ring in screenshots | open | open | one `--capture` with the wheel up (the J/K dumps) shows its layer and buffer |
| HUD look name on live view (G) | hard | **dropped (user, 2026-12-07): not required** | the look name already shows in the SCP, Live Control and on the wheel |
| Focus distance, depth of field, battery % (G, I) | hard | **numbers easy, display hard** | every source found on our 4.1 (I); a zero-flash memdump check confirms them; the live display is the HUD problem above |
| On-camera sector editor (E) | hard | hard | key handling is now easy, but it needs drawing and a persistent-settings write (never done here) |
| Boot-padding free space (G) | check | **lower priority** | the caves cover current plans; the zero-flash `memdump` check stays cheap if load order ever bites |
| Sharpening per look, mono shading, lens info, AF pad, Log400 (B3–B7) | as ranked | unchanged | |
| RAW Data Edit with looks (E) | untested | untested | a camera check only: does a look apply on RAW Data Edit, and when |

## Suggested order

**Items 0 and 2 are done, as switches in the Custom Features menu (L7a, 1.2.0-alpha.1): [notes/49](49-custom-features-menu.md); the research is in [notes/47](47-stacking-any-lens-and-recording-limit.md).**

0. **Wanted (the user, 2026-12-20): unlock focus stacking.** The lens check is `0x602eb0ce` (`Take_Check_Focus_Stacking`) -> `0x60413a8e`, which compares the
   lens's identity with the list at `0x605e3c30`. ExifTool's names: 60mm F2.8 Macro (12), 12-40 F2.8 (19), 40-150 F2.8 (20), 7-14 F2.8 (23), 300 F4 (24), 8mm F1.8
   (25), 12-100 F4 (26), 30mm F3.5 Macro (27). The user has none of these (Panasonic 14-42), so unlocking means getting
   past this check, and a lens outside the list may not step as the code expects.
   **Done before by others (read 2026-12-20, pages 1-5 of 39):** ABel's thread [Modified firmware, looking for users](https://www.mu-43.com/threads/modified-firmware-looking-for-users.99804/)
   (mu-43, 2018) has modified E-M5 II 4.0 and 4.1 files with stacking opened to other lenses. Reported working: Olympus 45mm F1.8 (ABel, body not stated), Panasonic 20mm F1.7 I and
   14-45 (E-M1 Mark I), Olympus 12-50 (E-M5 II). Not mentioned: Panasonic 14-42, Olympus 12mm. Four Thirds lenses on an adapter stay greyed out. No offsets are given in the pages read.
   **Where the lens check is (D; now a switch, notes/49):** `beq 0x60413afc` at `0x60413af5` (2 bytes) is what refuses a lens that isn't on the list. Without it every lens passes that gets
   through `0x604138f8` (lens present, two more lens conditions not decoded; probably autofocus). All three callers of `0x602eb0ce` (`0x606ecc31`, `0x6076f020`, `0x60772043`) use this one result.
   **Confirmed (2026-12-20):** the thread's 4.1 file (supplied by the user as `e1189999.bin`, SHA-256 `f07cd122c7273d46…`, compared as data only, never flashed) differs from stock 4.1 in 6 bytes
   of the main block plus its checksum: `0x60413af5` `c8 07` -> `cb cb` (the branch above, removed), and both recording times (`0x60555886` `cc 06`, `0x6055588c` `20 1c`) -> `90 7e` (32400 s).
   The other three blocks are identical. Nothing else is changed, so the 5-file limit is stock there too.
1. **Focus stacking, zero-flash probe** over Wi-Fi (`mcon focus stacking 1`, plus the lens flag if needed), then shoot
   Focus BKT and see whether a composite JPEG is saved. Read the `mcon` handler first to confirm what each argument sets.
2. **Recording limit (wanted, the user, 2026-12-20):** code checked again in the current image: `0x60555875` gives 1740 s for types 3 and 6, 7200 s for type 4. A 4-byte ladder step (emulator check, RAM test, then flash, as for every step). Camera test: record past 29 minutes. **Other limits remain** (same thread, E-M5 II, ABel): a recording is cut into
   files of at most 4 GB and stops after 5 of them, so Full HD ends at about 36 min (All-Intra), 54 min (Super Fine), 1 h 34 (Fine) or 2 h 39 (Normal); the last two are estimates. So 32400 s doesn't give 9 hours here.
3. The rest only on request.
