# 44 — Caduceus menu: contents and open work

Date: 2026-12-14. Design only; nothing built.

## Agreed contents (user, 2026-12-14)

| Row | Kind | Shows / does |
|---|---|---|
| Looks pack | read-only | `LOOKS.BIN` state on the card: loaded / not found / damaged (CRC); pack name and version; number of looks |
| Build | read-only | the firmware version and the commit it was built from, e.g. `v1.1.0 a1b2c3d` (see Versioning) |
| Distance bar | setting | On / Off |
| Battery % | setting | On / Off (user, 2026-12-14). The readout itself is not built yet: voltage source, level word and temperature bands are found (notes/25 §I, `firmware/batt_probe/`), but it needs a voltage-to-% calibration for the BLN-1 and a place on the live-view screen. Default Off until the readout is proven |

Wanted later, not in the first version: anything else (look effects, NR, movie options) goes in only when asked.

## The commit-hash line

A commit cannot contain its own hash, so "the commit it was built from" means the commit the recipe generator
(`make_l*.py`) runs on. The generator reads `git rev-parse --short=7 HEAD` and writes it with the ladder name into a
fixed text field in the recipe (our bytes, so it may live in the recipe). The recipe is then committed in the next
commit, so the line names its parent. This keeps builds reproducible: every user's patcher produces the same update
from the same recipe, and the update sha in notes/23 still identifies it exactly.

Rejected:

- **Patcher stamps the user's `HEAD`:** changes the update bytes per checkout, breaks the reproducibility check, and
  fails for ZIP downloads with no git.
- **Update sha in the image:** self-referential (the stamp changes the sha).

Uncommitted changes at generation time are labelled `dirty` (user, 2026-12-14), so a test build cannot pass for a
clean one.

## Versioning (proposal)

Today builds have only ladder names (L6n) and one old tag (`hud-text-build8`); there are no releases.

- **Release tags `vMAJOR.MINOR.PATCH`** on the source commit of each build users flash.
  - MINOR: a new feature step (what a ladder step is now).
  - PATCH: a fix to the last step.
  - MAJOR: a change users must act on (`LOOKS.BIN` format, install steps).
  - Ladder names stay as internal test-step names; notes/23 maps each release to its step.
- **The generator** reads `git describe --tags --match "v*" --dirty --always --abbrev=7` and writes the result into
  the recipe's text field. Examples:

  | Tree | `git describe` | Menu text |
  |---|---|---|
  | on the tag, clean | `v1.1.0` | `v1.1.0` |
  | 3 commits after the tag | `v1.1.0-3-ga1b2c3d` | `v1.1.0+3 a1b2c3d` |
  | uncommitted changes | `v1.1.0-3-ga1b2c3d-dirty` | `v1.1.0+3 a1b2c3d dirty` |

  The menu text is shortened from `git describe` to fit the row; the exact width is still to measure.
- **Release order:** tag the source commit, generate the recipe there (clean, so it reads `v1.1.0`), commit the
  recipe, then publish. Only a build generated on a release tag reads as a plain version.

## Open work

1. **Placement:** a new "Caduceus" Custom Menu tab needs the tab records (not found). Fallback: rows appended to an
   existing Custom Menu tab, using the row/cell/label formats mapped in notes/27 §4 (proven by Screenshot).

   **Update 2026-12-21 — the sub-page table is found.** At `0x60f9432c` (block 0) there is a 38-entry,
   20-byte descriptor array: `{rows_ptr, count, name_entry, help_entry, page_id}` (first entry page `0x01`,
   last `0x28`; ids `0x19`–`0x24` absent). Verified by walking it: every `rows_ptr` lands in the row-record
   region `0x60f91ce8`–`0x60f93584`, counts 2–25, and every name/help entry lands in `0x60f93900`–`0x60f94200`.
   Name entries are `{u32 w0, u32 aux}` with `w0` = `(string_id << 16) | 4`; the string id resolves in the
   id-ordered UTF-16 blob in block 1 (anchors: 310 "Vivid", 311 "Natural", 1270 "Color Creator", 2323
   "@A07D@Color Creator"). Page `0x12` = Button Function, `0x11` = Ring Function, `0x04` = Vivid, `0x05` =
   Natural, `0x03` = i-Enhance — this is the **Custom Menu sub-page table**, not Shooting Menu 1/2 (those are
   top-level tabs, a different table). No immediate references to `0x60f9432c` were found in block 0 or block 1;
   the consumer likely walks it from a section-base register or a RAM-copied pointer. Adding a page would need:
   a new 20-byte descriptor, a row array, name/help entries — plus confirmation of how the consumer finds the
   array and whether the count/limit is fixed. Until then the fallback (append rows to an existing page) stands.
2. **Saving the Distance bar setting** across power-off. Candidate: reuse a stock setting that is saved in the
   settings store but unused on the E-M5 II (PEN-F-era ids such as old-lens or focus-stacking properties), so the
   camera's own save, Myset and Reset handle it. Needs: confirm the id is persisted and nothing reads it, then a RAM
   test (set, power off, read back).
3. **Read-only rows:** a label whose text points at a RAM string (kind-5 label, notes/27 §4), filled by our code:
   pack state from the loader's result, name/version from the `LOOKS.BIN` header, count from the slot table; build
   text from the recipe field.
4. **Distance bar check:** the bar's draw hook returns early when the setting is Off (one test at the top of the hook).
5. **Space:** menu tables plus the text code need room; firmware free space is used up (notes/31), so this goes with
   or after the plugin layer (L7). Pack status before the first half-press (looks not loaded yet) should read
   "not loaded yet" rather than "not found".
