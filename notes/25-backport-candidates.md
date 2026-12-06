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
  Preset MF, Bluetooth, tethered RAW over USB.
- **Already stock:** High Res Shot, Silent/Anti-Shock, flicker reduction, Keystone, Fisheye correction, Slate tone,
  Time code, 4K time-lapse, Live Composite/Bulb/Time, Focus Peaking, ISO 25600.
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
      drawing, a persistent-settings write (never done here; the riskiest part), and code space (all caves are full,
      0–4 B free).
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
    ≈37 KB more of the same kind. *Writer:* tiny. The U_SHELL `memdump` handler `0x6058a26a` (`[d2,a2,a3],44`)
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

### H. Screenshot on a Button Function: design (2026-12-06, static)

fenykl's way (`sdk/docs/fnfunc.md`): a ghost function ID that every button rule already allows, appended
to the buttons' value lists and label tables; a press of a button holding it calls the plugin. fenykl
swaps tables at run time; **we make the same edits in flash** (copies in a cave, pointers and counts
edited), which keeps "no CPU stores into image RAM". Everything below is in our 4.1 main image.

**Ghost ID: `0x3d1`** (fenykl's E-M10 II: `0x3BF`, which does not occur in our tables). The mode-rule
tables `0x6035fd70..0x603623b4` (2,449 `{u16 from, u16 to}` pairs) and the per-mode lists
`0x60355594..0x6035c7xx` hold exactly one ID that no button list has: `0x3d1`. It behaves like `0x6a` and
`0x92f` (to itself in 63 rules, to Off `0x7d0` in 16), fenykl's "listed wherever Preview is", so the
picker will offer it where it offers those. No label table has it. The 18 `mov 977,dN` in code are line
numbers and message ids, not function IDs (contexts at `0x605647ce`, `0x6091a9c4`, `0x60b484cf`, ...).

**Value lists (setting records, table `0x603ad82c`, 0x14 B: `{u16 id, u16 0x80, u32 vals, u32 xlat,
u16 bytes, u16 width, u8 0, u8 kind 5}`).** Nine button settings:

| setting | record | vals | IDs |
|---|---|---|---|
| `0x2f`, `0x30`, `0x31`, `0x36`, `0x37` | `0x603adae8`, `..afc`, `..b10`, `..b60`, `..b74` | `0x603abd80`, `..dba`, `..df4`, `..e8e`, `..ec8` | 29, identical, ending Off `0x7d0` |
| `0x23d`, `0x23b`, `0x23c` | `0x603afab4`, `..ac8`, `..adc` | `0x603aca04`, `..a3e`, `..a78` | the same 29 |
| `0x38` (L-Fn) | `0x603adb4c` | `0x603abe52` | 30 (`0x7d9` first) |

Edit: one shared 30-entry copy (29 + `0x3d1`) for the eight, a 31-entry copy for `0x38`; repoint `vals`
and raise `bytes` (`0x3a` → `0x3c`, `0x3c` → `0x3e`). Put the copies in a load-1 cave (the records are
in load 1 and may be read at boot when stored values are checked). `0x33`/`0x35` (9 entries) are the
arrow keys: left alone, as fenykl does.

**Label tables (sec4, 12-B entries `{u32 id, u16 kind, u16 lang, u32 aux}`).** Names `0x60f995dc`
(37, `0x7d9`..`0x306`), icons `0x60f99798` (21), help `0x60f99894` (37). The **15 key records**
(28 B from `0x60f99a8c`) are `{names*, icons*, help*, footer*, u16 key, u16 names count 0x25,
u16 icons count 0x15, u16 help count 0x25, u32 ...}`. Edit: names and help copies with
`{0x3d1, kind 5, 0, "text"}` appended (38 each), repoint and set the counts to `0x26` in all 15
(icons unchanged: the icon cell stays empty, as on fenykl). **Row value cells** `0x60f904a0` (40
entries used) are shared by 11 Custom-menu button rows (`0x2f`, `0x31`, `0x30`, `0x23b`, `0x23c`,
`0x23d`, `0x35`, `0x33`, `0x36`, `0x37`, `0x38`; records from `0x60f92ad4`, 36 B, cells* at +12,
count `0x28` at +16). Edit: a 41-entry copy, repoint and count `0x29` in the 11 rows. Kind 5 =
inline ASCII (≤ 32 characters; kind-5 entries exist in our tables at `0x60f9d1d4`). Texts:
"Screenshot" and "(Caduceus) Save the screen".

**Press: no new hook site.** Keys are posted as `0x0200xxxx` (press) / `0x0201xxxx` (release) by
`key_appevent_queue` `0x6018957c`, the same family as the half-press `0x02000100` that our loader hook
already sees in `d0` right after `appevent::Wait_Event` (HLS task, `0x606cd4a8`). fenykl's key codes
occur in our code too: Fn1 `0x0200000b` (22 uses), Fn2 `0x02001209` (24), REC `0x0200120a` (20),
L-Fn `0x02002202` (24), mostly in the `0x608…` sequence code. The stub gets one more test: a press
of a button whose setting holds `0x3d1` → the screenshot routine. The firmware still gets the event
and treats `0x3d1` as no function (fenykl's camera result: like Off).

**Screenshot routine.** The `memdump` handler `0x6058a26a` with argv built on the stack, once per file
(the 16 dumps of `osd_screenshot.py --capture`: layer state, three live-view frames, palettes,
GPI state, six OSD buffers; ≈ 9 MB). Names fixed at first (each press overwrites); numbered names need
a counter in RAM (a verified free `.bss` byte, as for the loader latch).

**Size.** Data ≈ 1.6 KB (lists 122 B, names + help 912 B, cells 492 B, texts ≈ 40 B); code ≈ 400 B
(press test + setting read + 16 calls). The reclaimed help strings hold ≈ 37 KB more.

**Buttons, key codes and storage (2026-12-06, static).** `0x60824635` reads each button's setting with
the setting getter **`0x602d6bc4(d0 = setting) → d0`** (frame `[],4`, 2,128 callers) and returns the key
event of the one holding function `0x2c`, which pairs every setting with its key. The settings map
`0x603c612c` (`{u16 property, u16 element}` per setting id) gives where each value lives:

| setting | key event | stored in | button (row title) |
|---|---|---|---|
| `0x2f` | `0x0200000b` | `0xECC2[0]` | Fn1 (`@A061@Function`, lang `0x4c8` as on fenykl) |
| `0x31` | `0x02001209` | `0xECC2[2]` | Fn2 (`@A059@`); `0x243` in another mode |
| `0x30` | `0x0200120a` | `0xECC2[1]` | REC (`@A021@`); `0x211` in another mode |
| `0x23b` | `0x02001224` | `0xECC2[4]` | 4th row (`@A093@`; fenykl: Fn3) |
| `0x23c` | `0x02001225` | `0xECC2[5]` | 5th row (`@A094@`) |
| `0x23d` | `0x02001227` | `0xECC2[3]` | 6th row (`@A089@`) |
| `0x36` | `0x02002004` | `0xECD2[0]` | `@A063@`, own property: likely grip B-Fn1 |
| `0x37` | `0x02002005` | `0xECD2[1]` | `@A064@`: likely grip B-Fn2 |
| `0x38` | `0x02002202` | `0xECE2[0]` | L-Fn (`@A062@`) |

Row titles are "@Axxx@Function": `@Axxx@` is the button's icon glyph. The UI strings are UTF-16 in
block 1, stored one after another in id order (the English run holds 310 Vivid, 311 Natural,
1270 Color Creator, 2323 at the expected places). The arrow keys `0x33` (`0xECC2[7]`) and `0x35`
(`0xECC2[9]`) keep their short lists. The press test in the stub: event `0x0200xxxx` with `xxxx` in the
nine key codes above → `0x602d6bc4(the matching setting) == 0x3d1` → screenshot.

**Saving a viewable file directly: 24-bit BMP.** `fileif_fwrite` is `0x6058c5b7` (notes/08: same
convention as `fread`, `[d2,d3,a2,a3],0x18`), so the camera can write a finished image. The routine
builds the screen the way `osd_screenshot.py` does: for each output pixel the live-view YUYV
(frame A `0xbe47d3c0`, 3,840 B rows), converted to RGB with integer BT.601, then the three OSD planes
(front buffer from the GPI state `0x615e8500 + 0x5c`, hide mask `+0x78`, palettes `{R, G, B, alpha 0..31}`
at `0x618c5600 + 0x135 / 0x535 / 0x5b5`) blended in the order 1, 2, 0. Output 720 × 480 on the LCD (the
panel's own size; OSD sampled at x × 10/9, y × 5/4 from its 800 × 600 canvas): 54-byte header +
480 rows of 2,160 B, written bottom-up in strips of 16 rows (34,560 B, `scheap_phyalloc`), 1,036,854 B
per file. Estimated 600–900 B of code; ≈ 21 M instructions per shot plus a 1 MB write, well under
2 s, less card time than the 9 MB of raw dumps. Names `SHOT0000.BMP` onward: skip existing names with
`fileif_fsize` (`0x6058ce3b`). BMP rather than fenykl's PPM because every PC and phone opens it; PNG would
need CRC-32/Adler-32 and stored deflate blocks (more code, same size); JPEG would need the camera's
encoder (much more work). **Verifiable offline:** run the routine in om-emu over today's real dumps and
compare the BMP with `osd_screenshot.py`'s `screenshot.png`. Open points: the EVF (1024 × 768 frames;
the routine must know the output device) and which of the three frames is on screen (≤ 1/60 s apart;
frame A is fine for a first version).

**Still to settle before a ladder step:**
1. Name rows 4–6 and `0x36`/`0x37` on the camera (Custom menu B › Button Function lists them in this
   order: Fn1, Fn2, REC, row 4, row 5, row 6, the arrow keys, `0x36`, `0x37`, L-Fn).
2. That Fn presses reach the HLS `Wait_Event` (camera, zero flash: a RAM probe that records the last
   events fetched there into `P`, read with `memdump`).
3. That blocking card writes (`fileif_fwrite`, ≈ 1 MB per BMP) are safe from the HLS task (the loader
   already reads `LOOKS.BIN` there).
4. The menu side: a RAM test of the table edits (memload of the edited records), checking that the
   picker lists "Screenshot" after Off on each button and that the row shows it.
5. Without this firmware, a button left on `0x3d1` does nothing and shows an empty cell (fenykl, camera);
   say so in the restore instructions.

## Suggested order

1. **Focus stacking, zero-flash probe** over Wi-Fi (`mcon focus stacking 1`, plus the lens flag if needed), then shoot
   Focus BKT and see whether a composite JPEG is saved. Read the `mcon` handler first to confirm what each argument sets.
2. **Recording limit:** a 4-byte ladder step (emulator check, RAM test, then flash, as for every step). Camera test: record past 29 minutes.
3. The rest only on request.
