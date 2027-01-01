# Technical reference — Caduceus port for the Olympus OM-D E-M5 Mark II (fw 4.1)

How the port works, how it was verified, and how to build it from source. For installing and
using it, see the [README](../README.md). Detailed research logs are in [`notes/`](../notes/).

## Overview

**What the firmware adds:** small hooks in the stock firmware jump to new code placed in unused space,
shown in the order they come into play. The looks, including their names, come from `LOOKS.BIN` on the
card; only the 10 B&W stocks are built in.
The look hooks pass straight through to the stock code until `LOOKS.BIN` has loaded, and in modes other
than Color Creator; the `4.1 CC` Firmware screen marker is always on. Nothing on the card is ever run
as code.
Four features live in a separate [feature block](#the-feature-block-l6o): the focus distance bar, Preset MF, the
[Custom Features](#custom-features-menu-tab-l7a) menu tab (L7a, with its switches for focus stacking and the movie time limit) and the
[look info panel](#look-info-panel-l7b-editing-since-l10a) on the Color Creator wheel (L7b), where a look's settings can be changed (L10a) and extra [look packs](#extra-look-packs-l11b) (L11b). Since L14e a [list of looks](#list-of-looks-my-looks-and-film-l14e)
has taken the wheel's place while looks are loaded, and looks can be saved on the card, changed or as they are. The
block is part of the update file, stays in the camera's own flash, and is read into memory once live view is up. It doesn't
need `LOOKS.BIN`.
One step adds no code at all: L6j edits three records of the camera's own setting-restriction table so that
white balance works in Color Creator ([White balance in Color Creator](#white-balance-in-color-creator-l6j-l6n)).

<a href="img/structure.png"><img src="img/structure.png" width="400" alt="Stock firmware steps in time order, each with the hook into the added code: live view to the feature block (distance bar, Preset MF, Custom Features menu), half-press to loader, memory pool to pool gate, the ways to the Color Creator wheel to the feature block's second part (list of looks, settings and editor, My Looks, Film), image pipeline (15 hooks) to look engine, screens and EXIF (4 hooks) to name display"></a>

<sub>Click to enlarge. Source: [`diagrams/structure.mmd`](diagrams/structure.mmd); drawn with [Mermaid](https://mermaid.js.org) 11, 1200 px wide.</sub>

**How the project fits together:** the firmware is built and camera-tested here, published as a recipe of
this project's own bytes, turned into an update file on the user's computer from the official firmware,
and flashed. The looks themselves are data the camera reads from the card.

<a href="img/flow.png"><img src="img/flow.png" width="485" alt="Project flow in three stages: this repository builds and camera-tests the firmware and publishes a recipe; the user's computer applies it to the official E-M5 II and PEN-F files to make the update file; the camera is flashed and loads LOOKS.BIN from the Caduceus Control Panel on the first half-press"></a>

<sub>Click to enlarge. Source: [`diagrams/flow.mmd`](diagrams/flow.mmd); drawn with [Mermaid](https://mermaid.js.org) 11, 1940 px wide.</sub>

---

## 1. Upstream Concept — Caduceus (`cakelesscoder/caduceus-ep7`)

**[Caduceus](https://github.com/cakelesscoder/caduceus-ep7)** is an open-source firmware mod for the Olympus PEN E-P7 (inspired by [u/fischgurke](https://www.reddit.com/user/fischgurke/)'s PEN-F HSL mod and [fishcu/oly_fw_analysis](https://github.com/fishcu/oly_fw_analysis)) that unlocks an open, cross-camera film simulation ecosystem stored as **data-only SD card packs (`LOOKS.BIN`)** rather than hard-coded firmware presets:

- **One shared look format (`LOOKS.BIN` v3 & v4) & one Control Panel:** Create, customize, preview, and share looks in the browser via the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)** — no forked look editor or incompatible pack format.
- **Hardware-native colour, tone & FX pipeline:**
  - **12-sector Hue, Saturation, and Lightness (HSL)** written directly into TruePic's 12-sector colour engine (`12 × 24 B` hardware records, including Caduceus v0.36 `#63` hue direction fix).
  - **Per-look White Balance fine-tune (`A-B`, `G-M`, −7..+7)** applied through the camera's own WB gain math.
  - **Per-look 3×3 Colour Mix Matrix (`LOOKS.BIN` v4)** applied in linear RGB through the camera's matrix packer (`N = L · M`, rows summing to `0x80` so greys stay neutral).
  - **Per-look Base Tone Curve (`LOOKS.BIN` v4)** (`standard`, `auto`, `pale`, `light`, `pop`, `flat`/`log`) selected directly in `gamma_stage`.
  - **Per-look Tone Curve** (`Highlights`/`Midtones`/`Shadows` −7..+7 via TruePic's stock spline builder + `Blacks`/`Whites` −5..+5 cubic toe/shoulder remap on the 10-bit luminance LUT).
  - **Split Toning** (12 wheel colours × −5..+5 strength for Shadows & Highlights on the 10-bit RGB gamma LUTs).
  - **Hardware Film Grain, Bloom / Tinted Halation / Clarity, Grain-Aware Noise Filter, EXIF & OSD look names, and B&W film stocks.**
- **Fail-safe half-press SD loader:** Nothing is read from the SD card at boot. A one-shot latch on the first shutter half-press loads and CRC-32-verifies `LOOKS.BIN` into uncached heap; missing/corrupt files leave the camera 100% stock.

---

## 2. Implementation on the E-M5 Mark II (fw 4.1)

The E-M5 Mark II (TruePic VII) predates the PEN-F / E-P7 `COLOR 1–4` picture modes, **but** shares the same underlying 12-sector TruePic colour hardware (`COLOR_TABLE` at `0x60620f14` is byte-identical to PEN-F 3.1) and the same 3×3 colour matrix, WB, Soft Focus, and grain combiner pipelines.

### Why Color Creator Is the Look Selector

*The reasons for the choice, as made for 1.0. Since L14e the wheel has given way to the [list of looks](#list-of-looks-my-looks-and-film-l14e), and the mode is shown as Film while looks are loaded; underneath it is still
Color Creator with the same two settings, so the first reason holds.*

Upstream Caduceus puts looks in the E-P7's **COLOR 1–4 Color Profile** slots. The E-M5 Mark II has no
Color Profile modes, so the port needs another control that already exists on the camera
([`notes/13`](../notes/13-live-picker-tier2-feasibility.md)). **Color Creator** (picture mode 9) is the
natural one:

- **It drives the same colour hardware.** Color Creator is the E-M5 II's only built-in colour editor, and
  its settings go through the same 12-sector selector (hook 3) that the looks need. Hooking it means
  replacing what Color Creator writes, not adding a new path through the pipeline.
- **Its controls are already a selector.** The Color dial has 30 positions: position 0 stays stock Color
  Creator and positions 1–29 hold the 29 colour looks of a Caduceus pack, exactly. Turning Vivid to its
  lowest step (−4) gives a second bank for the 10 B&W stocks. It has a live preview, an on-screen wheel
  (hook 9b adds the look name), and the camera already saves the position. Stock opens the wheel only from
  `Fn2` set to Multi Function (hold `Fn2`, turn a dial to Color Creator); since L6k, UP on Color Creator in
  the Super Control Panel's Picture Mode bar opens it too.
- **No new menus or screens.** A new editor would need new code in the camera's separate screen (OSD)
  firmware component, which this project never touches, and new storage for settings. Using Color Creator
  keeps every change in the main firmware and the user's choice in the camera's own settings.
- **Nothing else is taken away.** Stock Color Creator stays at position 0, and every other picture mode
  and Art Filter is left alone.

### How It Works on the Camera (`Color Creator` Dial: `Fn2` or UP in the Super Control Panel)
*Up to 1.2, and in the 1.3 alphas before L14e. Since L14e: the picture mode is Film, `Fn2` or UP opens the [list of looks](#list-of-looks-my-looks-and-film-l14e), slot numbers start at 1, there is no stock Color Creator while looks are loaded,
and a pack can hold 32 looks. What is said of rendering, EXIF and playback still holds.*

- **Colour Mode (`Vivid = -3..+3`, default `0`):**
  - **Slot `0`:** **100% stock Color Creator** (never lost).
  - **Slots `1..29`:** **Caduceus looks `0..28`** from `C:\E118MOD\LOOKS.BIN` — a 1:1 fit for all **29 colour film simulations** in Caduceus Standard 1.3 (`Velvia` on 1, `Astia` on 2, `Cl. Chrome` on 3, `Classic Neg` on 4, …, `Portra 400` on 10, `CineStill800` on 14, `Faux IR` on 16, `Agfa Vista` on 23, `Polaroid` on 27, `Atrophy` on 29). Custom `class == 1` mono looks placed in Slots `1..29` also render as true monochrome.
- **B&W Film Mode (`Vivid = -4`, rear dial all the way down):**
  - Unlocks **10 classic Caduceus B&W film stocks** on Slots `01..10`: `Acros` (Green filter, Fine grain), `Tri-X 400` (Yellow, Film grain), `HP5 Plus` (Neutral, Film grain), `Pan F 50` (Yellow), `T-Max 100` (Neutral), `SFX 200` (Red, Film grain), `Delta 3200` (Neutral, Film grain), `Red Contrast` (Red, Fine grain), `Sepia Print` (Neutral + warm darkroom split toning, Fine grain), and `Cyanotype` (Yellow + Prussian blue split toning).
  - Turning `Vivid` back up one click returns immediately to Colour Mode.
- **Zero stock Picture Modes lost:** `i-Enhance`, `Vivid`, `Natural`, `Muted`, `Portrait`, `Monotone`, and all Art Filters are unchanged: the hooks act only in Color Creator (`mode == 9`) with `LOOKS.BIN` loaded, and pass through to the stock code otherwise.
- **Live On-Screen Names & EXIF:**
  - Color Creator wheel bottom bar displays the stock hint and the look: **`"Quit [MENU] 01: Velvia"` .. `"Quit [MENU] 29: Atrophy"`** (or **`"Quit [MENU] BW 01: Acros"` .. `"Quit [MENU] BW 10: Cyanotype"`** on `Vivid = -4`), and stock `"Quit [MENU]"` alone on Slot `0`. MENU quits the wheel and keeps Color Creator (L6m).
  - Super Control Panel Picture Mode bar: a yellow-green ▲ above the highlighted Color Creator icon (L6l); UP there opens the wheel (L6k).
  - Super Control Panel (`OK`) and Picture Mode menu display the active look name.
  - Playback `INFO` (detail display) shows each Color Creator photo's own look, read from its EXIF.
  - JPEG/ORF EXIF stamps `ImageDescription` (`0x010E`) = `<name>` and `UserComment` (`0x9286`) = `Caduceus <name>`.

### Static Architecture (`cc_profiles/`)
No executable code is loaded from the SD card in the flashed build (see [`notes/18-independent-review.md`](../notes/18-independent-review.md); the optional `PLUGIN.BIN` layer of [`notes/22`](../notes/22-sd-patch-loader.md) is RAM-test only and not on the flash path). The code is in two places:

- **In the boot-loaded image** (the table below): the five verified, zero-reference `0xFF` section free tails, the sec2 tail, and freed debug-shell help strings. It is never changed at run time.
- **In the feature block** (since L6o): the distance bar and Preset MF, read from the camera's flash into a heap block, relocated and checked there before any of it runs ([The Feature Block](#the-feature-block-l6o)).

| Section | Free Tail Range | Used / Cap | Contents |
|---|---|---|---|
| `sec0` (`.penf`) | `0x601d6c54..0x601d7000` | `940 / 940 B` | Relocated PEN-F 3.1 12-sector builder (injected locally at build time) + 10 B&W film presets (`bw_table` + `bw_expand`) + the original ungated `pool_mode_hook` (kept, no longer referenced) |
| `sec1` (`.text`) | `0x603f8128..0x603f8800` | `1,752 / 1,752 B` | `LOOKS.BIN` v3/v4 half-press loader, CRC-32, shared `find_look`, H/S/L & split-tone LUTs, WB hooks, 3×3 matrix engine, Tier 1 trampolines |
| `sec3` (`.tier1`) | `0x60a5f3b0..0x60a5f800` | `1,100 / 1,104 B` | v4 Base Tone Curve, 10-bit RGB Split Toning, Per-Look Tone Curve (H/S/M spline + Blacks/Whites cubic remap), `req_mode_hook` |
| `sec4` (`.tier2`) | `0x60fe2200..0x60fe2800` | `1,536 / 1,536 B` | EXIF look name, SCP/Menu OSD, Color Creator wheel live OSD, Job Init (`Hue/Vivid` cache + SDRAM pool & LV guards + Soft Focus `0x80`), Grain alloc/WL2/selector, Combiner 36 Film Grain & Combiner 11/12 Bloom/Halation/Clarity |
| `sec5` (`.tier2b`) | `0x61123ea0..0x61124000` | `348 / 352 B` | B&W linear-RGB channel mixer (`cc_mtx_mono`), Grain Block-1 worklist hook, Grain-aware Noise Filter override, halation/bloom tint table |
| `sec2` (`.pool`) | `0x6068f790..0x6068f800` | `31 / 112 B` | `pool_gate_hook`: gated SDRAM pool hook (stock at boot; 196 MB once `LOOKS.BIN` is loaded and the pool decision re-runs) |
| `sec2` (`.stub3`) | `0x605f62f0..0x605f63c6` | `214 / 994 B` | 7 pipeline entry stubs, in the **freed `avm` debug-shell help string** (see below) |
| `sec2` (`.ap`) | `0x605f63d0..0x605f6435` | `101 B` | `ap_post`: one-shot pool switch after `LOOKS.BIN` loads (same freed string; [`notes/24`](../notes/24-auto-pool-switch.md)) |
| `sec2` (`.pbn`) | `0x605f6440..0x605f64e7` | `167 B` | `pb_name_hook`: playback detail label read from the photo's EXIF (same freed string; [`notes/26`](../notes/26-playback-look-name.md)) |
| `sec2` (`.fwv`) | `0x605f6660..0x605f66a6` | `70 B` | `fw_val`: Setup › Firmware Body value `4.1 CC` (same freed string) |
| `sec1` (`.stub2`) | `0x603b9e84..0x603b9e9e` | `26 / 107 B` | `nr_get` entry stub, in the **freed `api dbghist` debug-shell help string** |
| `sec2` (`mvr extif` text) | `0x6064a676..0x6064ac0b` | `1,282 / 1,429 B` | Screenshot (L6h): `shot_bmp` (`0x6064a680`), writes `SHOTnnnn.BMP` from the display buffers ([`notes/27`](../notes/27-button-function-screenshot.md)) |
| `sec2` (`mvr frame` text) | `0x6064a5d2..0x6064a675` | `130 / 163 B` | Screenshot: `shot_try` (`0x6064a5d8`) on `hls_exit`, then `ap_post` |
| `sec2` (`mvr dump` text) | `0x6064ad4e..0x6064aeff` | `374 / 433 B` | Screenshot: colour-wheel ring overlay (img2) code, BMP header and alpha tables |
| `sec2` (`mvr trace` text) | `0x6064a2bb..0x6064a5d1` | `502 / 790 B` | Screenshot menu data: Button Function picker name table copy (+ Screenshot), name and help texts |
| `sec2` (`mvr` text) | `0x6064afa1..0x6064b174` | `463 / 467 B` | Screenshot menu data: picker help table copy (+ Screenshot) |
| `sec2` (`file` help text) | `0x6065703f..0x60657404` | `501 / 965 B` | Screenshot menu data: Button Function row value cells copy (41 entries) |
| `sec1` (`api init prm` text) | `0x603b9ae9..0x603b9b59` | `69 / 112 B` | Screenshot menu data: L-Fn setting value list (31 entries; must load with the setting records) |
| `sec1` (`api dbglvl func` text) | `0x603b9bf9..0x603b9c68` | `67 / 111 B` | Screenshot menu data: button setting value list (30 entries) |
| `sec2` (`imgbuff` text) | `0x60644880..0x606448d5` | `85 B` | UP opens the wheel (L6k): `up_gui`. The help ends after its title (NUL at `0x606447fa`); 2,663 B from `0x606447e8` |
| `sec2` (`imgbuff` text) | `0x60644a00..0x60644e84` | `1,156 B` | UP arrow (L6l): `arrow_post`, `sh_hook`, `want`, rects, seven 88-B descriptors (copies of stock `0x60e39d90`) |
| `sec2` (`imgbuff` text) | `0x60644ea0..0x60644eed` | `77 B` | Wheel Quit hint (L6m): `wq_name`, `wq_bw`, `"Quit @A025@ "`. `0x60644900..0x606449e4` (L6k's hint) and `0x60644eed..0x6064524f` are free again / still free |
| `sec4` (`aud` text) | `0x60d94af0..0x60d94e80` | `912 / 981 B` | Feature block (L6o): the loader `ext_load` and the stubs of the GUI-side hooks (`t_gui`, `t_img`, `t_str`, `t_idx`, `t_lvcode`, `t_bar`, `t_case`, `t_ctor`) |
| `sec1` (`api dbglvl prm` text) | `0x603b9c70..0x603b9cd6` | `102 / 103 B` | Feature block (L6o): the setting getter's stub, `t_sym` (L14e) and `t_ftaf` (L15a) |
| `sec1` (`api dbglvl all` text) | `0x603b9cdf..0x603b9d43` | `100 / 103 B` | Feature block (L6o): the setting setter's stub |
| flash tail (not boot-loaded) | `0x61139000..0x6113ce00` (flash `0x41418000`) | `15,872 / 16,384 B` | The [feature block](#the-feature-block-l6o) itself; runs from a 16,384-B heap block, never from here |
| flash tail (not boot-loaded) | `0x61141000..0x611452ee` (flash `0x41420000`) | `17,134 / 32,768 B` | The second block (L10a): list of looks, settings panel and editor, look packs, My Looks, Film's pictures, the lens at rest in P-MF; runs from 32 KiB of heap |
| `sec2` (`mvr ctrl` text) | `0x6064ac20..0x6064ad47` | `295 / 301 B` | Feature block (L6o): the stubs of the three focus hooks and of the touch hook (L6q), and `t_hls`, which starts the loader |

L6i to L6n kept the distance bar in `aud`, `mvr ctrl` and five more help texts (`movp`, `mvr out`, `mdet`, `---rec write commands---`,
`sync upd osdm`); since L6o those five hold their stock text again and are free.

Stock data changed in place (no free space used):

| Address | Stock → new | What |
|---|---|---|
| `0x60372e8c` | `01 00` → `00 00` | L6j: group count of restriction record `0x60372e84` (WB, setting 9) |
| `0x60372ec8` | `01 00` → `00 00` | L6j: group count of record `0x60372ec0` (WB fine-tune A-B, setting `0x5b`) |
| `0x60372edc` | `01 00` → `00 00` | L6j: group count of record `0x60372ed4` (WB fine-tune G-M, setting `0x85`) |
| `0x60372ea0` | `01 00` → `00 00` | L6n: group count of record `0x60372e98` (RAW Data Edit set 1 WB, setting `0x1f1`) |
| `0x60372eb4` | `01 00` → `00 00` | L6n: group count of record `0x60372eac` (RAW Data Edit set 2 WB, setting `0x1f2`) |
| `0x60dcd018` | `0` → `0x60644880` | L6k: UP's handler word in the SCP bar's GUI key table `0x60dccfcc` (entry 4) → `up_gui` |
| `0x60f80760` | `0x60cb81fc` → `0x60c60b4a` | L6k: the bar's `EVT_START_DIRECT_SELECT` (`0x9713`) menu slot → the live view's handler (`return 0x0201`) |
| `0x60bc57e0` | `jmp 0x605f6440` → `jmp 0x60644900` | L6k only: GetString's entry (L6g's jump) → `hint_hook`; L6l puts L6g's jump back |
| `0x606447fa` | `0a` → `00` | L6k: ends the `imgbuff` debug-shell help after its title; the rest holds the L6k–L6m code |
| `0x60cd8fe9` | `call 0x60bf082c,[d2,d3,a2,a3],24` → `call 0x60644af9,…` | L6l: the strip's set-image call → `sh_hook` (shows the UP arrow), which goes on into `0x60bf082c` |
| `0x60ccd89b` | `beq 0x60ccd8b0` → `nop nop` | L6m: the Color Creator screen always saves the current picture mode to setting 1512, so MENU no longer switches to Natural |
| `0x603f8158` | `hls_hook`'s exit `jmp` → `t_hls` | L6o: starts the feature block's loader once live view is up, then goes on to hook 20 |
| `0x60346726` | ids `2000, 0` → `2001, 2000` | L6o: AF mode setting 290's member row, so the stock getter and setter leave P-MF's own value alone |
| `0x60346e74` | ids `2000, 0` → `2002, 2000` | L6q: the same for setting 537, the AF mode with the Fn lever down |
| `0x606e80ef` | `call` `0x602d6bc4` → `t_touch` | L6q: `getTouchAction`'s read of the AF mode in use; P-MF answers as MF, so a tap doesn't focus |
| `0x60df5d88` | `0x60be0e7e` → `t_case` | L6o: panel slot 240 (unused in stock), the Preset MF screen's panel |
| `0x60df5210` | `0` → `{0x60f0, t_ctor}` | L6o: object-factory slot for that panel's class |

The three L6j rows sit in sec1's rule table (`0x60372e34`, 241 records of `0x14` B), read in place by the stock rule engine `0x602a2a77`; only the low byte of each count changes ([White balance in Color Creator](#white-balance-in-color-creator-l6j-l6n)).

### PEN-F Colour Engine Back-port

The E-M5 Mark II gets one function back-ported from the PEN-F: the engine behind the PEN-F's **Color Profile
Control**, which turns 12 per-colour saturation values into TruePic's 12-sector colour records.

- **Why the E-M5 II needs it** ([`notes/03`](../notes/03-penf-twin-results.md)): both bodies share the 12-sector
  colour hardware. The base `COLOR_TABLE` (`0x60620f14`, 3,028 B) is byte-identical to the PEN-F 3.1 one, and so is
  the routine that applies a custom table (0 of 427 bytes differ). But the E-M5 II never had Color Profile
  Control, so the **builder routine** is missing (no twin found: 15 of 494 bytes match; a 504-B gap where it sits
  in the PEN-F layout), and so is its **saturation gain table**.
- **What is copied:** 544 B from the official PEN-F 3.1 main image: the builder (`0x604f7272..0x604f746a`, 504 B)
  and the 40-B gain data its pointer table refers to. Nothing else from the PEN-F is used.
- **Where it goes:** sec0's free tail (`.penf`, boot load 1). The builder lands at `0x601d6c54`; one 32-bit
  pointer inside it (offset 77, PEN-F's gain pointer table `0x6062fef8`) is redirected to our own 12-entry
  pointer table `gain_ptrs` (`0x601d6e4c`), which points into the copied gain data at `gain_data` (`0x601d6e7c`).
  The rest of `.penf` is our own code (B&W presets, `bw_expand`).
- **How it is called:** hook 3 (`cc_selector_hook`, the 12-sector selector `0x604df2b6`) runs only in Color
  Creator with `LOOKS.BIN` loaded. It unpacks the look's 12 saturation values, calls the builder exactly as the
  PEN-F does (`a0 = COLOR_TABLE`, `a1 = &sat[0]`, `d0 = 0x0fff` from the table's own gain halfword, `d1` from the
  selector's context), then adds Caduceus's per-sector hue and lightness on top, and the stock applier writes the records.
- **Checked:** `verify_om_emu.mjs` runs the PEN-F's own selector in the emulator on the unmodified PEN-F 3.1
  image with the same saturation values, and requires the E-M5 II's 12-sector records to match it byte for byte
  (plus the Caduceus hue/lightness), for v4 and v3 looks.
- **How it reaches users:** the bytes are never shipped. `patch/L15f.json` holds copy instructions, and
  `em5ii_patch.py` copies them from the user's own official PEN-F file, which is why the install needs it. A
  clean-room replacement would remove that dependency (see Other Planned Work).

### Live-View Focus Distance Bar (L6i1, in the feature block since L6o)

A distance scale on the live-view info screen (Panel 10), above the shutter speed and aperture, on the LCD and in
the EVF: **0.5, 1, 2.5, 5, 10, 30 m and ∞ with "m" under it**, a **white focus box** at the lens's focus distance and a **blue span**
for the depth of field. It appears as soon as the feature block has loaded: straight after power-on, with or without
`LOOKS.BIN` (before L6o it waited for the first half-press). It
hides when there is no lens data, including a manual lens with no electronic contacts (L6n). Full record: [`notes/29`](../notes/29-hud-focus-dof.md) §12–13.

**Where it runs.** Hook 21: the GUI event filter call at `0x60bb43dc` jumps to the stub `t_gui`, which goes to the
block's first entry. That runs Preset MF's own checks, then `hud_hook`: it saves
the event code, runs the stock filter, and only on Panel 10's live-view tick (`0xf001`) calls `hud_update`. The bar's code,
tables and state are all in the feature block (the state was in the `LOOKS.BIN` heap block before L6o), never in the
firmware image.

**Inputs** (read on each tick; the bar is redrawn only when one changes):

| Value | Source | Notes |
|---|---|---|
| Focus distance *s* | `*(lens_info_get(0) + 0x0c)`, u32 mm; `0xffffffff` = ∞; `lens_info_get` (`0x6014ff1b`) returns null unless the lens connection word `0xa1c00364` is set, which hides the bar for a manual lens (L6n) | reported by the lens; coarse at long range (a few steps between 5 m and ∞) |
| Focal length *f* | `GetEffFocalHalfMm` `0x60175c01` (`*(0xa1c13728)`, × converter factor if fitted), half-mm | a 20 mm prime reads 38 = 19.0 mm; the unit is unconfirmed on zooms |
| Aperture *N* | property `0xA03A` (Av, Q8.8) → `AvToF256` `0x605d5d9d` = 256 · N | looks up the camera's nominal third-stop list and rounds down (f/1.7 → f/1.6) |

**Maths** (thin-lens depth of field, circle of confusion *c* = 0.015 mm, the usual Micro Four Thirds value):

- H = f² / (N·c) + f; near = s(H − f) / (H + s − 2f); far = s(H − f) / (H − s), or ∞ when s ≥ H.
- Integers: H − f = fl2² · 4267 / N256 (fl2 = 2f, N256 = 256 N; 4267 ≈ 256 · 1000 / 60), with 64-bit products and
  a 64 / 32 divide (`div64_32`); a far limit that overflows counts as ∞. Focus at ∞: near = H, far = ∞.
  Aperture unknown (N256 = 0): focus mark only.

**Scale.** x = (L(s) − L0) · SPAN / LSPAN with L(s) = 32 · log2(s mm), from the leading bit plus a 32-entry table
of the next 5 bits (`log_frac`); L0 = L(250 mm), LSPAN = L(30 m) − L0; clamped to 0..SPAN = 370, ∞ at x = 394.
[`tools/make_hud_bar_data.py`](../tools/make_hud_bar_data.py) generates the constants, the label positions (with
the same integer function) and our own ∞ and decimal-point images into `cc_profiles/hud_bar_data.inc`.

**Drawing.** On the first tick `hud_update` adds 12 widgets to Panel 10 (IDs 496–507; stock IDs go up to 251) with
the stock `CreateInstance` / `AddChild` / `OnCreate`:

- **the bar:** one image item (class `0x8003`). Its 400 × 12 bitmap (fmt `0x03` RLE, the factory image format) is
  written by `render` into one of two buffers in an 8 KB `scheap_phyalloc` block and given to the item with
  `SetHandle` (`0x60bf0827`); alternating buffers make every change a new handle, so the GUI redraws it.
  It is created on our own 1 × 1 transparent image (L6n): the image items' shared image list names stock image
  1147 (the mode letter P), which the bar showed, cropped, for a moment before its first render. No stock image is
  fully transparent, so `clear_handle` (`.rodata3`) holds a 1 × 1 record whose one RLE code is colour 0.
  Rows: track (palette 17) with black edges (16), the depth-of-field span in blue (51), and the focus box: 4 px of
  white (4) over rows 3–8 with black sides, closed by the track's edge rows (the style of the firmware's exposure
  pointer box, image 1089);
- **∞ with "m" under it, and the two decimal points:** image items with our own static records (one 17 × 21
  ∞-over-m image; the firmware has "m" only inside its "mm" image, ID 3525), set at creation like the bar's
  placeholder (widget table kind 1);
- **8 labels:** digit widgets (class `0x8013`, style `0x0e`, the clock's digits, which have no "."; 0.5 and 2.5
  are each a digit, the dot image and "5"). 2.5 replaced the crowded 2 and 3 in L6i1.

If Panel 10 is rebuilt (menu, playback) the widgets are created again: the check is whether child 496 is still
ours. **Manual lens (L6n):** the lens record pointer `0xa1c00608` keeps the last electronic lens's record, with
its focus distance, after a lens without contacts is fitted, so the bar kept drawing a stale scale (issue #3). The
record is now read through the stock getter `lens_info_get(0)` (`0x6014ff1b`), which returns null unless
`0x60147f84(0)` finds lens 0's connection word `0xa1c00364` set (the same test as `api_rec_Get_LensConnection`,
`0x602e51f8`); null takes the existing hide path, and the bar returns when an electronic lens is fitted again.
**Layout:** bar x 160–560, y 398; labels at y 374. x 160–560 is 120 px in from both edges of the LCD's live
image (x 40–680); in the EVF the image is full width and the right-hand icons come in to x ≈ 575, which the
bar's labels and ∞ clear (end at x 569).

**Code space before L6o.** Seven reclaimed help texts (each keeps its short prefix): sec4 `aud` (`.text`, 980 / 981 B) and
`movp` (`.rodata`: descriptors, the ∞-over-m bitmap; 896 / 910 B), sec2 `mvr ctrl` (`.text2`: scale, pixel colour,
RLE writer; 292 / 301 B), `mvr out` (`.rodata2`: widget table; 144 / 152 B), `mdet` (`.rodata3`: label texts,
decimal point, the bar's transparent placeholder; 124 / 125 B), `---rec write commands---` (`.rodata4`: log table, shared records, `div64_32`;
112 / 112 B) and `sync upd osdm` (`.rodata5`: the second decimal point; 104 / 110 B). That was nearly all the space left, which is why the bar moved to the
[feature block](#the-feature-block-l6o) in L6o. The same source (`hud_dof.s`) builds both versions.

**Verified.** [`verify_hud_dof.mjs`](../cc_profiles/verify_hud_dof.mjs) (om-emu, 18/18) runs `hud_hook` on the built
image with stubbed GUI calls: state and buffer setup, widget creation, labels, no work when nothing changed,
11 focus / lens / aperture cases with every bar bitmap decoded and compared pixel by pixel with the reference
scale, the transparent placeholder before the first bitmap, no aperture, no lens, a manual lens (connection word 0
with a stale record) and its return, panel rebuilds, and P writes only in the state range. Then RAM tests over Wi-Fi
and flash ladder steps L6i (RAM test 14, flashed 2026-12-08), L6i1 (new labels, RAM test 15, flashed 2026-12-09)
and L6n (manual-lens gate and placeholder, flashed 2026-12-16),
each pinned to the image of its RAM test. RAM snapshots reproduce
exactly from the formulas above. The move into the block was checked with the block itself (next sections).

**Known limits.** The bar ignores the INFO display modes (it should show on the standard screen only: planned, [`notes/31`](../notes/31-plugin-roadmap.md)); between third stops the aperture is rounded down
(depth of field up to ≈ 1/3 stop short); the focal-length unit is confirmed only on a 20 mm prime; far focus
distances are as coarse as the lens reports them.

### Preset MF (P-MF, L6o)
An extra AF mode that keeps the lens at one saved distance, like the Preset MF of later bodies (the model was the OM-1's):
pick **P-MF** in the Super Control Panel's AF Mode bar, and the lens goes to the saved distance and stays there. A half-press doesn't refocus,
the shutter releases without waiting for focus, and the focus ring does nothing. **INFO** on P-MF opens a screen to set the distance. Requested in
issue #4. Full record: [`notes/45`](../notes/45-preset-mf-backport.md).

It is not a copy of the later bodies' code: it is written for this camera and uses the camera's own parts. The
icons (AF bar, Super Control Panel, live view) are our own drawings.

**From switch-on to a held lens, in order:**

1. The feature block loads once live view is up ([The Feature Block](#the-feature-block-l6o)). `ext_init` builds our copies of the stock tables;
   `ext_attach` points the camera's two in-memory table pointers at them.
2. The user picks P-MF in the AF Mode bar. The stock bar writes the AF mode's group of settings; `premf_set` saves our mark.
3. Back in live view, `premf_tick` sees P-MF and posts one lens request to the saved distance.
4. Before each half-press the focus task copies its settings; `premf_lock` makes that copy say "no AF on half-press".
5. At the full press, `premf_judge` lets the shutter release without focus.

#### The setting
The camera keeps the stills AF mode as a **group** of settings, and each mode in the bar is one record of values for the whole group.
P-MF is S-AF's own record plus a fourth member, our setting 2001, which the stock firmware doesn't have:

| Group member | S-AF | P-MF |
|---|---|---|
| 290 (AF mode) | 0 | 0 |
| 1019 (the "+MF" option) | 0 | 0 |
| 1024 (tracking) | 0 | 0 |
| 2001 (ours: P-MF) | 0 | **1** |

So any stock code that doesn't ask us sees an ordinary S-AF.

**Two AF modes (L6q).** With the Fn lever set to switch AF modes, the camera keeps a second stills AF mode for the lever-down position: the group 537, 538, 539, with the same five records. Setting
536 says which group is in use (0 = 290, lever up; 1 = 537, lever down). Our flag there is setting 2002, and P-MF has a distance of its own. The code calls the two **side 1** (up) and **side 2** (down).
L6o tested 290 whatever the lever said, and so stayed in P-MF in both positions; L6p offered P-MF with the lever up only.

These table changes add the sixth mode:

| Stock table | Change | How |
|---|---|---|
| member row of group 290, `0x6034671e` | `2000` (end) → `2001, 2000` at `0x60346726` | edited in the image |
| member row of group 537 | `2000` (end) → `2002, 2000` at `0x60346e74` | edited in the image |
| group descriptor `0x603ad020`, records `0x6039fa20` (5 × 64 B) | copy with a sixth record and value 9 | `ext_attach`: 290's node in the settings hash (`0x618655ac`) points at it |
| group descriptor `0x603ad4bc` (537) | copy that uses the same six records | `ext_attach`, 537's node |
| setting-bar records `0x60f63f48` (52 × 52 B) | copy; record 11 (the AF mode) gets a sixth icon and label | `ext_bar` returns it |
| image lists of the AF icons, `0x60ec0b7c` (Super Control Panel), `0x60f02608` (live view) | copies with a sixth entry | `premf_idx` puts them in the icon object |

**Saving.** Two spare elements of one of the camera's own stored properties hold P-MF, so it survives power-off with no new storage. Both are read with
`PROP_READ` (`0x60076bc6`) and written with `PROP_WRITE` (`0x60076c9d`), descriptor `0xe224`:

| What | Where | Format | Written by | Read by |
|---|---|---|---|---|
| lever-up distance | property `0xe22`, element 3 | `"PM"` (`0x504d`) in the top half + distance in 5 mm units; `0xffff` = ∞ | `premf_save` | `premf_dist` |
| P-MF on or off, both sides, and the lever-down distance | property `0xe22`, element 4 | `"PM"` + 16 bits: bit 0 = setting 2001, bit 1 = setting 2002, bits 2–15 = the distance in 5 mm units (0 = ∞; 82 m and over is saved as ∞) | `premf_set`, `premf_save` | `premf_get`, `premf_dist` |

L6o and L6p used the same two elements with only bit 0 of element 4, so an update keeps the saved distance.
Without the `"PM"` tag the mark reads as off and the distance as ∞, which is the state of a camera that never used P-MF. After going back to stock firmware, a
camera left in P-MF is simply in S-AF.

**Getter and setter rules:**

- `premf_get` (ids 2001 and 2002) returns 1 only if the saved mark is 1 **and** the group's AF mode (290 or 537) is 0. During the camera's own temporary MF, the mode therefore reads as MF.
- `premf_set` (ids 2001 and 2002) always accepts a 1. It accepts a 0 only while a chooser is on screen: the AF bar (panel 190), the Super Control Panel (27) or a menu (211
  and up). The camera also rewrites the group by itself, for example on return from playback, and that must not switch P-MF off.
- Every other setting id runs the stock code unchanged.
- `premf_on` is the one test all the other routines use: it reads 536, then 2001 or 2002, through the stock getter `0x602d6bc4`, and returns the side that is in P-MF (1 or 2), or 0. `premf_still` is the
  same for stills only (setting 44 = 0).

#### Driving the lens
`premf_tick` runs on every GUI message and goes on only in live view (panel 10). The conditions are: stills (setting 44 = 0), P-MF on, an electronic lens attached (`LensInfoGet(0)`, the
bar's own test), and that lens ready ([below](#lens-state-and-safeguards-l6s)). When they all hold and the lens has not been driven yet, it reads the side's saved distance and calls `premf_drive`.

**By distance** (the default): the camera's own "go to this distance" command, DST_ABS. The lens finds the focus position itself and keeps the distance while zooming.

| Step | Stock routine | Detail |
|---|---|---|
| get a request | `0x6016cf69` | 96 B; if none is free, the next message tries again |
| fill it | | +0 callback `premf_done`, +4 = 0, +8 = 3 (absolute distance), +12 = distance in mm, `0xffffffff` for ∞ |
| post it | `0x6016a696` | asynchronous, as the debug shell's `lens focus` does (`0x60155b40`); the GUI never waits |
| free it | `0x6016d02c` | from `premf_done`, when the lens is done |

"Already driven" is bit 0 (side 1) or bit 3 (side 2) of the flag byte `0xa1c18afa`. Both are 0 at power-on, and are cleared when P-MF is not on, the lens is removed or stops being ready, the camera goes to movie, or the
setting screen closes; driving one side clears the other's. So each of these leads to one drive: selecting P-MF, power-on, attaching a lens, moving the Fn lever, and leaving the setting screen with OK or MENU.

##### Lenses that don't answer the distance command (L6w)
The Panasonic 12-32mm was reported never to move with DST_ABS ([issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4)), but it autofocuses normally. So two kinds of lens are sent to a focus motor position instead, with
autofocus's own move command:
- the Panasonic 12-32mm, known by its identity in the lens record (+576 = 2, +578 = `0x20` or `0x14`, +579 = `0x10`);
- a lens whose DST_ABS ends with the time-out `0x6c20`: from the next message on, until it is taken off (`premf_by`).

| Step | Routine | Detail |
|---|---|---|
| distance to position | `premf_target` | the lens record (`0xa1c00640`) holds six positions from + 22: infinity, then five evenly spaced in 1 / distance up to the nearest focus (+654 + 16 × zoom step, mm). Straight lines between them |
| build the message | `premf_go` | 148 B: callback `premf_done`, command `0x60`, action 3 (absolute position), aperture left as it is; as autofocus's `0x60452680` builds it |
| post it | `0x6014e751` | only while live view polls the lens (`0x60174071`), as the stock manual focus sender does: otherwise nothing works that queue and no answer comes |
| after a zoom | `premf_tick` | the table changes with the zoom, so the lens is driven again when its position is more than 3 steps off the last one sent |

Without a usable table (no nearest focus, positions not rising, or a lens for which the stock check `0x6014d6a3` fails) DST_ABS is used anyway.

**Accuracy:** L6t to L6v moved every lens this way. On a Panasonic 20mm it landed too near: 4.75 m for 10 m, 0.47 m for 0.5 m (infinity was right). With DST_ABS
(L6w) the 20mm shows the saved distance every time. The 12-32mm at 12 mm was reported to land too far: about 15 m for 10 m and 0.75 m for 0.5 m, right at 32 mm
(I: the table spans 0.3 m while the lens reports 0.2 m as its nearest focus there).

**Correction (L6z, `premf_fix`).** Once the lens has got there (record + 38 within 3 steps of the position sent), the distance it reports (record + 12, mm) is compared
with the one set. More than 1/16 off: the nearest focus `premf_target` uses is scaled by reported / set (`premf_k`, × 1/1024, between × 1/2 and × 2), and the new
position is sent. At most twice per drive and zoom step; kept until the lens goes; not for infinity or the nearest end. om-emu: `premf/fixtest.mjs`. Confirmed by a user on a 12-32mm ([issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4)).

##### Aperture preview (L15a to L15c)
**The bug, up to 1.3.0-alpha.3:** on the Panasonic 20mm, aperture preview took the lens off the preset, to where autofocus had last put it. Photos were not affected.

**The cause:** preview sends the lens an aperture command whose focus part says "as it is" (`0xfe`). P-MF's distance goes out as another kind of command, and the 20mm seems to go back to the last position an
autofocus-type command gave it (inferred: that part is inside the lens, and a Panasonic 14-42 in plain MF doesn't do it).

| Part | Where | What it does |
|---|---|---|
| the aperture command | `0x60148f1f` → `land_pv` | while P-MF holds the lens, the command carries the lens's own position (record + 38) instead of "as it is". Until the lens has arrived the command is stock's, and the distance is sent again afterwards |
| watching | `land_ev` | for 12 GUI messages after that command: if the lens leaves the position by more than 3 steps, the distance is sent again |
| landing | `land_ev` | once a move by distance has ended, the position is given to the lens once as an autofocus-type command; after a zoom, first the distance again |
| Full-time AF | `0x6047c960` → `premf_ftaf` | reads as Off in P-MF, so no autofocus runs in live view without a half-press |

Code: [`ext/land.s`](../cc_profiles/ext/land.s) in the second block; without that block P-MF works as before. The aperture hook's test is in the stock function itself, in place of an error log for a request that doesn't exist,
because that code may run before any stub is loaded. Record: [`notes/45`](../notes/45-preset-mf-backport.md) §46 to §51.

**Checked:** om-emu with its simulated lens driven by the camera's own lens code (the bug comes out with L14e, not with L15c), `landtest`, `previewtest`, `lensreal`, `lensreview`; on the camera with the Panasonic 20mm, also with
preview pressed at once after an AF mode (2026-12-28), and again with 1.3.0 (2026-12-29).

##### Lens state and safeguards (L6s)
Three checks come before a drive. Their state is two bytes in the block: `premf_busy` (a request is unanswered) and `premf_lost` (how often the lens has gone since P-MF was last off).

| Check | How | Why |
|---|---|---|
| the lens is ready | bit 0 of `0x6014d7b2` is 0 | a lens that is collapsed can't be focused; it is driven once it is extended |
| the last request was answered | set in `premf_drive`, cleared in `premf_done` | a lens that never answers holds one drive's requests, not more and more of them |
| the lens has gone fewer than 8 times | counted when the lens goes after a drive; P-MF off sets it to 0 | ends a loop of drives and drop-outs |

The price of the second check: if a request were lost for good, P-MF would not drive the lens again until power-off.

**Lens ready.** `0x6014d7b2` is the stock status function; the GUI asks it through `0x602e71d1`. It returns 0 for a ready lens, and an odd number for one that isn't, from the flag word of the lens
record (`0xa1c00644`, record + 4):

| Flag | Meaning | Result |
|---|---|---|
| bit 15 set | ready | 0 |
| bit 15 clear | not ready | 33 |
| and bit 20 | collapsed by hand | 35 |
| and bit 21 | collapsed by motor | 37 |
| and bit 22 | "step out" | 41 |
| and bit 23 | actuator trouble | 49 |
| no connection (`0xa1c00364`), or no lens power (`0x6182dcd6`) | | 33 |

The names are from the debug shell's `lens trouble`. The user's camera with a lens on reads `0xa000` or `0xa020`: ready. The collapsed states were only set by hand in om-emu.

**Requests and the queue.** Lens requests up to 256 B come from a pool of 16 (`0x6182dd20`, number free at + 6) that the lens commands share. One drive takes three: the request (96 B), its message (148 B) and the
dispatcher's own (24 B). The camera sends commands one at a time: the current one is at `0x6182da54`, up to 16 wait behind it, and its completion (`0x6016011a`) starts the next. A command that fails or
is refused is answered with an error code, `0x64xx` or `0x65xx`; most commands to a lens that isn't ready are refused with `0x650a` (`0x60164b48`).

**The Panasonic 12-32mm (solved in 1.1.2).** With it, 1.1.1 and 1.1.2-alpha.1 were reported slow (5 s or more to open the Super Control Panel or a photo), with AF-ON dead in S-AF ([issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4)).
Not reproduced with a Panasonic 14-42mm or an Olympus 12mm, and the cause is not known. A focus command the lens doesn't answer holds up all the later ones for about 10 s (3.5 s, sent up to three times), which fits, but the checks above
would not prevent that. Since L6w this lens isn't sent that command, and a user reports that it works. See [`notes/45`](../notes/45-preset-mf-backport.md) §36 and §40.

#### Holding the distance
The focus task (state at `*0xa1c1ce60`) copies the settings it needs before every half-press. Byte `+6` is the AF mode, and byte `+5` is the lock byte, from setting 65. With the lock byte at 1,
the stock handler `release_ready_start` (`0x60471ff2`) starts no AF on a half-press.

| Mode | `+5` lock | `+6` mode | Half-press | Focus ring | Release without focus |
|---|---|---|---|---|---|
| S-AF | 0 | S-AF | AF | off | no |
| MF | 0 | MF | no AF | on | yes |
| **P-MF** | **1** (`premf_lock`) | S-AF | no AF | off | **yes** (`premf_judge`) |
| Preset MF screen | 0 | S-AF | AF | off | no |

The focus ring is only switched on when the mode byte says MF, which is why P-MF is built on S-AF. Setting 65 itself is never written. A third hook,
`premf_mfs`, skips the camera's temporary MF (`startMFsetting`) while the setting screen is up; a half-press there would otherwise turn S-AF into MF.

**Touch (L6q).** For a tap on live view the GUI (`0x60d02478`) asks `getTouchAction` (`0x606e80a1`) what to do: 2 = move the AF frame and focus, 1 = move the frame only, 0 = target AF (C-AF tracking). The
answer is 1 when setting 25, the AF mode in use, is MF. Its read of setting 25 goes through `premf_touch`, which says MF while P-MF is on, so a tap in P-MF moves the frame only.

**Touch shutter (L6r).** The focus task gets a type with every half-press (its state byte 56): 1 = the shutter button, 4 = the touch shutter. `0x60245a44` fills it in, turning the capture code's 5 into 4. In the
half-press handler `release_ready_start` (`0x60471ff2`) the type 4 branch (`0x60472abe`) starts AF in S-AF and C-AF without looking at byte 5, the one that holds the lens for type 1. So while P-MF is on, `premf_lock`
also turns type 4 into 1: the touch shutter then takes the shutter button's path from start to end. It runs after the handler has stored the type and before it reads it.

**Not held:** a button set to AF-ON still focuses (`lock_start`, `0x6046d1d0`, has no hook).

#### The setting screen
**INFO** in a setting bar goes to `premf_info`. It opens the screen (`premf_goto`) only if P-MF is on and the open bar is the AF mode's (setting 262 = 290, in both lever positions); otherwise the stock
INFO handler (`0x60cb7ddd`) runs.

The screen is a new GUI state, `0x0205`: a fifth child of the shooting state group, whose tables (`0x60f871c4`) are copied and extended. It shows panel 240, object `0x60f0`, over live view.

| Event | Code | Routine | What it does |
|---|---|---|---|
| open | | `premf_enter` | sets the group to plain S-AF so real AF can run, notes the side it was opened from (bit 2 of the flag byte), shows panel 240 (`0x60ced92c`), and turns half-press AF on (`0x60b939c5`) |
| panel created | | `premf_case` → `premf_ctor` → `premf_build` | creates the panel, its texts and button hints, and the distance bar's 12 widgets; reads the saved distance as the target |
| main dial | `0x9032` | `premf_dial` | next of 30 stops from 0.25 to 30 m, then ∞; clockwise = farther |
| half-press | `0x9000` | stock | the camera's own AF |
| half-press released | `0x9001` | `premf_hook` → `premf_take` | the target becomes the lens's reported distance, rounded to 5 mm; infinity for "infinity" and from 82 m; unchanged if the lens reports none. It then follows the lens until the next half-press or dial turn (bit 5 of the flag byte), as a lens may report its new distance late |
| every message | | `hud_hook` | the white focus mark follows the lens while the screen is up (bit 4 = the bar is built) |
| OK | `0x900c` | `premf_ok` | saves the target for that side, then leaves as MENU does |
| MENU | `0x900e` | `premf_menu` | leaves: tells the camera app (`PostEventToCA(14, 3)`, `0x60ced7b6`), then state `0x0104`, which leads back to live view |
| power switch, mode dial | `0x9033`, `0x9734`, `0x9030` | `premf_menu` | the same; without these the camera would not switch off from the screen |
| close (any way) | | `premf_exit` | half-press AF off (`0x60b93c2c`), P-MF back on, and the lens is driven to the saved distance again |

`premf_enter` and `premf_exit` write the side's four group members through the bar's own member write, `0x602a6050`. `premf_xt` turns the target into a position on the bar's scale, and
`premf_colour` draws the 3-px target mark over the bar. The target and its position are in the bar's state block, from offset 124.

#### Icons and texts
All icons are our own drawings. New ids are answered by two hooks, and every other id goes to the stock tables:

| Id | Hook | What |
|---|---|---|
| image 4400 | `premf_img` | P-MF, 50 × 38, for the AF bar and live view |
| image 4401 | `premf_img` | thin P-MF, 64 × 48, for the Super Control Panel |
| string 3300 | `premf_str` | "Preset MF" with the INFO sign, the bar's label |
| string 3301 | `premf_str` | "P-MF" |

`premf_idx` selects the sixth image in the Super Control Panel and live-view icons while P-MF is on (live view has six identical stock icon lists; it recognises them all). `premf_lvcode` keeps the live-view icon from being hidden, because the stock code has no icon
number for this mode.

#### Hooks and their callers
"Callers" are direct calls to the hooked stock function in the unmodified firmware. A hook is on the function, so it covers all of them.

| Hook | Stock function | Callers |
|---|---|---|
| `premf_ev` at `0x60bb43dc` | the GUI event loop, `0x60bb419c` | 1 |
| `premf_img` | image lookup `0x60bc57a3` | 16 |
| `premf_str` | `GetString` `0x60bc57e0` | 46 |
| `premf_idx` | icon set-index `0x60cd8fa0` | 696 |
| `premf_lvcode` at `0x60c53a6c` | live-view AF icon update, `0x60c53610` | 2 |
| `ext_bar` | setting-bar records `0x60c7df22` | 2 (`0x60c7de6b`, `0x60cd7496`) |
| `premf_get` | setting getter `0x602d6bcd` | 16, one of them the general getter `0x602d6bc4` |
| `premf_set` | setting setter `0x602d6c2e` | 4 |
| `premf_lock` at `0x6047d4f0` | settings copy `0x6047d4d0` | 13 |
| `premf_judge` at `0x6047e226` | release judgement `0x6047e20a` | 2 (`0x60246f88`, `0x60480089`) |
| `premf_mfs` | `startMFsetting` `0x6076f662` | 1 (`0x60746121`) |
| `premf_touch` at `0x606e80ef` | `getTouchAction` `0x606e80a1` | 2 (`0x60d025a8`, `0x60d03026`, through the API table) + 1 debug command |

`premf_info`, the screen's handlers, `premf_enter` and `premf_exit` are not hooks: the stock GUI calls them through our copies of its state tables. `premf_case` and `premf_ctor` are reached through
panel slot 240 and an object-factory slot.

**Source:** [`premf_af.s`](../cc_profiles/premf/premf_af.s) (setting, drive, focus hooks, icons), [`premf_screen.s`](../cc_profiles/premf/premf_screen.s) (the screen),
[`premf_state.s`](../cc_profiles/premf/premf_state.s) (OK, MENU), [`premf_panel.s`](../cc_profiles/premf/premf_panel.s) and [`premf_ctor.s`](../cc_profiles/premf/premf_ctor.s) (the panel),
[`ext/block.s`](../cc_profiles/ext/block.s) (tables), [`ext/stubs.s`](../cc_profiles/ext/stubs.s) (hook stubs).

#### Status
**Verified.** om-emu (booted firmware: the AF bar, the Super Control Panel, the live-view icon, the screen, dial, OK, MENU, mode changes, the AF lock), RAM tests
on the camera for each part, two RAM tests of the whole block, then the flash on 2026-12-19: the mode, the screen with real autofocus and the hold against
half-press and focus ring work, and the saved distance comes back after power-off and on. L6q, flashed the same day: both lever positions with their own distances, also after
power-off, and no focusing on a tap in P-MF (S-AF and C-AF still do). L6r, flashed the same day: the touch shutter in P-MF takes the picture without refocusing. L6s, flashed 2026-12-20: works as L6r does, with the lens
safeguards added; rolling back to 1.0 (L6n) and forward again works, and the saved distances are kept. L6w, flashed the same day: the distance on the setting screen and in live view match every time with a Panasonic 20mm, and the
Panasonic 14-42mm works. L6y, flashed 2026-12-22: the menu's AF Mode › Still Picture lists P-MF; choosing it there sticks after power-off and on and shows in the
Super Control Panel, and the Super Control Panel and the distance setting work as before.

L6z, flashed 2026-12-22: P-MF works with the Panasonic 14-42mm and 20mm and the Olympus 12mm and 45mm.

**Reported by a user (1.1.2-alpha.2):** the drive by motor position on a Panasonic 12-32mm works, without the slow camera. **On 1.2.0-alpha.1 (2026-12-23):** with the correction (L6z) it reaches the set distance at every focal length.

**Not confirmed on the camera:** the lens safeguards with a lens that collapses by hand.

**Not confirmed on the camera yet:** the lens returning to the preset after a lens change, and the first half-press
after power-on with P-MF saved: if the block has not loaded by then, that press focuses as S-AF. Stills only: movie mode has its own AF mode setting, which has no P-MF.

### The Feature Block (L6o)
The boot-loaded firmware is out of room, so feature code now sits together in one block outside it, and the image keeps only the hooks. The first two
features in it are the distance bar and Preset MF; others move when they are next changed. Design and
tests: [`notes/31`](../notes/31-plugin-roadmap.md) ("Revision" and "Built"), [`notes/46`](../notes/46-flash-ext-loader.md).

**Where it is.** In the unused end of the main firmware's own flash area (`0x41418000`; 3.3 MB there is blank). The updater writes it as part of
`E1184100.BIN`, so there is no extra file and no extra install step. The camera does not copy this area to memory at start-up, so the loader reads it.

**Loading it:**

1. `t_gui`, in the GUI event loop, sets the state word `0xa1c18af4` to 2 once live view is up. Nothing of this runs during start-up, so a fault in the
   loader or the block cannot stop the camera from starting.
2. `t_hls`, on the half-press event task's next event, sees the 2 and calls `ext_load` (once per power-on).
3. `ext_load` allocates a 16,384-B heap block and reads the flash into it with the firmware's own read routine (`0x60073bd2`, always in read mode
   `0x101`, always into the heap).
4. It checks the header, the size and a CRC-32, applies the relocations, and compares the cached and uncached views.
5. `ext_init` builds the table copies after the code, then the block's address goes into the state word: the hooks are live.

If any check fails, the state word becomes 1 and the camera goes on without the block.

| State word | Meaning |
|---|---|
| 0 | power-on; live view not up yet |
| 2 | live view has been up; load on the next event |
| 1 | tried, no valid block: stays on the stock path |
| else | the block's address |

**Format** (`E11X`): a 32-byte header (magic, size, relocation table, CRC-32, `ext_init`, and since L15 two jumps at + 20 and + 25 for the hooks that have no room for an entry), then 25 entries of 16 B (23 until L15f), then code, icons, texts and the
relocation table. 15,422 B are stored; with the tables built behind them at load, 476 B of the heap block are left (L17c). Most tables, the largest
being the setting bar (2,704 B) and the menu index (1,440 B), are built in a second heap block (since L6t; L10a asks for 10,796 B). If that one can't be had, the block declines and the camera stays stock.

**The second block** (`E11Y`, since L10a; [`notes/46`](../notes/46-flash-ext-loader.md)). New code goes into a second block of up to 32 KiB at flash `0x41420000`, in the same format. The first
block reads it into two neighbouring 16-KiB heap slots, checks its CRC-32 and relocates it. It holds the list of looks, its settings panel and editor, the look packs, My Looks, Film's pictures and the lens at rest in P-MF: 19,400 B stored and 32,140 B at run
time, which leaves 628 B (L17b). Without it, or if it fails its check, the rest works and the wheel is stock.

**Hook shape.** Each hook site jumps to a small stub in the image. If the state word holds an address, the stub jumps to its entry in the block; if
not, it runs the stock instructions it replaced and goes back. A stub sits in a section that boot loads no later than its hook's
(the L6 rule, [`notes/23`](../notes/23-flash-ladder.md)).

| Entry | Site | Section | For |
|---|---|---|---|
| `premf_ev` | `0x60bb43dc` | sec4 | GUI events: lens drive, setting screen, distance bar (hook 21) |
| `premf_img`, `premf_str` | `0x60bc57a3`, `0x60bc57e0` | sec4 | our icons and texts (then hook 9c) |
| `premf_idx`, `premf_lvcode` | `0x60cd8fa0`, `0x60c53a6c` | sec4 | P-MF's icon in the Super Control Panel and in live view |
| `ext_bar` | `0x60c7df22` | sec4 | the AF Mode bar's record, with P-MF added |
| `premf_get`, `premf_set` | `0x602d6bcd`, `0x602d6c2e` | sec1 | the AF mode setting |
| `premf_lock`, `premf_judge` | `0x6047d4f0`, `0x6047e226` | sec2 | no AF on half-press; release without focus |
| `premf_touch` | `0x606e80ef` | sec3 | a tap doesn't focus |
| `premf_mfs` | `0x6076f662` | sec3 | no temporary MF on the setting screen |
| `premf_case`, `premf_ctor` | panel slot 240, factory slot | sec4 | the setting screen's panel |
| `ext_afmenu` | `0x60cddb23` | sec4 | the menu's AF Mode record (Custom Menu A), with P-MF added |
| `ext_menu` | `0x60c8d569` | sec4 | the main menu's tab descriptor: Custom Features (L7a) |
| `ext_stack` | `0x60413af3` | sec2 | focus stacking: Olympus's lens list, or any lens (L7a) |
| `ext_rec` | `0x60555877` | sec2 | a movie's time limit (L7a) |
| `ext_sym` | `0x60bb09b4` | sec4 | a symbol in a text: Film's icon (L14e). `ext_ring` at `0x60b083a6` (L10a) is gone |
| `premf_ftaf` | `0x6047c960` | sec2 | Full-time AF reads as Off in P-MF (L15a; by the jump at + 20) |
| `land_pv` | `0x60148f1f` | sec1 | the lens command for the aperture alone, in P-MF (L15b; by the jump at + 25, no stub) |
| `ext_find` | `0x603f8304` | sec1 | `find_look`: which pack a look comes from (L11b) |
| `ext_act` | `0x60c68827` | sec4 | the menu's list of actions, for our rows (L11b) |
| `ext_subitems` | `0x60c6cf67` | sec4 | a menu page's rows, or a picker's choices (L11b; a stub without a block entry before) |
| `ext_half` | `0x60ca0e41` | sec4 | live view's layout while half-pressed: Hide Info on Half-Press (L17b) |

The loader (`ext_load`), `ext_init` and `ext_attach` are described above; what each Preset MF routine does is under
[Preset MF](#preset-mf-p-mf-l6o). Two stock tables need no hook, because the camera keeps a pointer to them in memory: the GUI parent table (`*0x615e9970` + 4) and the records of settings 290
and 537 in the settings hash. `ext_attach` points them at our copies, and only while they still hold the stock address.

**Checked:** [`verify_flash_ext.mjs`](../cc_profiles/verify_flash_ext.mjs) (33/33: the loader, all its failure paths, and the built image's own loader on its own block);
om-emu on the booted firmware with a good block, a blank area and a block with one wrong byte (the last two: stock behaviour);
[`ext/preflash.py`](../cc_profiles/ext/preflash.py) (the update file, the ways back to L6n and stock, load order, the camera's own updater); two camera RAM tests; the flash.

### Custom Features menu tab (L7a)

A sixth tab in the main menu, after Setup, holds this firmware's own settings. It reuses the stock tab 4 (the Accessory
Port tab, which the E-M5 II never shows) and lives in the feature block, so with no block the menu is stock. Design, review
and tests: [`notes/49`](../notes/49-custom-features-menu.md). Row ids follow the stock ids; none of them is used elsewhere
except as a constant (2287 only in the Accessory Port's own row code, which this tab replaces).

| Row | Id | Kind | Default | Effect |
|---|---|---|---|---|
| Distance Bar | 2287 | Off / On | On | the live-view distance bar; the Preset MF screen keeps its scale either way |
| Stacking, Any Lens | 2288 | Off / On | Off | focus stacking for any lens that offers focus bracketing |
| Unlock Movie Time Limit | 2289 | Off / On | Off | movies past 29 minutes: 32,400 s (4 GB files, at most 5, heat as stock) |
| Looks Pack (until L17a) | 2290 | status | | the number of looks in `LOOKS.BIN`, or *Not loaded* |
| Firmware | 2291 | status | | this firmware's version (such as `1.3.0`) |

Since L11b Extra Look Packs is 2290, Looks Pack 2291 and Firmware 2292. L16g adds Reduce AF Hunting, 2298, and L17b [Hide Info on Half-Press](#hide-info-on-half-press-l17b), 2317: 2293-2297 are rows of Olympus's own menus. L17b has no Looks Pack row: a tab can draw seven, so it is Slot 1 on the page Extra Look Packs.

**The setting.** One u16, property `0x919` element 2, a spare slot already used for Preset MF's distances
([notes/45](../notes/45-preset-mf-backport.md)). The high byte is the tag `0x50`; untagged means the defaults (bit 1 only),
so a camera that never opened the tab behaves as 1.1.2. Bits: 1 distance bar, 2 any-lens stacking, 4 no time limit, 8 Extra Look Packs, `0x10` Reduce AF Hunting, `0x20` and `0x40` Hide Info on Half-Press (0 Off, 1 In Image Only, 2 In All Screens).
The settings getter and setter hooks (`premf_get`, `premf_set`) send ids 2287-2291 to `cf_get` / `cf_set`; `cf_bits`
reads the word for the other code.

**Menu edits in the image** (data, applied by the builder's `MENU_EDITS`):

| Where | Stock | Ours |
|---|---|---|
| `0x60c6bccb` / `0x60c6bcd0`, `0x60c6bcdb` / `0x60c6bce0` | visible-tab count and list: 4 tabs from `0x60f51c90` (Custom Menu hidden), 5 from `0x60f51c98` (shown) | 5 from `0x60f51ca2`, 6 from `0x60f51cac`: the stock lists that include tab 4 |
| `0x60f51ca8`, `0x60f51cb4` | those lists end 4, 5 | 5, 4: Custom Features shows last, after Setup |
| `0x60c8db51`, `0x60c8ddf2` | tab 4 drawn by the Accessory Port's own code (4) | by the generic code, as tabs 0-2 and 5 (9) |
| `0x60f53bd8` | tab 4's row ids: 3 (`0x8ef`-`0x8f1`) | `{count << 16, cf_ids}`: our ids (five, six since L11b). This record is the only thing that drops ids not in it |
| `0x60f51098` +16 (list A) | none | `cf_style`: three 12-byte `{3 = picker, id, 0}` entries (the reader at `0x60c469b2` steps 12 bytes) |
| `0x60f51098` +24 (list B) | Accessory Port submenus | `cf_none`: the two status rows, `{0, id, 0, 15, 2, 0}` (type 1 would open a submenu; a count of 0 traps) |
| `0x60f51098` +32 (list C) and `0x60f4df4c` | 3 Accessory Port entries | six `{2, value << 16 \| id, t_tog k}`: what Off and On write. Since L11b the entries are in the block and `0x60f4df4c` is stock again ([Extra look packs](#extra-look-packs-l11b)) |
| `0x60e41e34` + `0x144 k` (15 copies), entries 5 / 11 / 17 | tab 4's normal / current / dim images 31 / 37 / 25 | 4402 / 4402 / 4403: our icon |

**Hooks** (stubs in the image, code in the block):

- `t_menu` at `0x60c8d569`, the main menu's builder where it walks the menu descriptors (20 B each from `0x60f6fb4c`):
  for the main menu (index 0) `ext_menu` hands over our copy of the master descriptor. `ext_init` copied its three tables
  (names `0x60f6fa5c`, help `0x60f6faa4`, items `0x60f6f9b4`) into the heap and put in tab 4's name, help line and items.
  The builder runs once per power-on, at the first menu open; `ext_menu` then also builds the tab icon (`cf_icon`).
- `t_substyle` at `0x60c8e0e0` (a picker row's style) gives ids 2287-2290, 2298 and 2317 the stock Off / On style (1).
  `t_subitems` at `0x60c6cf67` builds their two choices with the menu's own `MALLOC`, as the stock code does, and the current value from the getter.
  Other ids go on to the stock code. `t_substyle` is a stub only, with no block entry.
- `ext_stack` at `0x60413af3` (`fcs_check_focus_stacking_enable`, after its search of Olympus's lens list): a listed lens
  stacks as stock; another lens that passed the stock focus-bracketing check (`0x604138f8`) stacks only with bit 2 set.
- `ext_rec` at `0x60555877` (a movie's time limit by type): types 3, 4 and 6 get 32,400 s with bit 4 set, else the stock
  1,740 / 7,200 / 1,740 s. The 4 GB file split, the 5-file cap and the heat stop are stock and unchanged.
- **Distance Bar Off:** `hud_dof` asks `cf_bits` before it shows its widgets, off the Preset MF screen only (GUI panel id
  at `0x615f7be0`: 240 = the Preset MF screen), and creates new widgets hidden so that nothing flashes up first.
- **Looks Pack** (until L17a; since L17b `pk_page` in `packpage.s`, for the row Slot 1): `cf_looks` writes "*N* looks" or "Not loaded" from the block at `0xa1c18afc` ("EP7B", the count at +24).
  `cf_get` reruns it each time the row's value is read, because `LOOKS.BIN` loads at the first half-press, possibly after
  the menu was built.

**The icon** is our own drawing: [`tools/make_cf_icon.py`](../tools/make_cf_icon.py) draws an SD card (one chamfered,
three rounded corners) with a lightning bolt cut out, as a 64-bit mask per row (`cf_icon.inc`, 304 B). At the first menu
open `cf_icon` turns it into two RLE type-3 images (4402 bright, 4403 dim) in the second heap block, with a one-pixel rim
and the stock tab icons' grey steps (`cf_band`). `premf_img` answers both ids; until they're built it answers nothing.

**Checked:** om-emu (every row and picker, the values, Distance Bar Off on live view and the Preset MF screen with
`followtest BAR_OFF=1`, stacking and limits per lens and type, Looks Pack before and after a half-press), the eight
Preset MF tests, all pre-flash checks (outside the block only the hooks, the menu edits and the stubs differ from L6z),
then three flashes on 2026-12-22, the last (`c129a55c…`) with every row working and kept after power-off.

### Hide Info on Half-Press (L17b)

A Custom Features row, Off (default), In Image Only or In All Screens (since L17g; before, Off or On), in bits `0x20` and `0x40` of the same property. Design and tests: [`notes/62`](../notes/62-hide-info-on-half-press.md).

- **Stock:** a half-press sets the app's state to 3 and, on Image Only, to 4 for 5 s after the release. Live view's builder (`0x60ca0a39`) works on a copy of the app's data made for each build; it picks a
  layout from the INFO setting (0 = Image Only) and shows the exposure on layout 0 only in one of these states.
- **Hook** `0x60ca0e41` (`t_half` → `ext_half`): with In All Screens, or with In Image Only if the builder's INFO value (`(4,sp)`) is 3, Image Only, the copy's state becomes 0 and the builder's half-press flag (+936) is cleared. While half-pressed the layout is then Image Only's. In All Screens hides the distance bar too (`half_bar`). L17b to L17e's On was In All Screens, L17f's In Image Only.
  Only the copy changes, so the camera's own state and the dials work as before.
- **Dials:** a click arrives at `ext_hls` as event `0x02031902` or `0x02031903` and sets a counter, which a press clears; for the next 6 redraws (about 1.1 s in om-emu) `ext_half` lets stock's Image Only readout through.
- **Distance bar:** since L17e `hud_dof` draws it only with INFO (setting 28) on 1, the standard screen, so it is never on Image Only. With In All Screens it also asks `half_bar`.
- **Not covered:** Movie and Photo Story use layouts that never reach the hook.
- **Room:** the row's texts and actions are a packed list (`cf_rows`) and the table copies a loop (`copies`), both unpacked by `ext_init`. `t_half` and `t_sym` are in the bar's old fourth cave (`0x6064af00`).

**Checked:** om-emu (`halfinfomenu`, `halfinfocheck`, `halfinfoops`, `halfinfodial`; on 1.3.0 Off gave the same frames as L15f) and all pre-flash checks. The setting on the camera (L15g, 2026-12-29), with On: focus frame and mark, viewfinder, touch shutter,
Bulb, Live Time, HDR, High Res Shot, magnified view and the value after a power cycle. L17f, Image Only alone, 2027-01-01: works. L17g, three choices, 2027-01-02, Panasonic 20 mm: works, the dial too.

### Look info panel (L7b, editing since L10a)

INFO on the Color Creator wheel shows or hides the selected look's settings, and the arrow buttons change them ([below](#changing-a-look-l10a)). Design and tests:
[`notes/51`](../notes/51-look-info-panel.md); code: [`lookinfo.s`](../cc_profiles/ext/lookinfo.s).

- **Hooks: none new.** The wheel is GUI state `0x0202`, whose tables are already our copies (for UP in the Super Control Panel). In them, child 2's key
  handler (stock `0x60ccd287`) becomes `wheel_key` and its enter hook `wheel_enter`. Both run the stock handler for everything but INFO. In stock firmware INFO closes the wheel, as OK does.
- **Only for the wheel:** the same child serves the other Multifunction screens (Highlight & Shadow, for one), so both check the function id at `0x615f7730`
  (5032 = Color Creator). Elsewhere, and with no `LOOKS.BIN` loaded, INFO is stock.
- **Values** come from the loaded `LOOKS.BIN` record of the slot, or the built-in B&W table at Vivid −4, with the same range checks as the look engine. A slot without a look shows no panel.
- **Drawing:** stock labels only (widget `0x8010`), no images. The see-through box, the dividers and the 12 colour bars are empty labels with a fill colour.

**Checked:** om-emu (`ext/lookinfocheck.mjs`: every colour look and B&W stock against `LOOKS.BIN`, 25 times opened and closed with the memory given back, Highlight & Shadow with
stock INFO), three Preset MF tests, all pre-flash checks (outside the block nothing differs from L7a), then two flashes on 2026-12-23. The first took the look's name out of the
wheel's bottom bar while the panel was open, but the camera wrote it back; the second (`5642d1a4…`) keeps it in both places.

### Changing a look (L10a)

Every row of the panel can be changed, for that look and until the camera is turned off. Design and tests: notes [52](../notes/52-grain-list.md) (grain), [53](../notes/53-tone-editing.md) (tones) and
[55](../notes/55-all-settings-editing.md) (the rest); code: [`edit.s`](../cc_profiles/ext/edit.s) and [`grain.s`](../cc_profiles/ext/grain.s), in the second block. No hook of its own.

- **Where a change goes:** into the look's record in the heap copy of `LOOKS.BIN`, or the built-in B&W stock's beside it, which the look engine reads as it works. The file is never written.
  The block keeps two copies of all 39 records, as loaded and as they are to be, so a value put back to the look's own is that again, byte for byte.
- **When:** at each step of the value, but only while no unit of the camera's image buffer pool (`0xa1c29170`) is in use, because a photo's processing reads some bytes more than once.
  Otherwise the change waits, grey on the panel, and is tried again on every GUI message.
- **Live view:** the stock stage list makes the 12 colours, the matrix and the gamma from the record on every pass. The tone curve is made anew only for a new key, so the key (`P + 3084`) is
  set to -1. WB shift follows as well (seen on the camera). Grain and glow are for photos only.
- **The wheel's closing time** (GUI timer 500, 8 s in stock) is 60 s while the panel shows.
- **The dials' words:** with a look the front dial is named *Look* and the rear dial *Color* (*B&W* at −4). Stock's words are pictures (children `0x909`, `0x7d0`, `0x90b`, `0x90c`, `0x90d`
  of panel 129); they are hidden and two labels of ours stand in their place (`li_dials`). The dial icons are not touched, and slot 0 is stock.

**Checked:** om-emu (`ext/editcheck.mjs`, `tonecheck`, `graincheck`, `dialcheck`, `lookinfocheck`, `holdcheck`, three Preset MF tests), seven engine checks on changed records in `verify_om_emu.mjs`,
all pre-flash checks, then flashed 2026-12-23 (`4f317dd6…`): live view follows every setting, and photos show the changed glow and saturation.

### Grey wheel on a look (L10a, removed in L14e)

*With looks loaded the wheel can no longer be opened, so this hook and its code are gone; `0x60b083a6` is stock again.*

The graphics chip draws the wheel from a picture sheet that the camera reads into memory each time the wheel opens. Hook 30, right after that read, writes a grey copy of the plain ring over the
tinted one, which only slots 1-29 use. Slot 0 and Partial Color keep their colours. It needs a pack with all 29 slots filled. Code: [`ring.s`](https://github.com/yogihybo/Olympus-EM5ii-Firmware/blob/v1.3.0-alpha.2/cc_profiles/ext/ring.s); how the wheel is drawn:
[`notes/54`](../notes/54-wheel-drawing.md). Checked on Olympus's own sheet in `verify_flash_ext.mjs`, then on the camera (2026-12-23).

### Extra look packs (L11b)

*As in 1.3.0-alpha.2. Since L14e there are two extra packs, with other names and on the list of looks: [below](#list-of-looks-my-looks-and-film-l14e). Choosing, checking and the menu page work as described here.*

The rear dial (Vivid) picks the pack a look comes from: 0 = `LOOKS.BIN`, −3 to −1 and +1 to +3 = six more files, −4 = the built-in B&W stocks. Off by default. Design, traps and tests:
[`notes/56`](../notes/56-look-packs.md); code: [`packs.s`](../cc_profiles/ext/packs.s) and [`packpage.s`](../cc_profiles/ext/packpage.s), in the second block.

- **Choosing:** every stage of photos and live view, the EXIF name and the names on screen find their record with `find_look(hue, vivid)`. Hook 31 at its entry looks the pack up by Vivid, so no
  stage needs to know about packs, and a photo keeps the pack it was taken with.
- **Files:** `E118MOD/LOOKS_M1.BIN` to `_M3` (−1 to −3) and `LOOKS_P1.BIN` to `_P3` (+1 to +3), in the unchanged `LOOKS.BIN` format and with the same checks. They are only read, once per power-on, by the
  half-press task when the switch is on and no photo is in work. A missing or refused file means `LOOKS.BIN`'s looks. The packs take one more 16-KiB heap slot.
- **On screen:** the rear dial's word is *Pack +1*, *Empty +3* or *B&W -4*. The look info panel shows an extra pack's look but doesn't change it. The grey wheel needs 29 looks in every pack that is on.
- **The menu page** (Custom Features › Extra Look Packs) uses a page number the stock menu never opens. The switch is bit 8 of the Custom Features setting; the rows give each file's status.
- **Actions:** the tab's rows no longer fit the Accessory Port's six action entries, so `ext_act` hands over a list in the block, and the entries at `0x60f4df4c` are stock again.

**Checked:** om-emu (`packscheck`, `packnone`, `packsmenu`, `packspanel` and the 14 earlier tests), all pre-flash checks, then two flashes on 2026-12-26 (`5668d312…` without the page, `e45cf198…`):
a photo at each position from +2 to −4 has its own pack's look, by its EXIF name, and a damaged file gives `LOOKS.BIN`'s look.

### List of looks, My Looks and Film (L14e)

While looks are loaded, a screen of our own takes the Color Creator wheel's place, and picture mode `0x6f` is called Film. Without `LOOKS.BIN` all of it is stock. Notes:
[`57`](../notes/57-looks-screen.md) (the list), [`58`](../notes/58-my-looks.md) (saving), [`59`](../notes/59-film-mode.md) (Film, slots).

| Slot | Setting 618 (Vivid) | From |
|---|---|---|
| Slot B&W | −4 | the 10 built-in stocks |
| Slot 1 | 0 | `LOOKS.BIN` |
| Slot 2, Slot 3 | +1, +2 | `LOOKS_2.BIN`, `LOOKS_3.BIN`, with the switch on |
| My Looks | +3 | `MYLOOKS.BIN` |

- **The list** ([`list.s`](../cc_profiles/ext/list.s)) is GUI state `0x0206`, panel 226. Both ways to the wheel pass state `0x0201`, whose handler sends the camera there instead. The choice is written as the
  wheel writes it, to settings 617 (look) and 618 (slot), so photos, live view and EXIF need nothing new. A slot without looks is passed over.
- **Looks 30 to 32:** Olympus's wheel has 30 places, so a number above 29 goes back to 0 before that wheel opens without looks.
- **The settings panel** is the [look info panel](#look-info-panel-l7b-editing-since-l10a), beside the list. The looks of slots 2, 3 and My Looks can be changed as well, on two copies of the packs on the heap.
- **My Looks** ([`save.s`](../cc_profiles/ext/save.s)) is an ordinary version 4 look pack. A save starts from the file on the card, writes `MYLOOKS.BAK`, reads it back, then writes `MYLOOKS.BIN`, so one good
  file exists at any moment. Nothing is written while a photo is in work. No other pack is ever written.
- **B&W looks in the file:** their filter weights lie in bytes 38 to 40, because the Control Panel refuses the values the engine wants in bytes 0 to 2. They are put back on reading.
- **Film** ([`film.s`](../cc_profiles/ext/film.s)): four pictures and a text symbol of our own drawing ([`make_film_icon.py`](../tools/make_film_icon.py)), handed over by the image lookup and by a new hook at
  `0x60bb09b4`.

- **A look can be saved without a change** (L15d): from any slot but My Looks. It keeps its name if My Looks has none like it, otherwise it gets a number.
- **Long names** (L15f): 12 characters is the limit. To fit the v2, letters go from before a number at the end, so Kodachrome64 becomes "Kodachro64v2".

**Checked:** 24 om-emu tests, 58 offline checks of the loader and all pre-flash checks. On the camera, 2026-12-27, build by build (L12b to L14d; Panasonic 20 mm in the last): the slots, saving from slots 1
and 2, updating, deleting, My Looks after a power cycle, a photo with look 31, Preset MF; with L14e a B&W look saved and used for a photo. With L15f, 2026-12-29: looks saved as they are, and a long name.

### Reduce AF Hunting (L16g)

S-AF on slow lenses with a long focus travel, first of all the Panasonic 20mm f/1.7 ([issue 10](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/10)). Code: `cc_profiles/ext/focus.s`,
in the second block; everything is read and measured in [`notes/61`](../notes/61-saf-quick-press-20mm.md). All of it is behind *Custom Features › Reduce AF Hunting* (row id `CF_AF`), Off by default.

| Part | Hook | What it does with the row On | Lenses |
|---|---|---|---|
| `af_frame` | `0x60459827`, the verdict on a frame of the sweep | after 8 frames without a verdict: the last four readings more than 1/16 below the first four = the camera's own "wrong way" state (0x22), so it turns | all |
| `af_plan` | `0x60456c44`, the sweep's plan | from the second quarter of the range, towards far first instead of near | range over 8192 pulses (20mm: 16309) |
| `af_run` | `0x6045973e`, the wait for a frame | compares the readings of the run-up before the sweep; over 1/32 sharper = go on that way | as `af_plan` |
| `af_end` | the same | 384 pulses past infinity or the nearest focus, nothing getting sharper: reports the end of the travel. Not on a retry | range over 8192 pulses |
| `af_rls` | `0x604573f6`, the choice of the last move | a quick full press uses the half-press's way, which waits until the lens has stopped | bit 0x10 in the lens record's word 0x23c (the camera's "slow" lenses) |

- **Emulator (om-emu):** ten starts on six sharpness curves recorded from a real 20mm, clear (0.8 % noise) and faint (contrast × 0.06, 2.5 % noise, three seeds): 37 of 40 sweeps faster. Mean travel as time, Off / On:
  clear far 263 / 233 ms, clear near 200 / 181, faint far 387 / 238, faint near 200 / 192. Worst: 999 / 338 (faint far), 276 / 369 (faint near). Turns (about 50 ms each on the camera) and the shutter are not in it.
- **Camera (2026-12-29, 20mm at f/1.7):** less hunting by feel, not timed. 3 of 26 photos far out of focus (dark keyboard, close), cause open.
- **Open:** the release judgement (`0x6047e20a`) lets a shot through while there is no AF result, stock code; seen as a shot without focus after a failed one, not repeatable. Other lenses with the row On on the camera.
- The build keeps a log of the last focus runs in the heap (`af_rec`, 414 records); it is never written to the card.

### White balance in Color Creator (L6j, L6n)
Stock E-M5 Mark II firmware forces Color Creator to Auto white balance: the Super Control Panel highlights the WB cell but OK does nothing, and the A-B / G-M fine-tune is fixed at 0. Stock Color Creator applies its hue wheel by shifting the WB R/B gains, so it wants a known Auto base. The looks strip that tint (hook 4b), so they can render over any white balance.

- **Where the lock is:** every "may setting X take value V in the current state?" question goes to one table-driven restriction engine (`0x602a2a77` → evaluator `0x602a82f6`). Its rules are ROM data: 241 records of `0x14` B from `0x60372e34`, each a setting id and a list of condition groups; a group's conditions must all hold (property == value), and its value map says which values are allowed ("check") or what they are forced to ("apply"). The Art Filters' restrictions live in the same table.
- **The lock itself:** WB (setting 9, record `0x60372e84`), A-B (`0x5b`, `0x60372ec0`) and G-M (`0x85`, `0x60372ed4`) each have one group with one condition, picture mode (`0x6f`) == Color Creator (9), mapping every value to Auto / 0.
- **The change:** each record's group count `1 → 0` (`0x60372e8c`, `0x60372ec8`, `0x60372edc`): 3 bytes, no code. With no groups the rule never matches; every other record is unchanged.
- **Verified:** [`cc_profiles/verify_wb_cc_rule.mjs`](../cc_profiles/verify_wb_cc_rule.mjs) runs the camera's own rule engine on the firmware bytes (stock: non-Auto WB refused in Color Creator only; patched: allowed); om-emu's player showed the WB cell opening in Color Creator; after boot the rule lookup reads these records in place (checked in om-emu), so a RAM test of the 512-B sector worked live; then flashed. Full trace: [`notes/39`](../notes/39-wb-colorcreator-trace.md).
- **RAW Data Edit (L6n):** playback's RAW Data Edit has two saved settings sets with their own Picture Mode (properties `0x1f9`, `0x1fa`) and WB (settings `0x1f1`, `0x1f2`), and the table has a copy of the WB rule for each: records `0x60372e98` and `0x60372eac`, "Picture Mode == Color Creator → WB Auto" (no A-B / G-M copies). L6n sets both group counts to 0 (`0x60372ea0`, `0x60372eb4`; 2 bytes, the same sector as L6j's). The current look applies in RAW Data Edit, so a RAW can now be re-developed with a look and any WB. Verified by [`cc_profiles/verify_rawedit_wb_rule.mjs`](../cc_profiles/verify_rawedit_wb_rule.mjs) (the real engine on the L6m and L6n images, 24/24), the same engine on the booted L6n firmware in om-emu, a RAM test, and the flash: a WB change on a RAW saved a new JPEG with that WB.

### UP opens the Color Creator wheel (L6k)
In stock firmware the Color Creator wheel opens only from `Fn2` assigned to Multi Function: hold `Fn2` and turn a dial to Color Creator mode. That is awkward, and it ties up the button if the user wants it for another function. L6k adds UP: in the Super Control Panel's Picture Mode bar, with Color Creator highlighted, UP opens the wheel. L6k marked it with a white ▲ appended to the bar's label ("Color Creator ▲"); L6l replaced that with an arrow image above the icon (next section).

- **How Fn2 does it:** two tasks. The GUI task fills the direct-select request (`0x60ba071a`, function code `0x2e`) and sends `EVT_START_DIRECT_SELECT` (`0x9713`); the menu task's handler for that event returns the next state, `0x0201` (DIRECT_PREPARE), whose enter hook finds the request and opens Screen 129 (state `0x0202`).
- **Why UP did nothing:** in the bar (state `0x0407`) neither half is wired: UP has no GUI handler, and the bar's `0x9713` handler is `return 0`.
- **The change:** `up_gui` ([`cc_profiles/l6k_up.S`](../cc_profiles/l6k_up.S), 85 B at `0x60644880`) is installed as UP's GUI handler and does Fn2's GUI half when the bar is Picture Mode's and Color Creator is chosen; the bar's `0x9713` slot points at the live view's handler. `hint_hook` ([`cc_profiles/l6k_hint.S`](../cc_profiles/l6k_hint.S), 228 B at `0x60644900`) appends the inline icon token `@A067@` to string 1270 in that bar. Both stubs sit in the `imgbuff` debug-shell help text, ended early with a NUL. Stores go only to the LOOKS heap (`P+7072`).
- **Verified:** om-emu (the full dispatch sequence, the label), then a RAM test of the four sectors on the camera (wheel opens, both dials work, label shows ▲), then the built image in om-emu, then flashed 2026-12-13: PASS. Full trace: [`notes/42`](../notes/42-key-press-path.md).

### The UP hint as an arrow above the icon (L6l)
L6l replaces L6k's text hint with the firmware's own yellow-green ▲ (image 747, 24 × 10, the colour of the bar's ◀ ▶ end arrows), drawn just under the bar's top line, directly above the highlighted Color Creator icon wherever the strip has scrolled it. The label goes back to plain "Color Creator" (or the look name).

- **The change:** [`cc_profiles/l6l_arrow.S`](../cc_profiles/l6l_arrow.S) (1,156 B at `0x60644a00`, in the same `imgbuff` help text, past L6k's hint) with two entries. `arrow_post` (hud_hook's exit `jmp` at `0x60d94b37`, after the GUI event filter) creates seven image widgets in the strip panel (id 178, ids `0x7a00+k`) once per panel, from seven copies of the stock descriptor `0x60e39d90`, then shows or hides each from its slot's current image. `sh_hook` (the set-image helper's `call 0x60bf082c` at `0x60cd8fe9`) shows arrow k when strip slot k gets image 3440 (the highlighted Color Creator icon) in the Picture Mode bar (state `0x0407`, setting 262 = `0x6f`) and hides it otherwise, so the arrow follows the highlight with no lag. L6k's GetString jump goes back to L6g's `0x605f6440`, and its 228-B hint returns to the stock help text.
- **Camera lesson:** an image widget created hidden never draws on the camera, even when shown later (om-emu draws it). The arrows are created visible and hidden at once; a debug build that left them visible showed creation and the show/hide hook both work on the camera.
- **Verified:** om-emu (the built image: arrow on Color Creator only, at bar open and after scrolling, none on other bars), the camera's updater in om-emu (`0x0000`, a 1-bit flip `0x3211`), then a RAM test of the seven sectors on the camera, then flashed 2026-12-13: PASS. Full trace: [`notes/42`](../notes/42-key-press-path.md).

### MENU on the wheel keeps Color Creator; the wheel keeps its Quit hint (L6m)
- **The stock quirk:** MENU on the Color Creator screen (Fn2's wheel, and UP's since L6k) is "cancel": `0x60ccd2bf` puts the picture mode back to the one saved in setting 1512 when the screen opened, or to Natural (1) if that is not allowed. The screen saves the mode only when it was not Color Creator already (`0x60ccd899`: `cmp 21,d0; beq`), and two other routines reset 1512 to 1, so opened from Color Creator, MENU switched to Natural. Present since stock; found with an om-emu trace of the MENU press (the setting write `111 = 0` from `0x60ccd2cc`).
- **The fix:** the `beq` → two `nop`s (`0x60ccd89b`): the screen always saves the current mode. Opened from Color Creator, MENU leaves Color Creator; opened from another mode, MENU goes back to it as in stock.
- **The Quit hint:** the wheel's bottom-left label is one text item; hook 9b replaced its stock "Quit [MENU]" (string 1259, `"Quit @A025@"`) with the look name. [`cc_profiles/l6m_wheel.S`](../cc_profiles/l6m_wheel.S) (77 B at `0x60644ea0`, after the L6l arrow) writes `"Quit @A025@ "` first, reached by a `jmp` from the hook's two text starts (`0x60fe241e` look name, `0x60fe23ed` "BW: Slots 01-10"): the label reads "Quit [MENU] 01: Velvia". The literal-text label draws the `@A025@` token as the MENU key icon.
- **Verified:** om-emu (MENU after UP keeps 21; the stubs and jumps disassembled), the camera's updater in om-emu (`0x0000`, a 1-bit flip `0x3211`), then a RAM test of the four sectors on the camera, then flashed 2026-12-13: PASS. Full trace: [`notes/42`](../notes/42-key-press-path.md).

### Freed Code Space: Debug-Shell Help Strings

The five free tails above are full, and the flash ladder showed two hard rules for anything flashed (see [`notes/23-flash-ladder.md`](../notes/23-flash-ladder.md)):
- **Boot loads block 0 one section at a time** (user start `0x60196f43 … 0x60197e0b`), and **only the section ranges**: a marker flashed in the gap between sections never reached RAM (canary L1b). A hook must only jump to code in its own or an earlier-loaded section; the first pipeline flash (L6) broke this and hung Live View at boot.
- **No code may store into the loaded image** (upstream E-P7 lesson; our first `PATCH.BIN` loader crashed this way).

The firmware packs its functions back to back (36 B of real padding in boot loads 1–3), and its large zero runs are data tables. The usable space is in the **hidden U_SHELL debug-shell help texts**: each long help string is referenced **only at its start**, by `mov <string>,a0; call 0x60023043` (the firmware's print routine, 3,133 call sites), and nothing points into its body. Shortening the string with an early NUL frees the rest; the only visible effect is a shorter help message in a debug shell that ordinary users never see.

- **Found with a full reference map:** every 32-bit value at every byte offset of the image (both the `0x6…` cached and `0xa…` uncached aliases) plus every hex/decimal immediate and branch target in the disassembly. Strings ≥ 60 B referenced only at their start: **≈ 10.4 KB in load 1, ≈ 12.9 KB in load 2, ≈ 14.1 KB in load 3**.
- **Also in use (L6i / L6i1, distance bar):** `aud …` and `movp …` in sec4 (hook body, descriptors and the ∞-over-m image, `0x60d94af0` / `0x60dabd78`); `mvr ctrl`, `mvr out`, `mdet …`, `---rec write commands---` and `sync upd osdm …` in sec2 (scale, pixel and RLE code, widget table, label texts, decimal points, log table and shared records); [`notes/29`](../notes/29-hud-focus-dof.md) §13.
- **Also in use (L6h, screenshot):** six `mvr` / `file` help texts in load 3 (`shot_bmp`, `shot_try`, the img2 overlay code, the label and value-cell copies) and two more `api …` texts in load 2 (`0x603b9ae9`, `0x603b9bf9`) for the setting value lists, which must load with the setting records they serve. The full list is in [`notes/28`](../notes/28-code-caves.md).
- **In use:** `"avm debug print tools …"` (`0x605f62eb`, 999 B, load 3; printed by `0x60486dbd`) → kept as `"avm\n"`, holds the 7 load-3 stubs. `"api dbghist size <val> …"` (`0x603b9e7c`, 115 B, load 2; printed at `0x602c9edc`) → kept as `"api\n"`, holds the `nr_get` stub (its site is in load 2).
- **Checked at every build:** `build_and_patch.py` requires the exact stock string bytes and that the print site loads exactly that start; `flash_ladder.py` re-scans the stock image for any pointer into the freed parts (0 found) and that both starts are still referenced.
- **Entry stubs:** each pipeline hook site now jumps to a small stub placed here. It tests the `LOOKS.BIN` pointer's top byte (`btst 0x80,(0xa1c18aff)`, no register; `.bss` is 0 at boot): before the looks load it replays the site's original instructions and continues stock; after the half-press, when every section is loaded, it jumps to the real hook. `verify_stubs.mjs` checks all 8 against stock (3,072 cases each, image read-only).

The looks' runtime state is **5 bytes** of verified zero-reference uncached `.bss` (`0xa1c18afb` latch, `0xa1c18afc` `pack_ptr`) plus one `8,192 B` uncached `scheap_phyalloc` buffer `P` (`LOOKS.BIN` + split-tone cache + two alternating `3 × 512 B` RGB gamma slots + OSD UTF-16LE buffers (`P+6160`, `P+6256`; playback name `P+7040`) + 10 immutable 64-B B&W preset records at `P+6400..7039` + the one-shot pool-switch marker `E1AP` at `P+8176`). `fw_val` uses only its own stack frame. The feature block adds the state word `0xa1c18af4`, one flag byte (`0xa1c18afa`: bit 0 the preset has been driven, bit 1 the setting screen has switched to S-AF), its 16,384-B heap block, and the 8 KB block the distance bar draws in.

### Key Presses (GUI Input Path)

A button press passes through five table-driven stages in three tasks before a screen acts on it. Full detail, with the tables and the UP-in-the-picture-mode-bar example, is in [`notes/42-key-press-path.md`](../notes/42-key-press-path.md).

| Stage | Code | Table | Note |
|---|---|---|---|
| 1. Raw key → GUI code (key task) | `0x60baa2b0` | `0x60dd7e94` | UP raw `0x34` → `0x01000006`; release = press + 1 |
| 2. GUI code → menu message (GUI task) | `0x60ba4554` | `0x60dccfcc` (SS_MENU_LV) | sends `EVT_KEY_*` (UP on = `0x9004`); names at `0x60fa70d8` |
| 3. Global event filter (menu task) | `0x60cec1d1` at `0x60bb43dc` | `0x60fa8bf0` | hook 21; returns 1 = consumed |
| 4. Keymap dispatch for the GUI state | `0x60bc5dd5` at `0x60bb43fa` | `*0x615e9970` | status 3 = not in keymap (`0x60bc5e14`) |
| 5. Active page | `0x60c63ef8`, then page vtable +44 | `0x60f49c7c` | UP in the picture-mode bar is dropped here |

### Static Hook Map (E-M5 II 4.1, base `0x60021020`)

| # | Site | Role |
|---|---|---|
| 1 | `0x606cd4a8` | `HLS_EVENT` half-press loader (`C:\E118MOD\LOOKS.BIN` v3 & v4 + `bw_expand`) |
| 2 | `0x6062cbe0` | Color Creator chroma curve neutralize (`0x605fd9d9`) |
| 3 | `0x604df2b6` | 12-sector H/S/L selector (PEN-F builder + Caduceus v0.36.1 H/L) |
| 4a–b | `0x604e3a5d`, `0x604e3bd6` | Per-look WB shift (`A-B`, `G-M`) + strip Color Creator 30-step WB tint |
| 5 | `0x604e0304` | v4 3×3 colour matrix (`N = L · M`) + B&W linear-RGB channel mixer (`N = W · M`) |
| 6 | `0x604de05f` | v4 Base Tone Curve (`standard..flat/log`) + 10-bit RGB Split Toning |
| 7 | `0x604e036d` | Per-look Tone Curve (H/S/M spline + Blacks/Whites cubic remap) |
| 8 | `0x60537de4` | EXIF `ImageDescription` (`0x010E`) & `UserComment` (`0x9286`) look name |
| 9 | `0x60bc57e0` | Global OSD `GetString` (SCP & Picture Mode look name) |
| 9c | `0x60bc57e0` → `0x605f6440` | `pb_name_hook` (L6g): the `GetString` entry now lands here first. Id `0x0cc0` → the photo's EXIF `ImageDescription` via stock `api_play_Get_ExifTag_ASCII` (`0x602dea00`, IFD0 `0x010E`), copied as UTF-16 to `P+7040`; empty, over 12 chars or no `LOOKS.BIN` → stock "Color Creator". Every other id goes on to hook 9 unchanged ([notes/26](../notes/26-playback-look-name.md)) |
| 9d | `0x60bd9c4d` | Playback detail Picture Mode name (L6g, data only): case 22 (Color Creator) of `"GUI App picmode"` (`0x60bd9b00`) `mov 1270,d3` → `mov 0x0cc0,d3`. Reached only from `CPlaySingleFrame::showDispDetail_Entry` (`0x60bd7eac`, `d1 = 0`), so the SCP, menus and wheel keep id 1270 and the live look. Found with a RAM-only probe that showed the label's caller chain on screen |
| 9b | `0x60c77556` | Screen 129 Color Creator wheel live bottom-bar label (`"01: Velvia"` / `"BW 01: Acros"`) |
| 10–13 | `0x604ae733`, `0x604ad605`, `0x604e35d3`, `0x604d2406` | Hardware Film Grain (`0x8001` tile, Combiner 35 Fine / 36 Film) + Combiner 11/12 Bloom / Red Halation / Amber Bloom / Clarity |
| 14–15 | `0x604a9ff7`, `0x604ad9b7` | Job ctor Hue/Vivid pre-cache + `job[12]=1` SDRAM-pool & LV guards + Soft Focus `0x80` + Block-2 composable Grain+Bloom worklist |
| 16 | `0x6023fb30` | Grain-aware Noise Filter override (Fine → Low `-1`, Film → Off `-2`) |
| 17 | `0x604ab138` | `req_mode_hook`: keeps `REQ[8..9] = 0` for `mode == 9` so Art-Filter LUTs stay bypassed while `job[12] = 1` runs Block 2 |
| 18 | `0x60520b34` | `pool_gate_hook` (sec2 tail): selects TruePic VII `196.65 MB` SDRAM Pool Mode `1` (`0xa1c2baec`) for `mode == 9` once `LOOKS.BIN` is loaded; stock at boot |
| — | `hls_exit` (`0x603f8158`) | `ap_post`: on the first half-press after `LOOKS.BIN` loads, in Color Creator with the small pool, calls stock `api_rec_Notify_Rec_Mode_Change` once, so the 196 MB pool is in place with no Picture Mode change |
| 19 | `0x60c198ab` | `fw_val`: the Firmware view's Body value call; appends `" CC"` (`Body 4.1 CC`) |
| 20 | `hls_exit` (`0x603f8158`) → `0x6064a5d8` | `shot_try` (L6h): a key press on a button set to the new Button Function **Screenshot** (`0x3d1`) writes `SHOTnnnn.BMP` (720 × 480, 24-bit) of the screen: live view (or the menu background), the colour-wheel ring overlay and the three OSD planes, read from the buffers the display driver is showing. Every other event goes on to `ap_post`. Menu entries: the setting value lists, the picker's name/help tables and the 11 button rows point at extended copies ([notes/27](../notes/27-button-function-screenshot.md)) |
| 21 | `0x60bb43dc` → `t_gui` → block | `premf_ev`, then `hud_hook` (L6i; in the feature block since L6o): the GUI event filter call; Preset MF's checks, then, after the stock filter, on Panel 10's live-view tick (`0xf001`), draws the focus distance bar: 12 widgets added to Panel 10 (one image item whose 400 × 12 bitmap is built in a `scheap_phyalloc` buffer, the ∞-over-m mark and two decimal points, eight clock-style digit labels), log scale 0.25–30 m, depth of field from focal length and aperture (c = 0.015 mm) ([notes/29](../notes/29-hud-focus-dof.md) §13) |
| 22 | `0x60bc57e0` → `0x60644900` | `hint_hook` (L6k; removed in L6l): in front of 9c; string 1270 in the Picture Mode bar (state `0x0407`) gets `" @A067@"` (the UP-key icon) appended; everything else goes on to `0x605f6440` |
| 23 | GUI key table word `0x60dcd018` → `0x60644880` | `up_gui` (L6k): UP in the Picture Mode bar with Color Creator chosen does Fn2's GUI half (direct-select request + `0x9713`); with the bar's `0x9713` menu slot `0x60f80760` → `0x60c60b4a` this opens the wheel |
| 24 | hook 21's exit → `0x60644a00` | `arrow_post` (L6l): in a bar state, creates the seven UP-arrow widgets in the strip panel once and syncs them to the slots; then `jmp 0x60bb43e3` as before |
| 26 | `0x60fe241e`, `0x60fe23ed` (inside hook 9b) → `0x60644ea0`, `0x60644ebe` | `wq_name`, `wq_bw` (L6m): write `"Quit @A025@ "` before the wheel's look name / B&W hint, then continue in 9b |
| 25 | `call 0x60bf082c` at `0x60cd8fe9` → `0x60644af9` | `sh_hook` (L6l): on each strip slot's image change, shows its arrow only for the highlighted Color Creator icon in the Picture Mode bar; then goes on into `0x60bf082c` |
| 27 | `0x603f8158` → `t_hls` | L6o: the feature block's loader, once live view is up; then hook 20 |
| 28 | twelve more sites | L6o: Preset MF, listed under [The Feature Block](#the-feature-block-l6o) |
| 29 | `0x60c8d569`, `0x60c8e0e0`, `0x60c6cf67`, `0x60413af3`, `0x60555877` | L7a: the Custom Features tab, its pickers, any-lens stacking and the movie time limit ([Custom Features](#custom-features-menu-tab-l7a)); plus the menu data edits listed there |
| 30 | `0x60b083a6` (stock again since L14e) | `ext_ring` → `wheel_grey` (L10a): after the Color Creator wheel's picture sheet is read, a grey ring for the looks ([Grey wheel](#grey-wheel-on-a-look-l10a-removed-in-l14e)) |
| 31 | `0x603f8304` → `t_find` → block | `ext_find` → `pk_look` (L11b): the pack a look's record comes from ([Extra look packs](#extra-look-packs-l11b)) |
| 32 | `0x60c68827` → `t_act` → block | `ext_act` (L11b): our menu rows' actions |
| 33 | `0x60bb09b4` → `t_sym` → block | `ext_sym` (L14e): a symbol in a text; Film's own icon |
| 34 | `0x6047c960` → `t_ftaf` → block | `premf_ftaf` (L15a): Full-time AF reads as Off in P-MF ([Aperture preview](#aperture-preview-l15a-to-l15c)) |
| 35 | inside `0x60148f1f` (`0x60148f79`, `0x60148fb9`, `0x60148ffe`) → block | `land_pv` (L15b, L15c): the lens command for the aperture carries the lens's position in P-MF |
| 36 | `0x60ca0e41` → `t_half` → block | `ext_half` (L17b): what live view shows while half-pressed ([Hide Info on Half-Press](#hide-info-on-half-press-l17b)) |

Not a hook: **L6j** changes data only, the group count of three setting-restriction records (`0x60372e8c`, `0x60372ec8`, `0x60372edc`: WB, A-B, G-M in Color Creator), read by the stock rule engine `0x602a2a77`.

### Verification Status
- **Offline real-ISA MN103 emulation ([`cc_profiles/verify_om_emu.mjs`](../cc_profiles/verify_om_emu.mjs)):** **`141/141 PASS`** using `om-emu` with the entire firmware mapped `K_ROM` (read-only) against unmodified official `LOOKS.BIN` v4 (`v0.36.1`) and v3 (`v0.33a`) — covering loader frames & CRC rejections, 12-sector H/S/L, 3×3 matrices, WB shifts, all 7 base curves, split toning, tone curves, Live View idempotence, EXIF, SCP/Menu & Wheel OSD, all 10 B&W linear-RGB mono presets (`R == G == B` bit-exact), hardware grain combiners 35/36, composable Grain+Bloom/Halation/Clarity combiners 11/12, grain-aware Noise Filter, the gated pool hook in both boot and post-half-press states, and SDRAM-pool / Live View fail-safe guards. The 141 cases include looks changed between two Live View passes (L10a), the one-shot pool switch and the playback look name (L6g) (`ap_post`). `verify_stubs.mjs` and `verify_pool_hook.mjs` check the entry stubs (3,072 cases each) and the pool hook (133,128 cases per state) against stock; `verify_fwver.mjs` checks the Firmware screen value (7/7); `verify_plugin.mjs` checks the parked plugin layer (24/24).
- **Flashed on the camera:** every feature group was then flashed one at a time and passed (flash ladder L3–L15f, section 4). The user patch rebuilds the L15f update byte for byte.
- **Feature block (L6o):** `verify_flash_ext.mjs` (35/35 then, 65/65 with the second block, 68/68 with L11b, 58/58 since L14e, without the grey wheel's, 63/63 with L17b), `ext/preflash.py` all checks, om-emu with a good, a missing and a damaged block, two camera RAM tests, then the flash ([The Feature Block](#the-feature-block-l6o)).
- **L6j (data only):** [`cc_profiles/verify_wb_cc_rule.mjs`](../cc_profiles/verify_wb_cc_rule.mjs) runs the camera's own restriction engine (`0x602a2a77`) in `om-emu` on the firmware bytes: stock refuses a non-Auto WB in Color Creator only, the patched image allows it (`PASS`, 8/8 cases). Then om-emu's player (WB cell opens in Color Creator), a RAM test of the 512-B sector with before/after dumps, and the flash.
- **On-device zero-flash RAM verification (real E-M5 II 4.1):** **100% of Tier 0, Tier 1, and Tier 2 verified live on real hardware** (full log and quantitative JPEG analysis in [`notes/19-caduceus-on-device-verification.md`](../notes/19-caduceus-on-device-verification.md)) — including Wheel OSD, EXIF, B&W Mono (`R == G == B`), Grain-aware NR (`0 / -1 / -2`), Hardware Fine/Film Grain, Red Halation (`CineStill800`), Amber Bloom (`Polaroid`), Clarity (`Atrophy`), and clean Live View across all modes.

---

## 3. Build, Verify & Zero-Flash RAM Test

### Prerequisites
Only needed to change the firmware; to install it, use the [README](../README.md). Everything below is
gitignored and stays local.
1. The official files in `firmware/`: `OLY_E_118_4100_0000_0000.BIN` (E-M5 II 4.1, SHA-256 `c03050db…`) and
   `OLY_E_122_3101_0000_0000.BIN` (PEN-F 3.1, `77398610…`). [`tools/om_firmware_catalog.py`](../tools/om_firmware_catalog.py)
   queries OM System's firmware catalog (it sends a zeroed MAC address and serial number) and can download the
   offered file; [`tools/download_fw.py`](../tools/download_fw.py) downloads one and checks it against these
   SHA-256 values ([`notes/32`](../notes/32-msys2-toolchain-rebuild.md)).
2. Their decoded blocks, made in-repo with [`encode/extract.py`](../encode/extract.py), which de-scrambles each
   block, verifies its checksum and requires the container to round-trip byte for byte
   ([`notes/32`](../notes/32-msys2-toolchain-rebuild.md); same output as fishcu/oly_fw_analysis
   `oly_container.py`, [`notes/01`](../notes/01-decode-and-first-scan.md)):
   ```bash
   python -I encode/extract.py --image firmware/OLY_E_118_4100_0000_0000.BIN --out em5ii_4.1
   python -I encode/extract.py --image firmware/OLY_E_122_3101_0000_0000.BIN --out penf_3.1
   ```
   - `em5ii_4.1/00_0100_40300020.decoded.bin` (SHA-256 prefix `ecd9603c`, base `0x60021020`)
   - `penf_3.1/00_0100_403a0020.decoded.bin` (SHA-256 prefix `a2eb1d1f`, base `0x60021020`)
3. Checkouts next to the sources: `om-emu/` from [flatpanda/om-emu](https://github.com/flatpanda/om-emu) (MIT; the
   MN103 emulator the checks run on, tested at commit `c679f51` (v2026.12.27)) and `caduceus-ep7/`
   (the test `LOOKS.BIN` files).
4. For `flash_ladder.py`: the live-RAM-tested reference image `cc_profiles/build/ram_tested/00_0100_40300020.cc.patched.bin`,
   rebuilt from commit `a5dac41`.
5. `mn10300-elf-as` / `mn10300-elf-ld` toolchain (GNU binutils 2.45 for `mn10300-elf` in
   `C:\msys64\opt\mn10300\bin`, the path `cc_profiles/build.sh` expects; the feature block's scripts take another folder from `MN10300_BIN`; build recipe, pitfalls and smoke test in
   [`notes/32`](../notes/32-msys2-toolchain-rebuild.md)), Python 3.10+, and Node.js 20+.

### Assemble, Patch & Verify Offline
```bash
# Assemble cc_stub.s, splice the PEN-F builder + hook sites into a local copy of the
# E-M5 II 4.1 main image, and run every emulator check
# (om-emu 141/141, plugin layer 24/24, fw_val 7/7, entry stubs, pool gate).
bash cc_profiles/build.sh

# Flash ladder: verify every step (static + the camera's own updater in om-emu).
python -I cc_profiles/flash_ladder.py
# Emit one step's update file (only after a RAM test; see notes/23):
python -I cc_profiles/flash_ladder.py --emit L6i1 --i-understand-brick-risk

# Distance bar: generate the scale data, build the RAM-test image on top of L6h, run the om-emu checks:
python -I tools/make_hud_bar_data.py
python -I cc_profiles/build_hud_dof.py
node cc_profiles/verify_hud_dof.mjs

# Regenerate the user patch recipe from a camera-tested step (checked byte for byte):
python -I cc_profiles/make_patch.py --step L6i1

# L6j is data on top of the L6i1 recipe (no code, not a flash_ladder.py step): write patch/L6j.json,
# and optionally the image, the update file and the RAM-test slices WBU.BIN / WBS.BIN; then check the
# camera's restriction engine on stock vs patched bytes:
python -I cc_profiles/make_wb_unlock.py --build build/L6j --ram-slices
node cc_profiles/verify_wb_cc_rule.mjs

# L6k (UP opens the Color Creator wheel, UP hint) on top of the L6j recipe: assembles
# cc_profiles/l6k_up.S and l6k_hint.S (checked against the RAM-tested bytes), writes patch/L6k.json,
# and optionally the image, the update file and the four sector slices (UPU/TBU/MSU/GSU.BIN):
python -I cc_profiles/make_l6k.py --build build/L6k --ram-slices

# L6l (the UP hint as the firmware's arrow above the icon) on top of the L6k recipe: assembles
# cc_profiles/l6l_arrow.S (checked against the RAM-tested bytes), writes patch/L6l.json, and
# optionally the image, the update file and the seven sector slices (load GS first, HX last):
python -I cc_profiles/make_l6l.py --build build/L6l --ram-slices

# L6m (MENU on the wheel keeps Color Creator; "Quit [MENU]" kept before the look name) on top of
# the L6l recipe: assembles cc_profiles/l6m_wheel.S (checked against the RAM-tested bytes), writes
# patch/L6m.json, and optionally the image, the update file and the four slices (WQ, PM, WB, WN):
python -I cc_profiles/make_l6m.py --build build/L6m --ram-slices

# L6n (WB unlocked in RAW Data Edit's Color Creator: two rule-record group counts; the distance bar's
# manual-lens gate and transparent placeholder, rebuilt from hud_dof.s and pinned to the tested hashes)
# on top of the L6m recipe: writes patch/L6n.json, and optionally the image, the update file, the slice
# RWU and the bar's changed sectors (LG0U..):
python -I cc_profiles/make_l6n.py --build build/L6n --ram-slices

# The feature block (L6o to the current step) on top of the L6n recipe: assembles both parts and the stubs, and
# writes the image, the recipe (L17c.json) and the RAM-test slices into build/ext/; then check the loader, build the
# update file and the two ways back into build/L17c/ and run every pre-flash check:
python -I cc_profiles/ext/make_ext.py
node cc_profiles/verify_flash_ext.mjs
python -I cc_profiles/ext/preflash.py

# Stage zero-flash RAM-only SD test files (PARAMDT/, E118MOD/LOOKS.BIN, 512-B slices),
# or only the blocks that differ between two ladder steps:
python cc_profiles/make_ram_test_files.py --looks caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN
python cc_profiles/make_ram_test_files.py --delta-base cc_profiles/build/ladder/L6f/block0.decoded.bin   --delta-target cc_profiles/build/ladder/L6g/block0.decoded.bin --enable-last 0x60BD9C4D --out <dir>
```

### The user patch (`em5ii_patch.py`, `patch/L15f.json`)
The recipe holds only this project's bytes (447 edits, 33,837 B), seven copies of a stock 88-B image descriptor (the UP arrows), one of an 80-B widget record (in the feature block), five copy instructions for the
1,482 B of E-M5 II menu tables the screenshot build extends (picker names and help, row value cells, two
setting value lists; copied within the user's own E-M5 II file), and two copy instructions for the
544 B reused from PEN-F 3.1 (the 12-sector table builder, 504 B with one pointer fixed up, and the
40-B saturation gain table; the E-M5 II has neither, [`notes/03`](../notes/03-penf-twin-results.md)).
`em5ii_patch.py` checks both official files by SHA-256, applies the recipe and writes nothing unless
the main image, the update file and the restore file equal the camera-tested build.

### Make Your Own Looks
1. Open the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)**, choose or edit up to 32 looks (29 up to version 1.2), and export **`LOOKS.BIN`** (v3 or v4). The Control Panel has an **Olympus OM-D E-M5 Mark II** target in its camera chooser, which exports `E118MOD/LOOKS.BIN` (added upstream in [`cakelesscoder/caduceus-ep7#74`](https://github.com/cakelesscoder/caduceus-ep7/pull/74), merged 2026-12-11).
2. Copy `LOOKS.BIN` to **`E118MOD/LOOKS.BIN`** on your SD card.
3. Power on and **half-press the shutter once**. Since L14e: open **Film** (`Fn2`, or UP on Film in the Super Control Panel's Picture Mode bar) and choose a look from the list. Up to 1.2: open **Color Creator** (`Fn2`, or UP on Color Creator in the Super Control Panel's Picture Mode bar), and spin Slots **1–29** (Slot **0** = stock Color Creator; **Vivid `-4`** = 10 B&W film stocks on Slots **1–10**).

### Zero-Flash RAM Testing Over Wi-Fi (`U_SHELL`)
See [`notes/16b-staged-ram-test-plan.md`](../notes/16b-staged-ram-test-plan.md) (the original staged plan) and [`cc_profiles/ushell.py`](../cc_profiles/ushell.py) (guarded telnet client that blocks `flash`/`format`/`rm`/`rmdir`/`umount` and handles E-M5 II's CRLF + single-connection `WIFI WSHELL` quirks). Powering off reverts volatile RAM to the flashed firmware. Each power-on allows only one U_SHELL TCP connection, and `file memdump` right after a capture returns `0x0e00` (card busy) for a few seconds.

**Shell rules learned the hard way (2026-12-12, L6j):** a command line must be **≤ 30 characters** (the shell reads 32-byte blocks), so use short card names (`W0`, `WBU.BIN`) and leave `memload`'s length out (it loads the whole file). The single connection is used up by *any* accepted TCP connection, including a port check such as `Test-NetConnection 192.168.0.10 -Port 23`: send the whole batch in one `ushell.py` run and check the Wi-Fi link by the adapter's gateway instead. `ushell.py` refuses over-long commands before it connects and retries only the connect, since the shell starts listening a little after the Wi-Fi comes up.

### Running om-emu on Windows
`om-emu` is written for Linux: on Windows its paths break on the drive letter and on spaces. Load the shim [`tools/om-emu-winpath.mjs`](../tools/om-emu-winpath.mjs) for om-emu runs only (om-emu itself is unchanged), unpack the official files once, then start the player on a patched image:
```bash
export NODE_OPTIONS="--import=file:///C:/path/to/repo/tools/om-emu-winpath.mjs"   # spaces as %20
cd om-emu
node emu/bin/fetch-fw.mjs --model E118 --bin ../firmware/OLY_E_118_4100_0000_0000.BIN
node emu/bin/fetch-fw.mjs --model E122 --bin ../firmware/OLY_E_122_3101_0000_0000.BIN   # E118 runs through E122's port
node emu/bin/card.mjs new ../build/card-E118.omsd --model E118          # a card the firmware formats
node emu/bin/card.mjs put ../build/card-E118.omsd LOOKS.BIN E118MOD/LOOKS.BIN
OM_EMU_CARD=../build/card-E118.omsd node emu/bin/play.mjs --model E118 --main ../build/L6j/main.decoded.bin --nvram off --no-browser
```
It prints `http://127.0.0.1:PORT/?t=TOKEN` (this computer only). The E-M5 II port keeps no settings between starts (`--nvram off` is required), and `--debug-api` adds a memory-read route (`POST /api/debug`, op `read`).

- **Line endings:** keep the om-emu clone byte-identical to upstream: `git -C om-emu config core.autocrlf false`, then check it out again. With CRLF files, `emu/bin/test-pure.mjs` stops at `test_site.mjs`, and any PR diff would be noisy.
- **Version in use (2026-12-12):** upstream `88e6502` plus branch `e118-buttons-hold-latch` of the fork `yogihybo/om-emu` (4 commits: E-M5 II Fn1–Fn4 names, with Fn3 by the viewfinder and Fn4 the HDR button; the hold-latch, Shift+click or right-click a button to hold it, e.g. hold Fn2 and turn the main dial to choose its function; the page no longer stops at E118's four raw keys without a UI_IN entry, with a test). Merged upstream 2026-12-13 as [flatpanda/om-emu#15](https://github.com/flatpanda/om-emu/pull/15) (rebased; the last of the four is `c41cf79`), so upstream `main` from `c41cf79` on has all of it and the fork branch is no longer needed. `om-emu/` is gitignored here; its remotes are `origin` = the fork and `upstream` = `flatpanda/om-emu`.
- **Tests on Windows:** `node emu/bin/test-pure.mjs` (with the shim) passes everything except 4 checks that unmodified upstream also fails on Windows (Windows paths in the patch-overlay and S-NVRAM file names, and a read-only folder `card.mjs` can still write to).

---

## 4. Flash Ladder

The features above were first verified in volatile RAM over Wi-Fi `U_SHELL`, then flashed **one feature group at a time**, following upstream Caduceus's incremental rules. L15f is the current build, version 1.3.0. L16g is the test build 1.4.0-alpha.1, L17g 1.4.0-alpha.3. Full record: [`notes/23-flash-ladder.md`](../notes/23-flash-ladder.md).

### Flash Ladder (main-only SD update, `DCOLYMP/E1184100.BIN` + `OK + Power`)
Every step is built and checked by [`cc_profiles/flash_ladder.py`](../cc_profiles/flash_ladder.py) before it goes near the camera: region/stock-site audit, byte equality with the RAM-tested image, container round trip, **restore file == official block 0**, the camera's **own updater validator run in om-emu** (accepts; corrupted copies rejected `0x3211` / `0x3202`), static store audit, **boot load-order audit**, and the freed-string audit. It writes an update file only with `--emit Lk --i-understand-brick-risk`.

| Step | Adds | Camera result |
|---|---|---|
| L0 / L2 | stock main-only restore | **PASS** — main-only packages accepted; LED ~20 s solid, then ~2 Hz blink = written; restore over a patched flash proven |
| L1b | data markers only (sec2 tail + gap) | **PASS** — patched flashes are written; section tails load at boot, the inter-section gap does not |
| L3 | core looks (hooks 1–5) | **PASS** — `LOOKS.BIN` loads; camera WB gains confirm the Color Creator tint strip vs stock |
| L4 | tone (hooks 6–7) | **PASS** — tone cache shows the curve built on the selected slot |
| L5 | UI/EXIF (hooks 8, 9, 9b) | **PASS** — look names in EXIF, wheel, SCP and menus |
| L6 | pipeline (hooks 10–17), original | **FAIL** — Live View hang at boot (hooks jumped into later-loaded sections); **recovered to stock via SD** |
| L6a | gated pool hook (18) | **PASS** — stock pool at boot (incl. power-on in Color Creator); 196 MB after half-press + Picture Mode change |
| L6b | NR override + REQ mode keeper via entry stubs in freed help strings | **PASS** — NoiseFilter 0 / −2 per look in EXIF |
| L6c–L6d | grain/bloom pipeline (hooks 10–15) via entry stubs = full Tier 2 set | **PASS** — normal boot incl. Color Creator; CineStill800 flat-area grain 3.5× the L6b shot (6.4 vs 1.8), no-grain looks unchanged |
| L6e | one-shot auto pool switch (stock `api_rec_Notify_Rec_Mode_Change` after `LOOKS.BIN` loads) | **PASS** — Color Creator power-on, first half-press: CineStill800 grain 6.0 with no Picture Mode change; Natural unchanged |
| L6f | custom-firmware marker: Setup › Firmware shows `Body 4.1 CC` | **PASS** — marker shown; looks and grain unchanged (6.1) |
| L6g | playback look name (hooks 9c, 9d) | **PASS** — playback `INFO` shows each photo's own look (colour, B&W, slot 0 → "Color Creator"); SCP and menus still show the live look; Natural and Rec View unchanged. First build patched the wrong table (Rec View's, `0x60f7a57c`); two RAM tests and a probe found the right site |
| L6h | Screenshot Button Function (hook 20) | **PASS** — RAM test of the exact image, then flashed 2026-12-06: Screenshot in the picker and the button row, BMPs of live view, menus, the Super Control Panel and the colour wheel with its ring |
| L6i | focus distance bar with depth of field (hook 21) | **PASS** — RAM tests of each build (14 in all, the last of this exact image), then flashed 2026-12-08: bar, labels and depth of field on the LCD and in the EVF, following focus, zoom and aperture |
| L6i1 | distance bar labels 0.5 1 2.5 5 10 30 and ∞ over "m" (same code and scale; data in two more help texts) | **PASS** — RAM test 15 of the exact image, then flashed 2026-12-09: labels evenly spaced, the unit under ∞, clear of the EVF icons |
| L6j | white balance unlocked in Color Creator: three setting-restriction records, data only (no code) | **PASS** — emulator (the camera's own rule engine, stock vs patched), RAM test of the sector, then flashed 2026-12-12: WB presets, A-B / G-M fine-tune and the chosen WB in photos, in Color Creator with looks |
| L6k | UP on the Picture Mode bar opens the Color Creator wheel; the label shows the UP icon (hooks 22, 23) | **PASS** — om-emu, RAM test of the four sectors, then flashed 2026-12-13: UP on Color Creator opens the wheel, both dials work, the label shows the look name with ▲ |
| L6l | the UP hint as the firmware's yellow-green ▲ above the highlighted Color Creator icon (hooks 24, 25; hook 22 removed) | **PASS** — om-emu, RAM test of the seven sectors, then flashed 2026-12-13: the arrow shows above Color Creator only, UP opens the wheel |
| L6m | MENU on the wheel keeps Color Creator (stock skip branch, 2 B); the wheel label keeps "Quit [MENU]" before the look name (hook 26) | **PASS** — om-emu, RAM test of the four sectors, then flashed 2026-12-13: label "Quit [MENU] 01: Velvia"; MENU keeps Color Creator, or returns to the earlier mode after Fn2 |
| L6n | WB unlocked in RAW Data Edit's Color Creator (two rule records, 2 B); then the distance bar hidden with a manual lens (lens-connection gate) and its transparent placeholder (no "P" flash) | **PASS** — om-emu (real engine on the images and the booted firmware), RAM test of the sector, then flashed 2026-12-13: WB changed on a RAW saved a new JPEG with that WB. Gate and placeholder: verify_hud_dof 18/18, om-emu lens picker on the booted firmware, RAM tests of the bar's sectors, then flashed 2026-12-16 (update `8920666cdbf98f5e…`): bar hidden with a manual lens, back with an electronic one, no "P" |
| L6o | the feature block in the flash tail, with its loader; the distance bar moved into it; Preset MF, a sixth AF mode with its own setting screen | **PASS** — om-emu (good, missing and damaged block), RAM tests of Preset MF's parts and two of the whole block, then flashed 2026-12-19 (update `6fbd1fcca12d4446…`): normal start, the bar in live view straight after power-on, P-MF holds the lens, the saved distance comes back after power-off and on |
| L6p | Preset MF follows the Fn lever: `premf_on` tests 536, the AF mode in use; 2 B in the block and its CRC | **PASS** — om-emu (`premf/levertest.mjs` 7/7), all pre-flash checks, then flashed 2026-12-19 (update `8172fb672ee738dc…`): the lever switches between P-MF and S-AF |
| L6q | P-MF in both Fn lever positions, each with its own distance; no touch focusing in P-MF | **PASS** — om-emu (`premf/levertest.mjs` 21/21, `premf/touchtest.mjs` 8/8), all pre-flash checks, then flashed 2026-12-19 (update `38a8d38b333147f0…`): both distances, power-off and on, taps, half-press |
| L6r | the touch shutter doesn't refocus in P-MF: `premf_lock` treats it as the shutter button; only the block changes | **PASS** — om-emu (`premf/touchshoottest.mjs` 16/16, `touchtest.mjs` 8/8, `levertest.mjs` 21/21), all pre-flash checks, then flashed 2026-12-19 (update `fdf8477edce68792…`) |
| L6s | lens safeguards in P-MF: one lens command at a time, none to a lens that isn't ready, none after eight drop-outs; only the block changes. Pre-release 1.1.2-alpha.1 | **PASS** — om-emu (`premf/lensdroptest.mjs` 17/17, `levertest.mjs` 21/21, touch tests), all pre-flash checks, then flashed 2026-12-20 (update `81dbc2eef7916ba2…`); back to L6n and forward again too. No lens that collapses by hand was tried |
| L6t | P-MF moves every lens to a motor position from its own table instead of a distance; a second heap block | flashed 2026-12-20 (update `b4db369b483a0a4f…`): works; the distance was off, see L6v |
| L6u | a half-press on the Preset MF screen takes infinity | flashed 2026-12-20 (update `2c3564717ec0631b…`) |
| L6v | the marks on the Preset MF screen follow the lens | flashed 2026-12-20 (update `e9fc2a8028d51623…`): with a 20mm, live view showed 4.75 m for 10 m |
| L6w | the distance command again for every lens but the Panasonic 12-32mm and lenses that don't answer it. Pre-release 1.1.2-alpha.2 | **PASS** — om-emu (`premf/postest.mjs` 38/38, `followtest`, `taketest`, `lensdroptest`, `levertest`, touch tests), all pre-flash checks, then flashed 2026-12-20 (update `6504213db2dba30a…`): the distances match every time with a 20mm, the 14-42mm works. No 12-32mm was tried |
| L6y | P-MF in the menu's AF Mode list. Pre-release 1.1.2-alpha.3 | **PASS** — om-emu (the 7 P-MF tests, the menu), all pre-flash checks, then flashed 2026-12-22 (update `1d80140a4090db06…`) |
| L6z | a lens moved by position is moved again when the distance it reports is more than 1/16 off the one set; only the block changes. Release 1.1.2 | **PASS** — om-emu (`premf/fixtest.mjs`, the 7 P-MF tests), all pre-flash checks, then flashed 2026-12-22 (update `466162bf6e831212…`): every lens tried works. No 12-32mm was tried |
| L7a | the Custom Features menu tab: Distance Bar, Stacking Any Lens and Unlock Movie Time Limit rows, Looks Pack and Firmware status rows, our own tab icon ([`notes/49`](../notes/49-custom-features-menu.md)). Pre-release 1.2.0-alpha.1 | **PASS** — om-emu (`fixtest`, the 7 P-MF tests, `followtest` with the bar off, the menu), all pre-flash checks, then flashed 2026-12-22 (update `c129a55c61db1124…`): every row works and is kept after power-off |
| L7b | the look info panel: INFO on the Color Creator wheel shows the selected look's settings ([`notes/51`](../notes/51-look-info-panel.md)); the tab icon redrawn; only the block changes. Pre-release 1.2.0-alpha.2 | **PASS** — om-emu (`lookinfocheck`, 3 P-MF tests), all pre-flash checks, then flashed twice on 2026-12-23 (update `5642d1a481b33adf…`): panel right for colour looks and B&W stocks |
| L10a | every setting of a look can be changed on the panel ([`notes/52`](../notes/52-grain-list.md), [`53`](../notes/53-tone-editing.md), [`55`](../notes/55-all-settings-editing.md)); a grey wheel on a look ([`notes/54`](../notes/54-wheel-drawing.md)); the second block. Its parts were flashed first as L8a, L8b (grain), L9c (tones, dial names) and L9d (wheel). Pre-release 1.2.0-alpha.3 | **PASS** — om-emu (six panel tests, three P-MF tests), all pre-flash checks, then flashed 2026-12-23 (update `4f317dd6fcc56c69…`): live view follows every setting, glow and saturation changes in photos, gone after a power cycle, menu and P-MF as before. Panasonic 20mm |
| L10b | L10a with the version number 1.2.0; only the first block and the calls into it change | **PASS** — om-emu (six panel tests, nine P-MF tests), all pre-flash checks, then flashed 2026-12-26 (update `8d45bb38ff5c6494…`): the menu shows 1.2.0; the user's checks of looks, editing, P-MF, settings after a power cycle and a movie all went well. Panasonic 20mm |
| L11b | extra look packs on the rear dial, with a menu page ([`notes/56`](../notes/56-look-packs.md)). Flashed first as L11a, without the page. Pre-release 1.3.0-alpha.2 | **PASS** — om-emu (18 tests), all pre-flash checks, then flashed 2026-12-26 (update `e45cf198a6ab9291…`): each position's photo has its own pack's look, a movie, the page's status texts, P-MF. Panasonic 20mm |
| L14e | the [list of looks, My Looks and Film](#list-of-looks-my-looks-and-film-l14e). Flashed in parts first, 2026-12-26 and 27: L12b, L12c (list), L13a to L13c (saving), L14b, L14d (Film, slots). Only the version text differs from L14d. Pre-release 1.3.0-alpha.3 | **PASS** — om-emu (24 tests), all pre-flash checks; flashed 2026-12-27 (Panasonic 20 mm): **PASS**: Film icon on live view and in the bar, the Extra Look Packs page, a B&W look saved (Acros v2, both files valid) and a pure grey photo with its name |
| L15f | version 1.3.0: L14e, plus in P-MF the lens keeps its distance during aperture preview ([`notes/45`](../notes/45-preset-mf-backport.md) §46 to §48) and My Looks takes unchanged looks ([`notes/58`](../notes/58-my-looks.md)). The preview fix was flashed first, as L15a to L15c, 2026-12-28 (Panasonic 20 mm): L15c **PASS**. Against L15d: the version text, and long names keep their number | om-emu and all pre-flash checks: **PASS**; flashed 2026-12-29 (Panasonic 20 mm): **PASS**: unchanged looks saved under their own names, Kodachrome64 changed and saved as Kodachro64v2, both files valid, Preset MF with aperture preview, photos |
| L16g | version 1.4.0-alpha.1: L15f plus [Reduce AF Hunting](#reduce-af-hunting-l16g) ([`notes/61`](../notes/61-saf-quick-press-20mm.md)). Parts flashed first as L16a, 2026-12-29 | om-emu and all pre-flash checks: **PASS**; flashed 2026-12-29 (Panasonic 20 mm): less hunting by feel; 3 of 26 photos out of focus, cause open. Pre-release |
| L17b | L17a (1.4.0-alpha.2: Film's icon in the Fn2 bar) plus [Hide Info on Half-Press](#hide-info-on-half-press-l17b); Looks Pack moved to the page Extra Look Packs. Test build, version text `1.4.0-half1` | om-emu and all pre-flash checks: **PASS**; flashed 2026-12-31 on an E-M5 Mark II (test build): seems to work; which steps were tried is not recorded. The setting itself was tested on the camera on 1.3.0 (L15g, 2026-12-29) |
| L17c | L17b, with the distance bar hidden on a half-press in every focus mode, MF and Preset MF too. Test build, version text `1.4.0-half2` | om-emu and all pre-flash checks: **PASS**; not flashed yet |
| L17d | L17c as version 1.4.0-alpha.3 (the version text only) | flashed 2027-01-01: generally ok; the distance bar doesn't follow INFO |
| L17e | the distance bar on INFO's standard screen only, no longer over Image Only, the histogram or the level gauge ([`notes/29`](../notes/29-hud-focus-dof.md)). Still 1.4.0-alpha.3 | flashed 2027-01-01: **works** |
| L17f | Hide Info on Half-Press affects Image Only alone; the other INFO screens stay stock. Still 1.4.0-alpha.3 | om-emu and all pre-flash checks: **PASS**; flashed 2027-01-01 on an E-M5 Mark II: works (lens not recorded) |
| L17g | Hide Info on Half-Press has three choices: Off, In Image Only (as L17f) and In All Screens (as L17e). Pre-release 1.4.0-alpha.3 | om-emu and all pre-flash checks: **PASS**; flashed 2027-01-02 on an E-M5 Mark II (Panasonic 20 mm): In All Screens works with the histogram and the level gauge, Image Only is clean, a dial shows the exposure, the choice is kept after a power cycle: **PASS** |
| L7 | plugin layer | replaced by L6o's feature block |

The SDRAM pool hook is gated: stock picks the pool at power-on, before `LOOKS.BIN` loads. Since L6e the first half-press in Color Creator makes the same call stock makes on a Picture Mode change, so grain / bloom get their 196 MB pool with no extra step (notes/24). Powering on in another mode and switching to Color Creator later uses the stock switch. Stock firmware is backed up locally under `firmware/STOCK_EM5II_4.1_DO_NOT_DELETE/` (gitignored).

### Other Planned Work
- **Upstream Control Panel support: done.** [`cakelesscoder/caduceus-ep7#74`](https://github.com/cakelesscoder/caduceus-ep7/pull/74) was merged 2026-12-11: the shared Caduceus Control Panel lists **Olympus OM-D E-M5 Mark II** and exports `E118MOD/LOOKS.BIN`, and upstream `docs/BODIES.md` lists the port (its row still describes build L6f).
- **Drop PEN-F binary build dependency:** Replace the build-time relocated PEN-F 3.1 12-sector table builder (`sec0`) with a clean-room MN103 routine so local builds only require E-M5 II `4.1` stock firmware.
- **Live-view HUD** (from [atx/fenykl](https://github.com/atx/fenykl), [`notes/25`](../notes/25-backport-candidates.md) §G, §I): readouts on the live-view info screen:
  - **Focus distance** and **depth of field:** done, as the distance bar (L6i, hook 21);
  - **Battery %** (pack voltage at `0xa1bf841c`, A/D channel 4; the camera's own cut-off threshold, the third byte of its level tables at `0x60115194`, gives 0 %; the range above it still to be measured);
  - **Focus meter** (AF contrast evaluation; source not yet traced).

  The values are all found on 4.1; a zero-flash `memdump` check confirms them. Showing them live is the hard part: the live-view info draws image widgets, so a readout needs an image record, the stock font renderer and a periodic driver. Next step: the GUI event probe (built, not yet run) hooks the event filter at `0x60bb43dc` to see whether live view sends a steady event to drive the redraw. Cheaper interim routes: the readout in a label the GUI already redraws (our `GetString` hook, e.g. the SCP's Picture Mode label), or in the EXIF and playback INFO.
- **Custom-menu tab: done** as the [Custom Features](#custom-features-menu-tab-l7a) tab (L7a), with the pack's name and the firmware version.
- **Saving changed looks: done** as [My Looks](#list-of-looks-my-looks-and-film-l14e) (L14e; [issue 7](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/7)).
- **Extra look packs: done** as [L11b](#extra-look-packs-l11b), as slots of the list since L14e, where their looks can be changed too ([issue 5](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/5)).
- **The original E-M5** ([issue 9](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/9)): not on the roadmap. What was found, and a one-look trial in an emulator: [`notes/60`](../notes/60-em5-mark-i.md).
- **Changing a look during a movie** is not checked: whether a movie reads the changed settings while it records is not known.
- **Boot-region / inter-section free space: closed (2026-12-10).** The 0xFF runs in the boot-loaded head (incl. fenykl's 18,240 B at `0x6005b8c0`) are addressed by the firmware (runtime buffers), and the gaps between sections never load: the updater writes them to flash, but the copy hardware applies its own per-section limits and nothing in block 0 controls them (flash test C1, [`notes/34`](../notes/34-empty-space-load-test-plan.md) §11–12). More space comes from the feature block, which a loader reads from the flash tail.
- **Wi-Fi upload with a send button** (idea from a photojournalist on Reddit; [`notes/25`](../notes/25-backport-candidates.md) §J): join a phone hotspot or press network as a client and send pictures to a small receiver on a laptop or phone, so two bodies can share one network. The Wi-Fi chip is a Broadcom **BCM43362** (2.4 GHz only, 802.11b/g/n, one antenna); its firmware is built with `apsta` (client mode as well as access point) and `idsup` (WPA2 handled in the chip). The camera has the matching pieces: `wlanapi_connect_infrastructure`, a DHCP client and an HTTP client. Missing: the upload itself (no FTP protocol code; an HTTP POST fits what exists) and a Button Function for "send", set up like Screenshot. First step: a RAM-only test that joins a hotspot (network name and password from a card file) and reports its address.
- **Feature code outside the firmware: done** as the [feature block](#the-feature-block-l6o) (L6o), in flash instead of a `PLUGIN.BIN` on the card. The screenshot code (≈ 4.5 KB over eight help texts) moves into it when it is next changed, and possibly the look builder later ([`notes/31`](../notes/31-plugin-roadmap.md)). Room left (L15f, at run time): 36 B in the first block, 32 B in the second; the next larger feature needs more heap (free slots: [the feature block](#the-feature-block-l6o)).

---

## 5. Repository Layout

- **`cc_profiles/`** ([README](../cc_profiles/README.md), which lists every file) — the firmware source, its build and checks: the look engine (`cc_stub.s`), the steps on top of it, the feature block (`ext/`), Preset MF ([`premf/`](../cc_profiles/premf/README.md)), the flash ladder, the emulator checks and the camera test tools.
- **`em5ii_patch.py`, `patch/`, `Build update (*)`** — the user patcher, the recipes of the flashed steps since L6f (it uses the one named at its top), and double-click launchers.
- **`web/`** — the [online builder](https://yogihybo.github.io/Olympus-EM5ii-Firmware/): `builder.mjs` does what `em5ii_patch.py` does, in the browser; `test_builder.mjs` checks it against the recipe. `tools/make_site.py` puts the page together with the current recipe; the result is published from the `gh-pages` branch.
- **`docs/`** — this reference.
- **`plugin/`** ([README](../plugin/README.md)) — the test plugin that `build.sh` uses to check the parked plugin layer.
- **`tools/`** — `download_fw.py` (with `om_firmware_catalog.py`); reverse-engineering helpers (`mn103_calls.py`, `xref_strings.py`, `find_caves.py`, `panel10_children.py`, `gui_sheets.py`); our own artwork (`make_cf_icon.py`, `make_hud_bar_data.py`, `make_hud_bin.py`); and `om-emu-winpath.mjs` (om-emu on Windows).
- **`encode/`** ([README](../encode/README.md)) — OE firmware container round-trip encoder (requires explicit `--i-understand-brick-risk` to emit any update file).
- **`notes/`** — Reverse-engineering notes, independent audit ([`notes/18-independent-review.md`](../notes/18-independent-review.md)), live hardware verification results ([`notes/19-caduceus-on-device-verification.md`](../notes/19-caduceus-on-device-verification.md)), upstream Control Panel PR blueprint ([`notes/20-upstream-caduceus-pr.md`](../notes/20-upstream-caduceus-pr.md)), the SD plugin layer ([`notes/22-sd-patch-loader.md`](../notes/22-sd-patch-loader.md)), and the flash ladder with its camera log, boot load order and freed code space ([`notes/23-flash-ladder.md`](../notes/23-flash-ladder.md)), back-port candidates and the screenshot capture ([`notes/25-backport-candidates.md`](../notes/25-backport-candidates.md)), the Button Function screenshot research ([`notes/27-button-function-screenshot.md`](../notes/27-button-function-screenshot.md)), and the list of reclaimable code caves ([`notes/28-code-caves.md`](../notes/28-code-caves.md), from `tools/find_caves.py`), the focus distance bar ([`notes/29-hud-focus-dof.md`](../notes/29-hud-focus-dof.md)), the plugin roadmap ([`notes/31-plugin-roadmap.md`](../notes/31-plugin-roadmap.md)), and the GUI reference: screen, panels, widget classes and the image catalogue ([`notes/30-gui-elements.md`](../notes/30-gui-elements.md); image sheets are generated locally by `tools/gui_sheets.py`, never committed). Since then: Preset MF ([45](../notes/45-preset-mf-backport.md)), the block's loader and the second block ([46](../notes/46-flash-ext-loader.md)), stacking and the recording limits ([47](../notes/47-stacking-any-lens-and-recording-limit.md)), Custom Features ([49](../notes/49-custom-features-menu.md)), the bootloader ([50](../notes/50-bootloader-load-addresses.md)), and the look info panel, its editors and the grey wheel ([51](../notes/51-look-info-panel.md) to [55](../notes/55-all-settings-editing.md)).
- **`archive/legacy-plugin-master` branch** — the earlier runtime-patching prototype (`stub/`, `emulate/`, the colour `plugin/`, `build_all.sh`).
- **`archive/sd-patch-loader` branch** — where the flash ladder was developed; identical to `main` at the merge (2026-12-05).
- **`archive/wb-colorcreator-unlock` branch** — where L6j (white balance in Color Creator) was found, RAM-tested and flashed; identical to `main` at the merge (2026-12-12).
