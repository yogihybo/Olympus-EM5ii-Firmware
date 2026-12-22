# Changelog

What changed in each version, newest first. Every version was flashed and tested on a real E-M5 Mark II.

**To update:** download the [latest release](https://github.com/yogihybo/Olympus-EM5ii-Firmware/releases/latest) (*Source code (zip)*), run the builder again and flash the new file
([Install](README.md#install), steps 3 to 6). You can go straight from any older version, or from stock 4.1. `LOOKS.BIN` on your card stays as it is.

**Which version do I have?** The builder prints the version when it runs. The camera can't show it: *Setup › Firmware* reads
**Body 4.1 CC** for every version. If the AF Mode bar has **P-MF**, you have 1.1 or newer.

**Numbering:** the second number goes up for new features (1.1 → 1.2); a third number is for fixes and small additions (1.1.1). The build name in brackets is the one used in the
[technical docs](docs/TECHNICAL.md#4-flash-ladder).

## 1.1.2 (2026-12-22, build L6z)

Fixes for Preset MF, mainly for the Panasonic 12-32mm. It includes everything in the three 1.1.2 test versions below.

**Changed**
- P-MF moves the Panasonic 12-32mm the way autofocus does, because that lens ignores the "go to this distance" command. Any other lens that
  doesn't answer that command is moved the same way. All other lenses work as before.
- New: with a lens moved that way, P-MF checks where the lens says it landed. If that is noticeably off the distance you set, it makes a second focus move. With
  the 12-32mm at 12mm, the first move was reported to land about 1.5 times too far (10 m showed about 15 m).
- P-MF waits until a lens that collapses is extended before it moves it, sends no command to a lens that hasn't answered the last one, and stops after a
  lens has dropped out eight times. Switch to S-AF and back to P-MF to start it again.

**Fixed**
- With the Panasonic 12-32mm, P-MF now moves the lens, the camera is no longer slow, and AF-ON works (reported by a user on 1.1.2-alpha.2,
  [issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4)).
- Custom Menu A › AF Mode › Still Picture lists P-MF. Before, it showed a blank row when P-MF was set.
- Preset MF screen: a half-press on something very far away sets ∞, and the white and yellow focus marks follow the lens.

**Tested**
- Flashed and tried with the Panasonic 14-42mm and 20mm and the Olympus 12mm and 45mm: all work. The distance shown for the same subject varies a little from lens to lens.
- The second focus move was tested in an emulator, not yet on a 12-32mm. If you have one, please tell us in issue 4 what live view shows after you set 10 m and 0.5 m.

## 1.1.2-alpha.3 (2026-12-22, build L6y)

A test version. It includes everything in 1.1.2-alpha.2.

**Fixed**
- Custom Menu A › AF Mode › Still Picture now lists P-MF. Before, it showed a blank row when P-MF was set. Movie keeps its five modes.

**Reported working on 1.1.2-alpha.2** ([issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4))
- The Panasonic 12-32mm: P-MF moves it, the camera is no longer slow, and AF-ON works. How closely it lands on the distance you set hasn't been checked yet.
- The OM System 12-45mm seemed fine.

## 1.1.2-alpha.2 (2026-12-20, build L6w)

A test version, mainly for the Panasonic 12-32mm. It includes everything in 1.1.2-alpha.1.

**Changed**
- P-MF moves the Panasonic 12-32mm in a new way, the one autofocus uses, because that lens doesn't react to the "go to this distance" command. Any other lens that
  doesn't answer that command is moved the same way. All other lenses work as before.

**Fixed**
- Preset MF screen: a half-press on something very far away now sets ∞. Before, the old distance stayed.
- Preset MF screen: the white focus mark now follows the lens, and after a half-press so does the yellow mark. Both used to be read only once.

**Known**
- With the new way, the 12-32mm may focus a little nearer than the distance you set: a 20mm did when it was tried with it. The distance bar shows where the lens really is.

**Not tested yet**
- The Panasonic 12-32mm, and whether the slow camera reported with it is gone ([issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4)).

## 1.1.2-alpha.1 (2026-12-20, build L6s)

A test version, for the lens problem under "Known". If you don't have that problem, use 1.1.1.

**Changed**
- P-MF waits until a lens that collapses is extended before it moves it.
- P-MF no longer sends another command to a lens that hasn't answered the last one, and stops after a lens has dropped out eight times.
  Switch to S-AF and back to P-MF to start it again.

**Known**
- With the Panasonic 12-32mm, the camera was reported slow (5 seconds or more to open the Super Control Panel or a photo) and AF-ON not working
  ([issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4)). The cause isn't known yet, and this version may not fix it.

**Not tested yet**
- A lens that collapses by hand.

## 1.1.1 (2026-12-19, build L6r)

**Fixed**
- Preset MF and the Fn lever: with the lever set to switch AF modes, the camera stayed in P-MF in both positions, and S-AF couldn't be chosen in the second one.
  Each position now has its own AF mode again. Reported in [issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4).
- The touch screen no longer focuses in P-MF. A tap moves the AF frame only, as in MF, and the touch shutter takes the picture at your saved distance.

**New**
- P-MF can be chosen in both lever positions, each with its own saved distance. Flicking the lever moves the lens from one distance to the other.
  Your distance from 1.1 is kept for the lever-up position.

**Known**
- An AF-ON button still focuses in P-MF and moves the lens off the saved distance. Flick the Fn lever away and back, or press INFO on P-MF and then MENU, to return to it.

## 1.1 (2026-12-19, build L6o)

**New**
- **Preset MF (P-MF):** an AF mode that puts the lens at a distance you saved and keeps it there, for street shooting. Set the distance with the dial
  or by autofocusing on something ([how to use it](README.md#preset-mf)). Requested in
  [issue 4](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/4).

**Changed**
- The focus distance bar is there straight after power-on. It no longer waits for the first half-press or needs `LOOKS.BIN` on the card.

**Not tested yet**
- Changing lenses with P-MF on: the new lens should go to the saved distance by itself.
- A shutter press right after power-on with P-MF on: that first press may still autofocus.

**Going back to stock:** a camera left in P-MF uses S-AF on stock firmware.

## 1.0 (2026-12-16, build L6n)

The first numbered version: everything up to here, in one build.

**Fixed**
- The focus distance bar is hidden with a manual lens that reports no focus data; it used to show the last lens's distance
  ([issue 3](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/3)).
- A cropped "P" no longer flashes where the distance bar first appears.

## Before 1.0

| Date | Build | What was added |
|---|---|---|
| 2026-12-13 | L6n (first build) | White balance can be changed in RAW Data Edit with Color Creator |
| 2026-12-13 | L6m | MENU on the Color Creator wheel keeps Color Creator; the "Quit [MENU]" hint stays next to the look name |
| 2026-12-13 | L6l | A yellow-green ▲ above the Color Creator icon in the Picture Mode bar |
| 2026-12-13 | L6k | UP opens the Color Creator wheel from the Super Control Panel |
| 2026-12-12 | L6j | White balance and its fine-tune work in Color Creator ([issue 2](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/2)) |
| 2026-12-09 | L6i1 | Clearer distance bar labels: 0.5, 1, 2.5, 5, 10, 30 m and ∞ |
| 2026-12-08 | L6i | Focus distance bar with depth of field |
| 2026-12-06 | L6h | Screenshot button |
| 2026-12-06 | L6g | Playback INFO shows each photo's own look |
| 2026-12-05 | L6f | First build for everyone: 29 film looks and 10 B&W stocks on the Color Creator dial, with grain, bloom and halation, look names on screen and in EXIF |
