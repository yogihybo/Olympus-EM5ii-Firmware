# Note 40 — om-emu Lab: E-M5 II Boot, DOF-HUD Verification, and the Stale-Build Divergence

**Date:** 2026-12-12. **Branch:** `plugin-structure`. **Status:** done — HUD bar verified
**in the emulator** (not on hardware; no flash, no firmware change).

Goal: run the patched E-M5 II firmware in the om-emu play lab and see the L6i distance/DOF
bar (`hud_dof.s`, hook 21) on the emulated LCD. Everything below was measured in the lab.

## 1. The lab config that works (measured)

```bash
# card: 8 GiB FAT32 image with E118MOD/LOOKS.BIN (v0.36.1 pack, 2624 B) on it
# (scratch/lab_card.omsd — made with om-emu's card.mjs; the E118 firmware formats/mounts it)
OM_EMU_CARD=scratch/lab_card.omsd \
  node om-emu/emu/bin/play.mjs --model E118 \
    --main cc_profiles/build/ladder/L6i1/block0.decoded.bin \
    --start shooting --no-browser --debug-api --port 51540
```

- Boot is clean with the camera-verified L6i1 block (353 patches, 12405 B changed; main sha
  `9d662312c8a82eb6`, stock `ecd9603c4a264a35`). `LOOKS.BIN` loads from the card at boot:
  `BSS_PACK_PTR (0xa1c18afc) = 0xa1484cc0` ≠ 0 without entering any menu.
- `--time` is required: **om-emu bug** — `software_timer_init()` (display.mjs:826) refuses
  the unmapped E143 hardware-timer pointer (`0xA32CA47C` → null in E118's port table) even though E118's facts carry the fixed table it is meant for
  (`hw_timer: {table: 0x6011d300, entry: 0x8, enable: 0x4}`, handled fine by `hwTimerTable()`).
  Worth reporting upstream (flatpanda/om-emu).
- API facts (all `/api/*` need header `X-Token: <token>`; POSTs also `Origin: <base>`):
  - `GET /api/frame?after=0&t=<token>` returns the composed LCD **as a PNG directly**,
    720×480 (E-M5 II TFT native). One-liner screengrabs.
  - `POST /api/input {"type":"key","id":"s1","action":"down"|"up"}` — `s1` half-press, `s2`
    full press, `ok`, `mode_dial` (`{type:"switch",id,value}`), `main_dial` dials, etc.;
    `GET /api/controls` lists all 73 wired controls with UI_IN codes and EV names.
  - `POST /api/debug {"op":...}` (needs `--debug-api`): `probe {pcs,mem}`, `hits`, `read
  {addr,size}`, `write {addr,size,hex}`, `tasks`, `standins`, `call`. Writes work and are the
  quick way to stand in for inputs the lab does not simulate (§3).
- Address map (from `patch/L6i1.json` `base`): **runtime − `0x60021020` = file offset** in the
  decoded main block; notation pc `0x50b933bc` ↔ runtime `0x60bb43dc` (Δ `0x10021020`).

## 2. The stale-build divergence (the important find)

The first lab runs loaded `cc_profiles/build/00_0100_40300020.cc.patched.bin` (sha
`768d01d99c7f242b`, 204 patches / 6851 B — what `bash cc_profiles/build.sh` produces green on
this tree today). **That build does not contain hook 21:**

- site `0x60bb43dc` (file offset `0xb933bc`) holds the stock `call EVENT_FILTER`
  (`dd f5 7d 13 …`), identical to stock;
- the HUD blob home `0x60d94af0` (offset `0xd73ad0`) holds ASCII text (`…ce driver debug…`);
- the current manifest's hook list has 20 hooks, no `hud_hook`.

The camera-verified **L6i1** (`ladder/L6i1/block0.decoded.bin`, sha `9d662312…` =
`patch/L6i1.json` `patched_main_sha256`, byte-for-byte) **does** contain it: site patched
(`dc 14 07 1e …` = jmp `hud_hook`), 353 patches. The ladder L6i1 manifest's own
`patched_main_sha256` field (`e2e38107…`) matches neither — three shas in play
(`9d662312` recipe/ladder block, `e2e38107` ladder manifest, `768d01d9` current tree).

**Consequence:** a fresh `build.sh` on `plugin-structure` yields firmware with **no DOF bar**.
Consistent with the notes/35 relocation shifting the stub homes (Loader B claims `0x60d94af0`)
without the hook table being re-pointed. **Open item: reconcile before any flash from a fresh
tree build** (AGENTS §2.3 byte-for-byte contract). Not fixed here — no firmware was changed.

## 3. HUD verification (what the lab proved)

With the L6i1 block loaded and the card present:

- the lab **does** deliver LV ticks: `hud_hook` (`0x60d94af0`) took 20 hits on a handful of
  key presses; HUD state at `P+7360` (`P = 0xa1484cc0`) read `panel = 0x61a0b75c` (Panel 10
  found), `last_evt = 0xf001` (`EVT_LV_TICK`), `dbg0 = 2` (widgets created), `buf =
  0xa1490d80` (`scheap_phyalloc`), `magic = 0x42445548` (`HUDB`).
- **No om-emu patch was needed for the half-press pathway.** Two gaps stood in the way, both
  lab-side simulation limits, both stood in for with debug writes:
  1. lens record (static `0xa1c00640` per the port's `lens_record` fact; `focal: null` on
     E118): `+0x0C` focus-distance was 0 → wrote `0xFFFFFFFF` (pre-AF infinity, per notes/29).
  2. `GetEffFocalHalfMm (0x60175c01)` reads `*(0xa1c13728)` = 0 → wrote `100` (half-mm).
- After that, next tick: `dist = 0xffffffff`, `fl2 = 0x64`, **`visible = 1`**, and the bar is
  **on the 720×480 frame**: log scale `0.5 1 2.5 5 10 30 ∞ m`, track, white focus mark at ∞,
  blue DOF segment collapsed to a sliver because aperture (`PROP_GET 0xa03a`) is still unset
  (`av = 0`) — with a real F-number the span widens. Screengrab:
  `scratch/lab_play/frame_bar.png`.
- **The bar gates on `BSS_PACK_PTR`, not picture mode 9** — no Color Creator switch was needed
  to see it. (The looks *rendering* itself remains untestable in the lab: needs mode 9 + the
  imgpro pipeline, which E118's stand-ins do not run.)
- Input-path notes measured along the way: `s1` half-press reaches UI_IN (`EV_PRESS_1ST_RELEASE`,
  code `0x02000100`) but the E118 stand-in posts no focus callbacks (S-RELSEQ's START/END_FOCUS
  are E143-family-gated) — 0 engine commands, by design. `ok` and `s2` full press **do** run
  engine commands on E118 (55 and 109) and update the OSD; the shooting-screen HUD renders
  fully (`frame17.png`, `frame_ok.png`, `frame_s2.png`).

## 4. Files

- `scratch/lab_card.omsd` — emulated card with `E118MOD/LOOKS.BIN`.
- `scratch/lab_play/frame17.png` (stock HUD), `frame_ok.png`, `frame_s2.png`, `frame_bar.png`
  (bar visible), `controls.json` (73-control table).
- Firmware under test: `cc_profiles/build/ladder/L6i1/block0.decoded.bin` (camera-verified).
