# Changelog

What changed in each version, newest first. Every version was flashed and tested on a real E-M5 Mark II.

**To update:** build the new file with the [online builder](https://yogihybo.github.io/Olympus-EM5ii-Firmware/) and flash it ([Install](README.md#install)). You can go straight from any older version, or from stock 4.1. `LOOKS.BIN` on your card stays as it is.
Versions with *alpha* in the number are test versions: get them from the [Releases page](https://github.com/yogihybo/Olympus-EM5ii-Firmware/releases).

**Which version do I have?** The builder prints the version when it runs. From 1.2.0-alpha.1, the camera shows it under
*Custom Features › Firmware*. Before that it can't show it: *Setup › Firmware* reads **Body 4.1 CC** for every version. If the AF Mode bar has **P-MF**, you have 1.1 or newer.

**Numbering:** the second number goes up for new features (1.1 → 1.2); a third number is for fixes and small additions (1.1.1). The build name in brackets is the one used in the
[technical docs](docs/TECHNICAL.md#4-flash-ladder).

## Not released yet (1.4.0-alpha.3, build L17g)

**New: *Custom Features › Hide Info on Half-Press*,** by [LocalToasty](https://github.com/LocalToasty), Off by default ([how to use it](README.md#hide-info-on-half-press)). A clear view for composing while you half-press the shutter:
- *In Image Only* keeps INFO's *Image Only* screen clean, where stock firmware brings the exposure back. The other INFO screens aren't changed.
- *In All Screens* hides the info on every INFO screen while you half-press. Let go, and it is back.
- With either, turn a dial while half-pressing to show the exposure for about a second.

**Fixed**
- The distance bar follows INFO: it shows on the standard screen only. Before, it stayed on over Image Only, the histogram and the level gauge.
- The Picture Mode bar opened with Fn2 shows the Film icon too (1.4.0-alpha.2, which wasn't published).

**Changed**
- New help texts for every row of *Custom Features* (press INFO in the menu).
- *Looks Pack* moved: how many looks are loaded from `LOOKS.BIN` is now the row *Slot 1* on the page *Extra Look Packs*. A menu tab has room for seven rows.

## 1.4.0-alpha.1 (2026-12-29, build L16g)

A test version for autofocus with the Panasonic 20mm f/1.7 ([issue 10](https://github.com/yogihybo/Olympus-EM5ii-Firmware/issues/10)). It includes everything in 1.3.0.

**New: *Custom Features › Reduce AF Hunting*,** Off by default. Off is Olympus's own autofocus. On, in S-AF:
- The lens turns back sooner when the picture gets blurrier (any lens).
- It chooses its first direction better, and doesn't search far past infinity or the closest focus distance (lenses with a very long focus travel, like the 20mm).
- A quick full press waits until the lens has stopped (lenses the camera marks as slow, like the 20mm).

In an emulator, with sharpness readings from a real 20mm, On was faster in 37 of 40 searches: 39 % on average for faint, more distant subjects, 4 to 11 % for the others. On the camera it hunts less by feel; it has not been timed there.

**Changed**
- The help text of *Extra Look Packs* says "On: adds slots 2 and 3."

**Known limits**
- Some photos still miss focus: 3 of 26 test photos at f/1.7 were well out of focus, all close shots of a dark, plain subject.
- Very close subjects can take longer than with Off.
- After a failed focus, letting go and pressing fully once took a photo without focusing. It could not be repeated.
- On the camera, only the 20mm was tried with this version and the switch On.

## 1.3.0 (2026-12-29, build L15f)

The 1.3 test versions below, finished: **a major overhaul of how you choose, change and keep looks.**

**New since 1.2.0**
- **A list of looks** in place of the Color Creator wheel: every look by name over live view, its settings beside it. All 32 looks of a pack can be used.
- **Slots** on the front dial: B&W, 1, 2, 3, My Looks. Slots 2 and 3 are extra look packs, `LOOKS_2.BIN` and `LOOKS_3.BIN` (*Custom Features › Extra Look Packs*).
- **My Looks:** save looks on the camera, changed or as they are, and update or delete them. Up to 32, in `E118MOD/MYLOOKS.BIN`.
- **Film,** a picture mode with its own icon, in Color Creator's place while looks are loaded.

**New since 1.3.0-alpha.3**
- A look can be saved to My Looks without changing it first. It keeps its name, or gets a number if My Looks already has that name.
- A long name keeps the number at its end when v2 is added: *Kodachro64v2*, not *Kodachromev2*.

**Fixed since 1.3.0-alpha.3**
- In Preset MF, aperture preview could move the lens off the saved distance.

**Known limits**
- As in 1.3.0-alpha.3.

## 1.3.0-alpha.3 (2026-12-27, build L14e)

**A major overhaul of how you choose, change and keep looks.** The Color Creator wheel is gone; in its place is a screen made for looks.

**New: a list of looks.** Every look by name over live view, with its settings beside it (**INFO**).
- The rear dial or UP / DOWN picks the look, the front dial the slot: B&W, 1, 2, 3, My Looks. Slots without looks are left out.
- All 32 looks of a pack can be used. The wheel stopped at 29.

**New: My Looks.** A look changed on the camera can be saved as your own version, colour or B&W, from any slot.
- Up to 32 looks in `E118MOD/MYLOOKS.BIN`, an ordinary look pack, with a second copy next to it. `LOOKS.BIN` and the extra packs are never written.
- Saved looks can be updated, saved as another version, and deleted with the bin button.

**New: Film.** While looks are loaded, this picture mode takes Color Creator's place, with its own icon.

**Changed**
- **Extra look packs: two instead of six, with new file names,** `LOOKS_2.BIN` and `LOOKS_3.BIN`. The names of alpha 2 are no longer read. Their looks can now be changed too.
- *Custom Features › Extra Look Packs* has the switch *Use Slots 2 and 3*, and shows My Looks as well.
- The dials have swapped: rear for the look, front for the slot.
- Olympus's own Color Creator can't be reached while looks are loaded. Without `LOOKS.BIN` it is as before.

**Known limits**
- Pack files are read once, at the first half-press. After changing them on a computer, turn the camera off and on.
- The Control Panel can open `MYLOOKS.BIN`, but B&W looks lose their tones and tints if it is exported there.
- On the Extra Look Packs page a selected slot shows a small arrow, but there is nothing to open.
- Changing or saving a look while a movie is recording is not checked.

## 1.3.0-alpha.2 (2026-12-26, build L11b)

A first test version of 1.3. It includes everything in 1.2.0. (Alpha 1 was only tested on our own camera.)

**New: extra look packs.** The Color Creator wheel's rear dial can switch between up to six more look packs. Off by default.
- Packs are ordinary `LOOKS.BIN` files from the Control Panel, renamed: `LOOKS_P1.BIN` to `LOOKS_P3.BIN` for +1 to +3, `LOOKS_M1.BIN` to `LOOKS_M3.BIN` for −1 to −3. They go in `E118MOD`, next to `LOOKS.BIN`.
- 0 stays `LOOKS.BIN` and −4 stays the B&W stocks. A position without a valid file shows your normal looks.
- **Custom Features › Extra Look Packs** has the On / Off switch and each pack's status.
- The wheel names the pack (*Pack +1*, or *Empty +3* without a file), and photos record the look's name as usual.

**Fixed**
- The look info panel could show the filter of a B&W look in slots 1–29 as *Green* when the look has none.

**Known limits**
- The settings of looks in extra packs can be seen on the look info panel, but not changed there yet.
- Pack files are read once, at the first half-press with the option on. After changing them, turn the camera off and on.
- With the packs on, the grey wheel needs 29 looks in every pack; otherwise the wheel stays coloured.
- On the Extra Look Packs page a selected pack shows a small arrow, but there is nothing to open.
- Changing a look or a pack while a movie is recording is not checked.

## 1.2.0 (2026-12-26, build L10b)

The 1.2 test versions below, finished. The only change to the firmware from 1.2.0-alpha.3 is the version number.

**New since 1.1.2**
- **Look info panel:** INFO on the Color Creator wheel shows the selected look's settings.
- **Change a look on the camera:** every setting on the panel, for colour looks and B&W stocks, until you turn the camera off. `LOOKS.BIN` is never written.
- **Custom Features**, a sixth menu tab: Distance Bar, Stacking Any Lens and Unlock Movie Time Limit, plus the looks loaded and the firmware version.
- **An [online builder](https://yogihybo.github.io/Olympus-EM5ii-Firmware/)**, so building the update needs no Python.
- **A grey wheel** on a look, and the dials named *Look* and *Color* (*B&W* at −4).

**Known limits**
- Changes to a look are lost at power-off.
- After a tap to focus, `Fn2` does nothing while the green focus frame is showing. Unmodified firmware 4.1 does the same in an emulator. Opening and closing MENU should clear it.
- Changing a look while a movie is recording is not checked.

## 1.2.0-alpha.3 (2026-12-23, build L10a)

A third test version of 1.2. It includes everything in 1.2.0-alpha.2.

**New: change a look on the camera.** With the look info panel open (**INFO** on the Color Creator wheel), UP / DOWN choose a row, RIGHT opens it, UP / DOWN change the value and OK keeps it.
LEFT, MENU, INFO or a dial put the old value back.
- Colour looks: saturation (all 12 colours together), grain, glow and its strength, white balance shift (A-B and G-M), highlights, midtones, shadows, and the two tints with their strength.
- B&W stocks: colour filter, grain, highlights, midtones, shadows and the two tints.
- Live view shows each change at once, except grain and glow, which only show in the photo.
- A changed value has a `*`, and the look's own value is shown while you edit.
- **Changes last until you turn the camera off.** They stay with that look, and `LOOKS.BIN` is never written.
- While the camera is still working on photos, a change waits (grey) and is used once they are done.

**New: a grey wheel.** On a look the wheel is grey with a clear centre, because its colours only mean something in slot 0, stock Color Creator, which keeps them.
This needs a `LOOKS.BIN` with all 29 looks; with fewer the wheel stays coloured.

**Changed**
- With a look, the dials on the wheel are named *Look* and *Color* (*B&W* at −4) instead of *Color* and *Vivid*.
- The wheel stays open for 60 seconds while the panel shows, instead of 8.
- With the panel open, the arrow buttons work the panel instead of the wheel; the dials still choose the look.

**Not checked:** changing a look while a movie is recording.

## 1.2.0-alpha.2 (2026-12-23, build L7b)

A second test version of 1.2. It includes everything in 1.2.0-alpha.1.

**New: look info panel.** On the Color Creator wheel, **INFO** shows or hides the selected look's settings:
- Colour looks: saturation (the average, and a bar for each of 12 colours), grain, glow, white balance shift, highlights, midtones, shadows, and the highlight and shadow tints.
- B&W stocks: colour filter, grain, highlights, midtones, shadows and the two tints.
- It follows the dial. Yellow values are the ones the look changes. It is for viewing only, and everything shown comes from `LOOKS.BIN` or the built-in B&W stocks.
- It starts hidden each time the camera is turned on. A slot without a look has no panel.

**Changed**
- INFO on the wheel used to close it, as OK does. OK still closes it. Without a look in the slot, INFO does nothing.
- The Custom Features tab's icon: even edges, a straight lightning bolt and a clearer cut corner.

**Tested** on a real E-M5 Mark II: the panel with colour looks and B&W stocks, while turning the dial. Every look's values were checked against `LOOKS.BIN` in an emulator.

## 1.2.0-alpha.1 (2026-12-22, build L7a)

A test version of 1.2. It includes everything in 1.1.2.

**New: Custom Features**, a sixth tab at the end of the menu, after Setup, with its own icon:
- **Distance Bar** (default On): Off hides the focus distance bar in live view. The Preset MF screen keeps its scale.
- **Stacking, Any Lens** (default Off): On lets any lens that offers Focus BKT do focus stacking, not only the lenses on Olympus's list.
- **Unlock Movie Time Limit** (default Off): On lets movies run past 29 minutes. Files still split at 4 GB, at most 5, and heat can still stop recording.
- **Looks Pack:** how many looks are loaded, or *Not loaded*.
- **Firmware:** this firmware's version, so the camera can show which one you have.

The settings are kept when the camera is off. At their defaults the camera works as in 1.1.2.

**Tested** on a real E-M5 Mark II: every row and its setting, kept after power-off and on; the Preset MF screen with the distance bar off; Looks Pack when
the menu is opened before the looks load; focus stacking offered with a lens not on Olympus's list. A movie past 29 minutes was tested in an emulator only.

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
