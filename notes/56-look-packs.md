# 56. Extra look packs on the rear dial: investigation (2026-12-26, after 1.2.0)

Static reading of our own code and the notes; nothing built, nothing run. Tags as elsewhere: D = read in the code, X = measured earlier, I = inferred.

**The idea** (issue 5, mock-ups `look_packs_mockup_*.webp`): Color Creator's rear dial (Vivid) picks the pack. 0 = `LOOKS.BIN`, -4 = the built-in B&W stocks,
-3..-1 and +1..+3 = up to six more ordinary Control Panel files. A position without a file shows the normal looks. Off by default.

**Verdict:** it fits. One hook changes how a look is found; the new code goes into the blocks; two more heap slots.

## Choosing the pack

- **One place to change (D).** Every stage of photos and live view, the EXIF name and the names on screen find their record with `find_look(hue, vivid)` (`cc_stub.s`). All pass the
  request's own Vivid already; today only -4 is told apart. So the pack can be chosen there, by Vivid, and no stage needs to know.
- **Do not swap the pack pointer** (`0xa1c18afc`) instead: a photo still being processed would take the new pack, and the caches, B&W records and text buffers live in the same block.
- **The hook.** `find_look`'s first instruction (6 B, `mov (0xa1c18afc),a0`) becomes a `jmp` to a `GO` stub in sec1, `find_look`'s own section. No block, or extras off: the replaced load, then on as
  today. `.s1b` has 65 B free (38 of 103); the stub needs about 35. `find_look`'s section is full, but the edit adds nothing to it.
- **In the block:** a table of eight pack addresses, indexed by Vivid & 7 (cannot run out of the table). An assembled trial of the lookup is 42 B.
- **Caches are safe (D):** the tone curve's key is Vivid << 8 | hue; the split-tone cache is keyed by its curve and tint bytes; the rest is made on every pass or image job.

## Traps found

1. **Text written past a pack.** `osd_name_hook` takes the address `find_look` returns as the main block and writes the name at +6160 / +6256. With an extra pack (2,624 B) that lands in another
   pack's records. Its section has no byte free. `premf_str` (block 1) sees GetString first, so the block can answer ids 1270 and 2323 itself while extras are on. A test must check the packs stay unchanged.
2. **Grain, glow and the noise filter use the dial as it is when the photo is processed**, not as it was at the shutter (`job_init_hook`, `nr_get_hook` read the live settings). True today for the front
   dial too. The wheel does not open from the panel while photos are being written (U, notes/52), so it should be hard to hit. To try on the camera: a burst, then the rear dial at once.
3. **Loading, or switching on and off, only while no photo is in work** (`POOL_USED` == 0, as `gr_apply`): else one photo could mix two packs.
4. **The rear dial may already be off 0** on someone's camera: today that changes nothing on a look. Another reason for off by default.
5. **Changing pack while recording a movie** is as unknown as changing a look then.

## Memory

- A pack is at most 2,624 B, so six take 15,744 B: one 16 KB slot.
- **Editing.** `edit.s` keeps two copies of 39 records (as loaded, as wanted). For six packs more: 174 x 64 = 11,136 B a copy. Block 2 has 15,228 B left, so one copy goes in a second slot; "as wanted"
  need not be a full copy, only the one record that waits for a photo to finish.
- **So two more slots**, not neighbours. Free on the camera (X, notes/46, 52, before block 2): 22 of 43 at rest, 19 at the fullest moment with movies; block 2 has taken 2 since.
- If a slot can't be had: no extra packs, everything else as now.

## Loading

- **Names:** `E118MOD\LOOKS_M1.BIN` .. `_M3`, `LOOKS_P1.BIN` .. `_P3`. They fit 8.3; `+` is not allowed there. Upstream has no names for several packs (searched its repository), so nothing clashes.
- **Checks:** as `LOOKS.BIN` (size, header, CRC-32s). Files are only read. A bad file counts as missing, and the menu should say so ("Not valid", not "No file").
- **When:** in the half-press task, which reads `LOOKS.BIN` today, right after it; only if switched on. Switched on in the menu: at the next half-press. This needs `t_hls` to call the block again.
- **Not known:** how long six files take at that first half-press. To measure on the camera.

## Menu and wheel

- **On / Off:** bit 8 of the Custom Features setting (property 0x919 element 2; 1, 2 and 4 are used). An untagged or older setting reads as off.
- **The row** is one more like the others. **The sub-page of the mock-up is the least certain part:** the stock Accessory Port tab opened sub-pages, which this body never shows, with a type 1 entry (D);
  their row lists include one of 5 ids (`0x60f53c38`), and ours needs 8. How such a page is built has to be traced. Without it: the On / Off row and one status row, "Extra packs: -2 -1 +1".
- **The wheel:** the lower dial's word is ours already (*Color* / *B&W*); "Pack -1" goes there. On slot 0 it stays *Vivid*, because stock Color Creator uses it.
- **The INFO panel** picks its record by slot (`gr_idx`, `li_update`); it must go by pack as well.

## Order of work, if it goes ahead

1. The hook, the table and the loader in om-emu, with a test: each position gives its own pack's records and names, a missing or damaged file gives the normal ones, packs stay unchanged, off = as 1.2.0.
2. On / Off row, the wheel's word, the INFO panel (show only on extra packs).
3. Editing in extra packs.
4. The sub-page.
5. On the camera: load time, a burst followed by the dial, photos from each pack, a movie, power off and on.
