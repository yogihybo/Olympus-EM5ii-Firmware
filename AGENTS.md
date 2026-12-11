# AGENTS.md — project instructions for AI assistants and new contributors

This is a **camera-firmware modification project**. The rules below exist because real
hardware can be bricked and every shortcut in this project was learned the expensive way.
Read this file fully before touching anything; then read `docs/TECHNICAL.md` and the
numbered notes relevant to your task.

## 1. What this project is

A port of [Caduceus](https://github.com/cakelesscoder/caduceus-ep7) (cakelesscoder's
colour-look system for the Olympus E-P7) to the **Olympus OM-D E-M5 Mark II, firmware
4.1**, in MN103 assembly. The camera has no Color Profile modes, so looks ride on
**Color Creator** (picture mode 9): 29 colour + 10 B&W looks from `LOOKS.BIN` on the SD
card, rendered by the camera's own image processor into the JPEG. Also included: a
live-view focus distance/DOF bar HUD, and a PEN-F 3.1 colour-engine back-port (12-gain →
12-sector builder). Full architecture: `docs/TECHNICAL.md`.

## 2. Absolute safety rules

1. **Never emit or flash anything that has not passed the full offline verification and
   the om-emu emulator checks.** `cc_profiles/build.sh` must be green before any flash.
2. **Flash ladder discipline** (`cc_profiles/flash_ladder.py`): every firmware change goes
   through a ladder step, verified static + in the emulated camera updater, then a
   zero-flash RAM test on real hardware before it is ever flashed. One feature group per
   flash step. The only emission path is `--emit <step> --i-understand-brick-risk`.
3. **Byte-for-byte equality is the contract.** `build_and_patch.py` and `em5ii_patch.py`
   refuse to finish unless the result equals the camera-tested build exactly. Official
   firmware inputs are pinned by SHA-256 (`docs/TECHNICAL.md` §3) — the builder checks
   them and refuses anything else.
4. **Nothing is committed from the firmware files.** `firmware/`, decoded blocks
   (`em5ii_4.1/`, `penf_3.1/`), disassembly output and all build output are gitignored
   and stay local — they are derived from copyrighted OM System firmware.
5. **Code-space rules** (learned in notes/23, 31, 34): firmware code only goes into the
   reclaimed debug-shell help texts; the 0xFF gaps/slots/tails are **never loaded by
   boot** (proven on real silicon, notes/34 C1) — do not "find" free space there again.
   A hook may only jump into a section loaded no later than its own.
6. **The plugin layer is RAM-only until proven otherwise.** `E118MOD/PLUGIN.BIN` code
   runs from the SD card via the notes/22 loader; it is not on the flash path and must
   not be treated as trusted firmware.

## 3. Repository state and branches

- `main` — stable, releasable. The user patch recipe (`patch/L6i1.json`) and README/TECHNICAL
  describe this state. Do not break it; land work here only when complete and verified.
- `plugin-structure` — current working branch (plugin ABI v2, loader relocation, plus
  bootloader/recovery research in notes/36–39). It may contain plans, partial work and
  unverified ideas. **Nothing on this branch is releasable until merged and verified.**
- `archive/legacy-plugin-master`, `archive/sd-patch-loader` — historical prototypes.
- External checkouts (`om-emu/`, `caduceus-ep7/`, `em10-fw/`) are gitignored; clone them
  separately next to the sources (see `docs/TECHNICAL.md` §3 prerequisites).

## 4. The notes system — this project's memory

`notes/NN-name.md`, numbered sequentially (currently through 39). Each note is a dated,
self-contained work record: date, branch, status (plan / done / proven on hardware), what
was measured, what it closes and what it opens. **Conventions:**

- New work gets the next number; never renumber or rewrite a committed note's history —
  correct it with a new note or an appended, dated section.
- Record measured facts (addresses, sizes, hashes, emulator results), not intentions.
- A note that claims hardware proof must say which test, on which day, with what result.
- Cross-reference notes by number (`notes/23`), docs by path.

Before starting any task, grep the notes for the topic — the answer often already exists.
`docs/TECHNICAL.md` §5 indexes the important notes.

## 5. Build & verify workflow (from a clean tree)

```bash
# prerequisites: official firmware in firmware/, decoded blocks via encode/extract.py,
# om-emu/ checkout, mn10300-elf toolchain (C:\msys64\opt\mn10300\bin), Python 3.10+, Node 20+
bash cc_profiles/build.sh                 # assemble + splice + all emulator checks (must be green)
python -I cc_profiles/flash_ladder.py     # verify the ladder steps
python -I cc_profiles/make_patch.py --step L6i1   # regenerate user recipe from a camera-tested step
```

- Always run Python with `-I` (isolated mode) for the verification scripts.
- **Stale build dirs:** all build output is gitignored and not switched by `git checkout`.
  After working across branches in one copy, delete the relevant output dir
  (`build/`, `plugin/build/`, `cc_profiles/build/`, `encode/build/`) and rebuild — the
  scripts patch incrementally and will reuse stale artifacts.

## 6. Current state snapshot (2026-12-11)

- Flash path: **L6i1 is the last camera-flashed, verified state** (Caduceus looks + B&W
  stocks + screenshot feature + distance/DOF bar). The user patch rebuilds it byte for byte.
- `plugin-structure` branch: plugin ABI v2 plan (notes/35: Loader A/B split, `PLUGIN.BIN`
  ≤ 8 KB from card, dispatcher stub at the HLS event site) — planned, **nothing flashed**;
  plus bootloader/NAND research (notes/36–39: flash dump routes, bootloader dump,
  boot-recovery gate trace).
- The E-M5 II firmware is out of firmware-side room (notes/31): ≈ 70 fragments of 60–121 B
  left; that is the whole reason the plugin layer exists.

## 7. Style and conduct

- MN103 assembly conventions follow the existing stubs (`cc_profiles/cc_stub.s`): labels,
  fragment comments, `build_and_patch` rewrite markers. Keep hook stubs byte-identical to
  stock behaviour when their feature is absent.
- Prefer editing existing files over creating new ones; keep notes short and dense.
- Never force-push, never rewrite history on `main`, never commit `--no-verify` shortcuts
  around the verification scripts.
- When a claim in code, docs or notes disagrees with a measurement, the measurement wins —
  and record the correction in a note.
