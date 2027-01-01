# Custom firmware for the Olympus OM-D E-M5 Mark II

With support for Caduceus film looks that you can change on the camera, plus Preset MF, a focus distance bar and more.

**The film looks are [Caduceus](https://github.com/cakelesscoder/caduceus-ep7), cakelesscoder's open firmware mod for the Olympus
PEN E-P7, ported to the OM-D E-M5 Mark II (firmware 4.1).** The camera reads the same Caduceus look packs as the
E-P7, selects them from a list on the screen, and renders them with its own image processor, straight into the
JPEG.

It is a small patch to firmware 4.1 that you build [in your browser](https://yogihybo.github.io/Olympus-EM5ii-Firmware/) from the official Olympus files, flash
from an SD card, and can remove at any time. Looks are files on the card that you make and share in your browser
with the [Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/).

<p align="center">
  <img src="docs/img/features.webp" width="480"
       alt="Screens of the E-M5 Mark II, one after the other. New in 1.3: live view with the Film icon, Film in the Picture Mode bar, the list of looks, a look's settings, one of them being changed, the changed look saved in My Looks, looks saved there as they are, and the Extra Look Packs page. From earlier versions: the look's name in the Super Control Panel and in playback, Preset MF in the AF Mode bar and its distance screen, the focus distance bar in live view, and the Custom Features menu">
  <br>
  <sub>Screenshots from the camera.</sub>
</p>

> [!WARNING]
> **Modified camera firmware. Use at your own risk.** Every build was flashed and tested on a real E-M5 Mark II,
> and you can always flash back to stock, but flashing modified firmware can still fail. Provided "as is", without
> warranty (see [LICENSE](LICENSE), sections 7–8). Not affiliated with OM Digital Solutions.

---

## What's new

**Experimental: [1.4.0-alpha.3](https://github.com/yogihybo/Olympus-EM5ii-Firmware/releases/tag/v1.4.0-alpha.3) (2 January 2027)**, a test version
- **Hide Info on Half-Press:** a clear view for composing while you half-press the shutter, on the *Image Only* screen or on every INFO screen. By [LocalToasty](https://github.com/LocalToasty). Off by default ([how to use it](#hide-info-on-half-press)).
- **Reduce AF Hunting** (since 1.4.0-alpha.1): less hunting in S-AF with the Panasonic 20mm f/1.7. Off by default. What it does and what still goes wrong are on [the page for 1.4.0-alpha.1](https://github.com/yogihybo/Olympus-EM5ii-Firmware/releases/tag/v1.4.0-alpha.1).
- **Fixed:** the distance bar follows INFO now. It shows on the standard screen only, no longer over Image Only, the histogram or the level gauge.

The online builder makes 1.3.0. For the test version, see [Build the update](#2-build-the-update).

**Version 1.3 (29 December 2026): a major overhaul of how you choose, change and keep looks**
- **A list of looks instead of the colour wheel:** every look by name over live view, with its settings beside it ([how to use it](#looks)).
- **My Looks:** save the looks you like in a slot of your own, as they are or with your changes. They're still there after you turn the camera off ([how](#my-looks)).
- **Film, a picture mode of its own:** it takes Color Creator's place, with its own icon, while looks are loaded.
- **Slots:** B&W, your looks, up to two [extra look packs](#extra-look-packs) and My Looks, one click of the front dial apart. All 32 looks of a pack can be used.
- **Fixed:** aperture preview no longer moves the lens off your distance in Preset MF.

**Version 1.2 (26 December 2026)**
- **See what's in a look:** press **INFO** on the Color Creator wheel for a panel with the selected look's colours, grain, tones and tints
  ([how to use it](#looks)). It follows the dial, so you can compare looks.
- **Change a look on the camera:** every setting on that panel can be changed with the arrow buttons: saturation, grain, glow, white balance shift,
  highlights, midtones, shadows, tints and the B&W filter ([how to use it](#change-a-look-on-the-camera)). Changes last until you turn the camera off.
- **Custom Features:** a new tab at the end of the menu, with this firmware's own settings ([how to use it](#custom-features)).
  Turn the distance bar off, let any lens with Focus BKT do focus stacking, and record movies past 29 minutes. It also shows how many looks are loaded and which version you have.
- **Grey wheel on a look:** the Color Creator wheel loses its colours, which only mean something in stock Color Creator (slot 0).
- **Build it in your browser:** the new [online builder](https://yogihybo.github.io/Olympus-EM5ii-Firmware/) makes the update without installing anything ([how](#install)).

**Version 1.1.2 (22 December 2026)**: Preset MF fixes, mainly for the Panasonic 12-32mm
- **Panasonic 12-32mm works in P-MF.** In 1.1.1 the lens didn't move, the camera could become slow, and AF-ON could stop working. P-MF now moves it
  the way autofocus does, because this lens ignores the camera's "go to this distance" command.
- **A second focus move when the lens lands off.** At the wide end the 12-32mm was reported to land about 1.5 times too far (10 m showed about 15 m).
  P-MF now checks where the lens says it landed and, if that is noticeably off, moves it again. A user confirmed that this works on the 12-32mm.
- **Safer with any lens:** P-MF waits for a collapsible lens to extend, never sends a command to a lens that hasn't answered the last one,
  and stops after a lens has dropped out eight times (switch to S-AF and back to restart it).
- The menu's AF Mode list (Custom Menu A) shows P-MF instead of a blank row, and a half-press on the Preset MF screen can set ∞.

**Version 1.1.1 (19 December 2026)**
- **Fixed:** if your Fn lever switches AF modes, the camera no longer gets stuck in P-MF. Each lever position has its own AF mode again.
- **P-MF in both lever positions**, each with its own saved distance: flick the lever to move the lens from one to the other.
- The touch screen and touch shutter no longer refocus in P-MF.

**Version 1.1 (19 December 2026)**
- **Preset MF (P-MF):** a new AF mode that keeps the lens at a distance you saved ([how to use it](#preset-mf)).
- The focus distance bar is there straight after power-on, with or without looks on the card.

Already have an older version? Build the update again with the [online builder](https://yogihybo.github.io/Olympus-EM5ii-Firmware/), then repeat [steps 4 and 5](#4-copy-to-the-sd-card).
All versions are in the [changelog](CHANGELOG.md).

## What you get

- **A complete package, tested on a real camera:** everything on this page was flashed onto an E-M5 Mark II and
  checked in use: looks, grain, bloom and halation, the B&W stocks, on-screen names, EXIF, the distance bar, Preset MF, and the
  way back to stock. Each feature was added and camera-tested on its own before the next was added. The builder only
  produces that exact tested firmware, byte for byte.

  <p align="center">
    <img src="docs/img/firmware_body_cc.webp" width="480"
         alt="E-M5 Mark II Setup menu Firmware screen showing Body 4.1 CC and Lens 1.1">
    <br>
    <sub>On the camera itself: <em>Setup › Firmware</em> reads <b>Body 4.1 CC</b>, confirming this firmware is installed and running.</sub>
  </p>
- **A list of looks, right on the camera:** every look by name over live view. The rear dial picks the look, and the front dial switches between slots: B&W, your
  looks, up to two [extra look packs](#extra-look-packs) and [My Looks](#my-looks) ([how to use it](#looks)).

  <p align="center">
    <img src="docs/img/looks_list.webp" width="480"
         alt="The list of looks over live view: Slot 1 with 01 Velvia selected, then Astia, Cl. Chrome, Classic Neg and more">
    <br>
    <sub>Looks are chosen from a list, over a live preview.</sub>
  </p>
- **Film, a picture mode of its own:** the looks sit in the Picture Mode bar as Film, with their own icon. It takes the place of Color Creator while looks are loaded, and every
  other mode is left alone ([why](docs/TECHNICAL.md#why-color-creator-is-the-look-selector)).
- **See and change what's in a look:** **INFO** shows the selected look's settings beside the list: saturation overall and for
  12 colours, grain, glow, white balance shift, highlights, midtones, shadows and tints. The B&W stocks show their colour filter too. Each of them can be
  changed with the arrow buttons ([how](#change-a-look-on-the-camera)).

  <p align="center">
    <img src="docs/img/looks_list_info.webp" width="480"
         alt="Slot 2 with P1 Astia selected and its settings beside the list">
    <br>
    <sub>A look's settings beside the list. Yellow values are the ones the look changes.</sub>
  </p>
- **My Looks:** save up to 32 favourites on the camera, with or without changes. They are kept on the card, and the original looks are never written to ([how](#my-looks)).
- **Up to 32 film looks in a pack:** Velvia, Astia, Classic Chrome, Classic Neg, Portra 400, CineStill 800, Polaroid and more, from Caduceus Standard or made by you.
- **10 B&W film stocks**, in a slot of their own: Acros, Tri-X 400, HP5 Plus, Pan F 50, T-Max 100, SFX 200, Delta 3200, Red Contrast, Sepia Print and Cyanotype.
- **Real in-camera rendering:** per-colour hue/saturation/lightness, white balance shift, colour matrix, tone curve,
  split toning, film grain, bloom, halation and clarity, all done by the camera's own image processor in the JPEG.

  <p align="center">
    <img src="docs/img/look_name_playback.webp" width="480"
         alt="E-M5 Mark II playback INFO screen: a finished JPEG with RGB histograms and full shooting data, the look recorded as Velvia next to the ISO, white balance and file number">
    <br>
    <sub>A finished JPEG on the playback INFO screen with its RGB histograms — rendered in-camera, with the look (Velvia) recorded alongside it.</sub>
  </p>
- **A PEN-F colour engine back-ported to the E-M5 Mark II:** the PEN-F's Color Profile Control sets saturation
  separately for 12 colour ranges. The E-M5 Mark II has the same colour hardware, but Olympus left out the code
  that builds those per-colour settings. This firmware adds it back: the PEN-F 3.1 colour-table builder (504 bytes)
  and its saturation gain table (40 bytes), copied from the official PEN-F firmware on your own computer when you
  build the update. Each look uses it for its per-colour saturation, and Caduceus's per-colour hue and lightness are
  applied on top. It runs inside the looks; there is no separate PEN-F menu. This is why the install needs the
  PEN-F firmware file too.
- **Look names on screen and in the photo:** the list shows "01: Velvia"; the Super Control Panel and
  the Picture Mode menu show the look; JPEGs record it in EXIF, and the playback INFO screen shows each photo's own
  look.

  <p align="center">
    <img src="docs/img/look_name_super_control_panel.webp" width="480"
         alt="E-M5 Mark II Super Control Panel with the Picture Mode slot reading Velvia above the colour, white-balance, drive and metering settings">
    <br>
    <sub>The chosen look named in the Super Control Panel.</sub>
  </p>
- **Screenshot button:** set any button to **Screenshot** (*Custom Menu B › Button Function*) and a press saves
  what is on the screen as `SHOT0000.BMP`, `SHOT0001.BMP` … in the top folder of the card, in about a second: live view
  with the shooting info, menus, the list of looks and playback, exactly as shown (720 × 480).

  <p align="center">
    <img src="docs/img/screenshot_button.webp" width="480"
         alt="E-M5 Mark II Button Function menu with Screenshot highlighted and the caption Save image of current screen">
    <br>
    <sub>Assigning a button to <b>Screenshot</b> in Button Function — this screen was itself captured with it.</sub>
  </p>
- **Focus distance bar with depth of field:** live view shows a distance scale from 0.5 m to ∞ above the exposure
  readouts, with a white mark at the focus distance and a blue span for the depth of field, which follows the focus
  ring, the zoom and the aperture. It uses the camera's own digits and is there straight after power-on, on the
  LCD and in the viewfinder, with or without looks on the card. It stays hidden with a manual lens that reports no focus data.

  <p align="center">
    <img src="docs/img/distance_bar.webp" width="480"
         alt="E-M5 Mark II live view at f/4.5 in manual focus: the distance scale 0.5, 1, 2.5, 5, 10, 30 and infinity with m under it, above the shutter speed and aperture; the focus box at 2.5 m inside a blue depth-of-field span from about 1.6 to 4.2 m">
  </p>
- **Preset MF (P-MF), a fixed focus distance for street shooting:** an extra AF mode that puts the lens at a distance you
  saved and keeps it there, like Preset MF on newer OM bodies. A half-press doesn't refocus, so the shutter doesn't wait for
  autofocus, and the focus ring is inactive, so it can't be knocked. Set the distance on its own screen, with the dial or by
  autofocusing on something; it is remembered when the camera is off
  ([how to use it](#preset-mf), [how it works](docs/TECHNICAL.md#preset-mf-p-mf-l6o)).

  <p align="center">
    <img src="docs/img/preset_mf_screen.webp" width="480"
         alt="E-M5 Mark II Preset MF screen over live view: the distance scale from 0.5 to 30 m and infinity with a yellow mark at 5 m inside the blue depth-of-field span, and a row of hints: Exit MENU, dial Distance, shutter Lens, Set OK">
    <br>
    <sub>The Preset MF screen: the yellow mark is the distance being set, here 5 m.</sub>
  </p>
- **White balance works with looks:** stock E-M5 Mark II firmware forces Color Creator to Auto white
  balance (the mode the looks are built on) and locks the WB setting and its A-B / G-M fine-tune, because stock Color Creator tints the picture by
  shifting the white balance. The looks don't use that tint, so this firmware lifts the lock: set any white
  balance and fine-tune it as in other modes, and the look renders over it. Your setting is kept when you switch
  in and out of Film. **RAW Data Edit** in playback had the same lock on its Color Creator settings; that
  is lifted too, so you can re-develop a RAW with a look and a different white balance
  ([how](docs/TECHNICAL.md#white-balance-in-color-creator-l6j-l6n)).
- **UP opens the list from the Super Control Panel:** in the Picture Mode bar, press **UP** on Film to go straight to the list; a yellow-green ▲ above its icon is the
  reminder ([how](docs/TECHNICAL.md#up-opens-the-color-creator-wheel-l6k)). So `Fn2` is free for something else if you like.

  <p align="center">
    <img src="docs/img/film_mode.webp" width="480"
         alt="Picture Mode bar with a green film cassette icon named Velvia between Underwater and Art 1, and an arrow above it">
    <br>
    <sub>Film in the Picture Mode bar, with the ▲ above it: press UP to open the list.</sub>
  </p>
- **Custom Features:** a sixth menu tab, after Setup, with this firmware's settings: the distance bar,
  focus stacking with any lens, movies past 29 minutes, less AF hunting, extra look packs and a clean view on a half-press. It also shows the firmware version
  ([how to use it](#custom-features)).

  <p align="center">
    <img src="docs/img/custom_features_menu.webp" width="480"
         alt="E-M5 Mark II menu with a sixth tab, an SD card with a lightning bolt, after Setup: Custom Features, with Distance Bar On, Stacking, Any Lens Off, Unlock Movie Time Limit Off, Reduce AF Hunting Off, Extra Look Packs Off, Hide Info on Half-Press In All Screens and Firmware 1.4.0-alpha.3">
    <br>
    <sub>The Custom Features tab, last in the menu, in the emulator with the test version 1.4.0-alpha.3.</sub>
  </p>
- **Nothing else changes:** all stock Picture Modes, Art Filters and AF modes are untouched, and with Custom Features at their
  defaults the camera behaves as before. *Setup › Firmware* shows **Body 4.1 CC** so you can tell the camera runs this firmware.

## Install

You need: an E-M5 Mark II on firmware **4.1** (check *Setup › Firmware*), a **fully charged battery**, an SD card,
and a computer with an up-to-date browser.

### 1. Download the two official firmware files

This project can't share Olympus firmware, so you download the official update files yourself:

| File | What it is | SHA-256 |
|---|---|---|
| `OLY_E_118_4100_0000_0000.BIN` | E-M5 Mark II firmware 4.1 (the one being patched) | `c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0` |
| `OLY_E_122_3101_0000_0000.BIN` | PEN-F firmware 3.1 (544 bytes of its colour code are reused) | `77398610b379f80238117f31a6d5bbf65d608b49ec563666c64d84367e969f2c` |

The builder checks both files and refuses anything that isn't the exact official file.

### 2. Build the update

> **For the test version 1.4.0-alpha.3, build on your computer with Python** (below), using the *Source code (zip)* from its [release page](https://github.com/yogihybo/Olympus-EM5ii-Firmware/releases/tag/v1.4.0-alpha.3). The online builder makes 1.3.0.

Open the **[online builder](https://yogihybo.github.io/Olympus-EM5ii-Firmware/)**, choose both files (and your `LOOKS.BIN`, if you have it already) and press
**Build and download**. Everything happens in your browser: your files are not uploaded.

You get a zip file. Unzip it:

```
SD card/DCOLYMP/E1184100.BIN   the patched firmware update          → copy to the SD card
SD card/E118MOD/LOOKS.BIN      your looks (if you added LOOKS.BIN)  → copy to the SD card
restore/E1184100.BIN           the original stock firmware          → keep it on your computer
```

The builder only finishes if the result is byte-for-byte the build that was tested on the camera.

<details>
<summary><b>Or build it on your computer, with Python</b></summary>

This needs [Python 3.10 or newer](https://www.python.org/downloads/) (Windows, macOS or Linux) and makes exactly the same files.

1. Open the [latest release](https://github.com/yogihybo/Olympus-EM5ii-Firmware/releases/latest), download **Source code (zip)** under *Assets*, and unzip it.
   Don't use **Code › Download ZIP** or a clone of a branch: those can hold work in progress.
2. Put the two official files in the unzipped folder, or leave them in your Downloads folder.
3. **Windows:** double-click **`Build update (Windows).bat`**. **macOS:** double-click **`Build update (Mac).command`** (the first time: right-click › **Open**).
   Or in a terminal in that folder: `python3 em5ii_patch.py` (Windows: `py em5ii_patch.py`).

It creates a folder **`E-M5II custom firmware`** with the same folders as the zip.
</details>

### 3. Get your looks

Open the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)**, choose **Olympus OM-D E-M5
Mark II** in its camera chooser, pick or edit your looks and export **`LOOKS.BIN`**. Put it on the card as
**`E118MOD/LOOKS.BIN`**. (Or give `LOOKS.BIN` to the
builder in step 2 and it is put there for you.)

### 4. Copy to the SD card

Copy the **`DCOLYMP`** and **`E118MOD`** folders to the top level of the SD card (next to `DCIM`).
`DCOLYMP` must contain only `E1184100.BIN`. Eject the card properly.

### 5. Flash the camera

1. Card in the camera, **battery fully charged**, camera **off**.
2. **Hold the OK button** and switch the camera **on**. Watch the **orange AF assist light on the front of the
   camera**. Keep holding OK until it is **on solid**: the update has started. Then let go of OK.
3. **Wait about 30 seconds** while the update is written. The orange light on the front stays solid. **While it is solid, do not
   switch the camera off, open the battery door or remove the card.** Interrupting the update could leave the camera unusable.
4. When the **orange light on the front is flashing**, the update is done. Turn the camera **off**.
5. Switch on normally. *Setup › Firmware* shows **Body 4.1 CC**.
6. Delete `DCOLYMP/E1184100.BIN` from the card (keep `E118MOD`: that's where your looks live).

### Back to stock

There are two ways, depending on whether you want stock for a moment or for good:

1. **Turn the looks off (no flashing):** remove `LOOKS.BIN` from the `E118MOD` folder on the card (or use a card
   without it). With no `LOOKS.BIN`, the camera renders exactly as stock. The distance bar, Preset MF,
   Screenshot and the other small changes stay, as they are part of the firmware.
   Put the file back to turn the looks on again. *Setup › Firmware* still shows **Body 4.1 CC**, because the
   modified firmware stays installed.
2. **Remove the firmware (flash back to stock):** copy `restore/E1184100.BIN` to the card as
   `DCOLYMP/E1184100.BIN` (the only file in `DCOLYMP`) and flash it exactly as in step 5. The camera is then
   completely stock 4.1 again and *Setup › Firmware* shows **4.1**. Set any button that uses **Screenshot** to
   another function first: stock firmware shows that button's function as empty and the button does nothing.
   If the AF mode was P-MF, stock firmware uses S-AF.

## Using it

### Looks

1. Switch on and **half-press the shutter once**. That loads the looks from the card (nothing is read before). Color Creator is now called **Film**.
2. Open the list: `Fn2` where it used to open Color Creator, or in the Super Control Panel choose Film under Picture Mode and press **UP** (the ▲ above its icon).
3. The **rear dial**, or **UP / DOWN**, picks the look. The **front dial** picks the slot:

   | Slot | Looks |
   |---|---|
   | Slot B&W | the 10 built-in B&W stocks |
   | Slot 1 | `LOOKS.BIN`, up to 32 looks |
   | Slot 2, Slot 3 | [extra look packs](#extra-look-packs), when they are switched on |
   | My Looks | the looks [you saved on the camera](#my-looks). Always the last |

   A slot without looks isn't in the list.
4. **OK** closes the list and keeps the look. **MENU** closes it and goes back to the picture mode you came from.
5. **INFO** shows or hides the look's settings beside the list.
6. Set **white balance** as usual (Super Control Panel or the WB button), including A-B / G-M fine-tune. On
   stock firmware it is fixed to Auto in Color Creator; here it works as in every other mode.

<p align="center">
  <img src="docs/img/looks_list.webp" width="400"
       alt="The list of looks over live view: Slot 1 with 01 Velvia selected, then Astia, Cl. Chrome, Classic Neg and more; the bottom line reads Quit MENU, rear dial Look, Info INFO">
  <img src="docs/img/film_mode.webp" width="400"
       alt="Picture Mode bar with a green film cassette icon named Velvia between Underwater and Art 1, and an arrow above it">
  <br>
  <sub>The list, and Film in the Picture Mode bar.</sub>
</p>

- **Olympus's own Color Creator isn't available while looks are loaded.** To use it, take `LOOKS.BIN` off the card, or use another card.
- No `LOOKS.BIN` on the card, or a damaged one: no looks, and Color Creator is Olympus's own.
- After you tap the screen to focus, the camera ignores `Fn2` while the green focus frame is showing. Unmodified firmware 4.1 does the same in our
  emulator tests. Opening and closing **MENU** should clear it.
- Grain, bloom and halation need a larger image buffer; the camera switches to it on that first half-press in
  Film. If you power on in another mode, it switches when you change to Film.

### Change a look on the camera

Choose a look in the list and press **INFO** for its settings. Then:

1. **UP / DOWN** choose a row, **RIGHT** opens it.
2. **UP / DOWN** change the value. Glow, WB shift and the tints have a second value: **RIGHT** goes on to it, **LEFT** back.
3. **OK** keeps the change. **LEFT**, **MENU**, **INFO** or a dial put the old value back.

| Row | Values |
|---|---|
| Saturation | all 12 colours up or down together, each stopping at −5 or +5. The number is their average |
| Filter (B&W) | None, Yellow, Green, Red |
| Grain | Default (the look's own), Off, Fine, Film |
| Glow (colour) | Off, Bloom, Halation, Clarity; then strength 1 to 5 |
| WB shift (colour) | A-B, then G-M, −7 to +7 |
| Highlights, Midtones, Shadows | −7 to +7 |
| Highlight tint, Shadow tint | Off or one of 12 colours; then strength −5 to +5 |
| Save to My Looks | saves the look, changed or not, as [your own](#my-looks) |

- **Changes last until you turn the camera off**, and belong to that look only, unless you save them. This works in every slot.
- Live view shows a change at once. Grain and glow only show in the photo.
- A changed value has a `*`, and so does the look's name in the list. While you edit, the look's own value is shown in brackets.
- A grey value with a `*` is waiting: the camera is still working on photos, and uses the change when they are done.
- Don't change a look while recording a movie: that hasn't been checked.

### My Looks

Changed a look and want to keep it, or just want your favourites in one place? Open the look's settings with **INFO**, go down to **Save to My Looks** and press **OK**. The camera goes to the saved look.

- **A look you changed** gets a name of its own, such as *Velvia v2*, and the original goes back to how it was. Names hold 12 characters, so a long one loses a few letters: *Kodachrome64* becomes *Kodachro64v2*.
- **A look you didn't change** keeps its name. If My Looks already has one with that name, it gets a number too.

  <img src="docs/img/my_looks_favourites.webp" width="400"
       alt="My Looks with eight looks, among them Velvia and Kodachrome64 saved as they are, and Kodachro64v2, a changed one, selected with its settings beside the list">

<p align="center">
  <img src="docs/img/looks_save.webp" width="400"
       alt="Slot 2 with P1 Astia changed: its name and Grain Fine have a star, and Save to My Looks is selected with an OK sign">
  <img src="docs/img/my_looks.webp" width="400"
       alt="My Looks with 01 Velvia v2, 02 Velvia v3 and 03 P1 Astia v2, the look just saved, and its settings; the bottom line offers Delete with the bin button">
  <br>
  <sub>A changed look about to be saved, and My Looks right after.</sub>
</p>

- **Change a saved look** and choose **Save**: the camera asks whether to update it or save it as another version.

  <img src="docs/img/my_looks_update.webp" width="400"
       alt="My Looks with a changed look: a box says Mine 1 has changed and offers Update, Save as and Cancel">

- **The bin button** deletes a saved look, after asking.
- My Looks holds up to 32 looks, colour and B&W.
- **They are kept in `E118MOD/MYLOOKS.BIN`**, an ordinary look pack, with a copy in `MYLOOKS.BAK`. `LOOKS.BIN` and the extra packs are only ever read. To start again, delete both files.
- You can open `MYLOOKS.BIN` in the [Control Panel](https://cakelesscoder.github.io/caduceus-ep7/) to rename or fine-tune looks. The Control Panel has no tones or tints for B&W looks, so B&W looks
  lose theirs if you export the file there: keep a copy.

### Extra look packs

Up to two more packs, for softer copies of your looks, a portrait set or a friend's looks.

1. Make each pack in the [Control Panel](https://cakelesscoder.github.io/caduceus-ep7/) and export it as usual. Rename the files to **`LOOKS_2.BIN`** and **`LOOKS_3.BIN`** and put them in
   **`E118MOD`**, next to `LOOKS.BIN`.
2. In the menu, open **Custom Features › Extra Look Packs** and set **Use Slots 2 and 3** to **On**. Leave the menu and half-press the shutter once.
3. In the list, the front dial now goes to Slot 2 and Slot 3 as well.

<p align="center">
  <img src="docs/img/look_packs_menu.webp" width="400"
       alt="Extra Look Packs menu page: Use Slots 2 and 3 On; Slot 1 LOOKS.BIN 32 looks; Slot 2 LOOKS_2.BIN 32 looks; Slot 3 LOOKS_3.BIN 5 looks; My Looks No file">
  <br>
  <sub>The menu page with each file's status. Slot 1, `LOOKS.BIN`, is new after 1.3.0; it says *Not loaded* until the first half-press after power-on.</sub>
</p>

> [!IMPORTANT]
> **Coming from 1.3.0-alpha.2?** The files are named differently now, and there are two instead of six. `LOOKS_M1`, `M2`, `M3`, `P1`, `P2` and `P3` are no longer read: rename the two you want to keep.

- Tip: keep the same looks at the same numbers in each pack, and the front dial compares versions of one look.
- The files are read once after power-on. If you change them, turn the camera off and on.
- The switch only concerns slots 2 and 3. My Looks and B&W are always there.

| Status | Meaning |
|---|---|
| 32 looks | loaded and ready (the number depends on the file) |
| No file | there is no such file on the card |
| Not valid | there is a file, but it is damaged or not a look pack |
| Not loaded | the files haven't been read yet: half-press the shutter once |

### Preset MF

Preset MF works like zone focusing on an old rangefinder: you set the distance first, then shoot without waiting for autofocus. A half-press
still sets the exposure, and you can frame however you like, because the focus doesn't depend on what is under the AF frame.

The distance bar does the job of the depth-of-field scale on an old lens: anything inside the blue span will look sharp. For street shooting, try f/5.6 to f/8
with the distance at 2 to 3 m, and let people walk into the span. At wide apertures and close up the span is very thin, so autofocus is the better choice there.

You need a lens with electronic focus; it works for stills (movie mode has its own AF mode setting).

1. Press **OK** for the Super Control Panel and open **AF Mode**.
2. Move to **P-MF**. To set the distance, press **INFO** while it is highlighted.

   <p align="center">
     <img src="docs/img/preset_mf_super_control_panel.webp" width="360"
          alt="E-M5 Mark II Super Control Panel with the AF Mode cell highlighted and reading P-MF">
     <img src="docs/img/preset_mf_af_mode_bar.webp" width="360"
          alt="E-M5 Mark II AF Mode bar: S-AF, C-AF, MF, S-AF+MF, C-AF+TR and P-MF, with P-MF highlighted and the label Preset MF INFO above it">
     <br>
     <sub>P-MF in the Super Control Panel, and in the AF Mode bar with its INFO reminder.</sub>
   </p>

3. On the Preset MF screen, turn the **main dial** to move the mark along the distance scale (0.25 to 30 m, then ∞), or
   **half-press** to autofocus on a subject and take its distance.
4. **OK** saves the distance; **MENU** leaves without changing it. Until you set one it is ∞.
5. Shoot. The lens stays at that distance, and the distance bar shows what is in focus around it. A smaller aperture gives a wider
   blue span.

- Aperture preview shows the depth of field without moving the lens off your distance.
- To focus normally again, choose another AF mode. Your distance is kept for next time.
- If your Fn lever switches AF modes, each position can have P-MF with its own distance: choose P-MF and set the distance once with the lever up and once
  with it down. Flicking the lever then moves the lens from one distance to the other.
- A tap on the screen moves the AF frame but doesn't focus, and the touch shutter takes the picture at your distance.
- A button set to AF-ON still focuses and moves the lens off your distance. To go back, flick the Fn lever away and back (if yours switches AF modes), or press
  **INFO** on P-MF and then **MENU**.
- If you press the shutter the moment the camera is on, that first press may still autofocus as S-AF.

**Lenses tried with Preset MF**

| Lens | Result |
|---|---|
| Olympus 12-40mm F2.8 PRO | Works (reported by a user) |
| Olympus 12mm | Works. Pulling the focus ring back gives normal manual focus |
| Olympus 45mm | Works |
| Panasonic 14-42mm (not the power zoom) | Works. After zooming, give the lens a moment to return to the preset distance (same behaviour as in S-AF) |
| Panasonic 20mm | Works |
| Panasonic 12-32mm | Works in 1.1.2: the lens moves, the camera stays quick and AF-ON works (reported by a user). It reaches the distance you set at every zoom setting, sometimes with a second move, and takes a moment to settle after zooming (confirmed by a user). In 1.1.1 the lens doesn't move, the camera can become slow, and AF-ON may stop working |
| OM System 12-45mm | Seemed fine in a 1.1.2 test version (reported by a user) |

With the 12-32mm, update to 1.1.2. If the camera has become slow on 1.1.1, choosing S-AF and turning it off and on may clear it. The distance shown for the same subject can differ a little between lenses: each lens reports its own distance. Other lenses should work but haven't been tried.
Tell us how yours does in [Issues](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues).

### Custom Features

Press **MENU** and go to the last tab, the SD card with a lightning bolt, after Setup.

| Row | Default | What it does |
|---|---|---|
| Distance Bar | On | Off hides the focus distance bar in live view. On shows it on the standard INFO screen, not on Image Only, the histogram or the level gauge. The Preset MF screen keeps its scale either way |
| Stacking, Any Lens | Off | On lets any lens that offers Focus BKT do focus stacking (*Shooting Menu 2 › Bracketing › Focus BKT › Focus Stacking*). Off keeps Olympus's list of lenses |
| Unlock Movie Time Limit | Off | On lets a movie run past 29 minutes. The camera still splits files at 4 GB, stops after 5 files, and can stop when it gets hot |
| Reduce AF Hunting | Off | *Test versions 1.4.0-alpha.1 and later.* On makes S-AF turn back sooner when the picture gets blurrier. With the Panasonic 20mm f/1.7 it also starts in a better direction, and a quick full press waits until the lens has stopped. Off is Olympus's own autofocus |
| Extra Look Packs | Off | On adds slots 2 and 3 to the list of looks ([how to use it](#extra-look-packs)) |
| Hide Info on Half-Press | Off | *Test version 1.4.0-alpha.3.* Off, In Image Only or In All Screens: where a half-press hides the shooting info. While half-pressing, turn a dial to show the exposure ([below](#hide-info-on-half-press)) |
| Firmware | | This firmware's version |

Settings are kept when the camera is off. With everything at its default, the distance bar, focus stacking and movies work as in 1.1.2, and the list has slots B&W, 1 and My Looks.

### Hide Info on Half-Press

*Test version 1.4.0-alpha.3.* A clear view for composing while you half-press the shutter. *Custom Features › Hide Info on Half-Press* has three choices:

| Choice | On a half-press |
|---|---|
| **Off** (default) | As in stock firmware. Even on INFO's *Image Only* screen the exposure comes back, and stays for about 5 seconds. |
| **In Image Only** | *Image Only* stays clean, while you half-press and after you let go. The other INFO screens aren't changed. |
| **In All Screens** | Every INFO screen turns into a clean picture while you half-press, the distance bar too. Let go, and the info is back. |

<p align="center">
  <img src="docs/img/hide_info_menu.webp" width="480" alt="Custom Features with the three choices for Hide Info on Half-Press: Off, In Image Only and In All Screens">
</p>

While half-pressing, turn a dial to show the exposure for about a second:

<p align="center">
  <img src="docs/img/hide_info_on_half_press.webp" width="840"
       alt="The Image Only screen three times: with the setting Off a half-press shows ISO, shutter speed, aperture and exposure compensation; with In Image Only just the picture; then with a dial turned, the exposure again">
  <br>
  <sub>Image Only, screens from the emulator laid over a photo. They don't show the focus frame.</sub>
</p>

- **Focus frame and focus mark** still appear.
- **Nothing comes back when you let go?** You're on the *Image Only* screen, which is clean anyway. Press **INFO** to change screens.
- **Movie and Photo Story** have screens of their own, which aren't changed.

## Make and share looks

Looks are plain data files from the [Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/), the
same format the PEN E-P7 uses (v3 and v4). Edit a look, export `LOOKS.BIN`, copy it to `E118MOD/` on the card, and
half-press after power-on. No re-flashing needed.

## How it works, and for developers

The firmware gets small, fixed hooks into the camera's own image pipeline, placed in unused space in the official
firmware. The distance bar, Preset MF, the Custom Features menu and the list of looks sit in two separate blocks in the camera's flash, which are checked each
time they are loaded; if a check ever fails, the camera carries on without the features in that block. Looks are data read from the card, and nothing on the card is ever run as code. Each feature group was
tested in the camera's memory over Wi-Fi first, then flashed one group at a time.

- **[docs/TECHNICAL.md](docs/TECHNICAL.md):** architecture, hook map, memory use, verification, building from
  source, and the flash ladder with every camera test.
- **[notes/](notes/):** the full reverse-engineering and test record.
- **[tools/download_fw.py](tools/download_fw.py):** optional one-command helper that fetches an official firmware
  file from OM's public catalog into `firmware/` and verifies its SHA-256 — `python tools/download_fw.py 1180`
  for the E-M5 II, `1220` for the PEN-F. It's just the automated form of install step 1 (nothing is installed,
  no camera is touched); the manual download works equally well.

## Credits & License

- **[Caduceus for the Olympus PEN E-P7](https://github.com/cakelesscoder/caduceus-ep7)** by **cakelesscoder**
  (Apache-2.0): the `LOOKS.BIN` format, the Control Panel, the look designs and much of the method this port follows.
- **[u/fischgurke](https://www.reddit.com/user/fischgurke/)** and the PEN-F HSL firmware mod that started it.
- **[fishcu/oly_fw_analysis](https://github.com/fishcu/oly_fw_analysis)** (Apache-2.0): PEN-F HSL discovery,
  firmware container tools and MN103 research.
- **[harshmandan/em5ii-fw](https://github.com/harshmandan/em5ii-fw)** (Apache-2.0): E-M5 II colour table research.
- Earlier Olympus firmware researchers: LightSnowDev, Altsoph/mx3 (CHDK forum), the DVXuser and Personal View
  Olympus threads, and iKenndac.
- Film recipes and look inspiration (via Caduceus): **[Gx]Ace** (Casey Cavanaugh, [gxace.com](https://gxace.com) —
  *Atrophy*), **Osan** (*Classic Cuban Neg*), **GarethB** (*Kodachrome 25*), and om-recipes.com contributors.
- **[flatpanda/om-emu](https://github.com/flatpanda/om-emu)** (MIT): the MN103 emulator used to verify every
  build offline.
- **[nsud-dev/ghidra-mn103](https://github.com/nsud-dev/ghidra-mn103)** (GPL-3.0), a Ghidra processor and
  decompiler module for MN103 / AM33: used as a tool to read the E-M5 II firmware as C; none of its code is included.
- **[atx/fenykl](https://github.com/atx/fenykl)** (MIT), the E-M10 Mark II mod loader: the screenshot feature
  follows its design (a Button Function that saves the screen), and its notes on the display buffers and the OSD
  layout guided ours.

Released under the **[Apache License 2.0](LICENSE)** (see also [NOTICE](NOTICE)). No Olympus / OM Digital Solutions
firmware is included or redistributed.

*"Olympus", "OM-D", "PEN", "OM SYSTEM" and film stock names are trademarks of their respective owners.*
