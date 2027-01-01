# Note 23 — Incremental SD-Flash Ladder for the E-M5 II Port

**Body:** Olympus E-M5 Mark II (`0x1180`), firmware 4.1. "Caduceus" = our E-M5 II port.
**Branch:** developed on `sd-patch-loader`, merged into `main` 2026-12-05 (archived as `archive/sd-patch-loader`) · **Status:** L0–L6s **flashed and PASSED on the camera**; L6j (WB unlocked in Color Creator, 2026-12-12) was flashed 2026-12-12; L6k (UP opens the Color Creator wheel, flashed 2026-12-13); L6l (the UP arrow above the icon, flashed 2026-12-13); L6m (MENU keeps Color Creator, Quit hint kept, flashed 2026-12-13); L6n (WB unlocked in RAW Data Edit's Color Creator, flashed 2026-12-13); L6o (the feature block with the distance bar and Preset MF, flashed 2026-12-19); L6p, L6q and L6r (Preset MF: Fn lever, touch, touch shutter; flashed 2026-12-19); L6r is the current complete build (L6c folded
into L6d, see the camera log); L7 (plugin layer) is replaced by L6o's block (notes/31). Each flash needs an explicit go-ahead.

Tool: [`cc_profiles/flash_ladder.py`](../cc_profiles/flash_ladder.py) (verify-only by default),
[`cc_profiles/verify_updater.mjs`](../cc_profiles/verify_updater.mjs) (the camera's own updater
validator in om-emu), and `build_and_patch.py --groups/--canary`.

## Upstream rules this follows (caduceus-ep7 `docs/FIRMWARE_GUIDE.md` §1, §10; `WORKLOG.md`)

| Upstream rule / incident | How the E-M5 II ladder applies it |
|---|---|
| Every package has a **restore file** = exact stock bytes of the same components; check restore == stock | One main-only restore (`E1184100.BIN`), checked equal to block 0 of the official file (SHA-256 `c03050db…`) at every step |
| Settle hardware behaviour with a **harmless probe** (the OSD-string LED probe, lesson 13) | L0 (stock main-only) settles the E-M5 II updater's LED/screen/time; L1 is a data-only canary |
| **One feature group per flash**; test 3 put seven groups in one flash and bootlooped (lesson 1) | L3–L8 add exactly one group each, in the order they were RAM-proven |
| **Anything that runs before the first shot is high risk** | Each step lists its boot-time/pre-half-press code; `pool_mode_hook`, the only hook inside boot, is last and alone |
| **Never store into the loaded image** (test 7a, lesson 2) | Static store audit (0 hits); both om-emu suites map the image read-only |
| Hook targets in the same or an earlier-loaded section (lesson 5) | E-M5 II loads block 0 in one contiguous DMA (notes/06, notes/20 §1) |
| "Cleared to flash" only after verification; bisect from the last good build | `flash_ladder.py` gates each step; any camera failure → restore, then bisect |
| The updater accepts same version / downgrades; picks one file by name | E-M5 II validator has no version lock (notes/20 §2). Selection among several `E118*` files is **unknown**, so keep exactly one in `DCOLYMP` |

## The ladder

All packages are **main-only** (`kind 0x100` → partition `0x40300000`; bootloader and settings
partitions are never touched, notes/11). "Before first half-press" = code that runs before the
`LOOKS.BIN` load; all hooks except `pool_mode_hook` take the stock path until then.

| Step | Package | Before first half-press | Changed B | main-only SHA-256 |
|---|---|---|---:|---|
| L0 | stock block 0 (restore round trip) | stock | 0 | `6584511295c4ad72…` |
| L1 (L1b) | stock + 32-B markers at `0x6068f7c0` (sec2 tail) and `0x604043c0` (gap), **no code** | nothing new | 64 | `5f7e5ee8fe7952d8…` |
| L2 | stock block 0 again (revert from a patched flash) | stock | 0 | `6584511295c4ad72…` |
| L3 | + **core** (hooks 1–5: LOOKS loader, chroma, 12-sector, WB, matrix) | `hls_hook` per HLS event; colour hooks per LV frame | 5,536 | `88d7d7670b98cfe0…` |
| L4 | + **tone** (hooks 6–7) | gamma/tone per LV frame | 5,546 | `31927ad0c35d6a1f…` |
| L5 | + **UI/EXIF** (hooks 8, 9, 9b) | OSD GetString / wheel label in every menu draw, incl. boot UI | 5,564 | `ed486c0aa0522f5e…` |
| L6 | + pipeline (hooks 10–17) — **FAILED on camera** (LV hang at boot, see log); replaced by L6a–L6d | — | 5,628 | `750e713c3d4c6428…` |
| L6a | + **gated pool hook** (hook 18 v2, `pool_gate_hook` in the sec2 tail) | runs inside SDRAM pool init during boot, but with no `LOOKS.BIN` loaded it takes the **stock** path; Color Creator gets the 196 MB pool on the next Picture Mode change after the half-press | 5,600 | `cfdc47f8c1685575…` (supersedes ungated `fef50591…`, never flashed) |
| L6b | + **NR override, REQ mode keeper** (hooks 16, 17) via entry stubs | stubs: one bit test, stock until `LOOKS.BIN` loads | — | `d42c8641772a0161…` |
| L6c | + **job ctor, grain alloc, worklists** (hooks 14, 10, 11, 15) via entry stubs | stubs: stock until `LOOKS.BIN` loads | — | `2cc5d95acc857ba8…` |
| L6d | + **grain selector, combiner** (hooks 12, 13) via entry stubs = full Tier 2 set | stubs: stock until `LOOKS.BIN` loads | — | `ddeded0cad3e0fd0…` |
| L6e | + **one-shot auto pool switch** (`autopool`, notes/24): stock `api_rec_Notify_Rec_Mode_Change` on the first half-press after `LOOKS.BIN` loads, Color Creator only. RAM test PASS 2026-12-05 | `ap_post` per HLS event: event/pointer test only until `LOOKS.BIN` loads | — | `cc4a760901005754…` |
| L6f | + **custom-firmware marker** (`fwver`): Setup › Firmware Body value reads **`4.1 CC`**. The Firmware view's Body call (`0x60c198ab`, `call 0x60bf4071,[d2,d3,a2,a3],24`) goes to `fw_val` (`.fwv` `0x605f6660`, frame 88), which appends `" CC"` and calls the stock setter (heap-copies). Version numbers and updater stock. RAM test PASS; **flashed 2026-12-05: PASS** | nothing new: `fw_val` runs only when the Firmware screen is drawn | — | `60aeb1f81f60b767…` |
| L6g | + **playback look name** (`pbname`, notes/26): the playback detail label for a Color Creator photo is read from the photo's EXIF ImageDescription. GetString site `0x60bc57e0` → `pb_name_hook` (`.pbn` `0x605f6440`, 167 B), which passes every other id to `osd_name_hook`; playback picmode case 22 (`mov 1270,d3` at `0x60bd9c4d`, reached only from `CPlaySingleFrame::showDispDetail_Entry`) → `0x0cc0`. (The first build patched table word `0x60f7a57c`, which RAM test showed is not this screen; notes/26.) Emulator/static cleared; RAM-tested PASS 2026-12-06 (v2: playback labels show each photo's look). Emitted 2026-12-06, `DCOLYMP\E1184100.BIN` sha256 `f779f6fa39ca51aa…`, **flashed 2026-12-06: PASS** (user: Setup › Firmware shows 4.1 CC, playback INFO shows each photo's look) | `pb_name_hook` on every GetString: one id compare, then `osd_name_hook` as before | — | `ccd02f9c96ab0732…` |
| L6h | + **Screenshot Button Function** (notes/27): `hls_exit` → `shot_try` (`0x6064a5d8`): a press on a button set to Screenshot (`0x3d1`) writes `SHOTnnnn.BMP` with `shot_bmp` (`0x6064a680`) and the img2 overlay code (`0x6064ad54`); the picker label/help copies, the 41-entry row cell copy and the two value lists (sec1, `0x603b9af0` / `0x603b9c00`) in reclaimed help texts. Emulator/static cleared (plus: base = flashed L6g, 50 replaced pointers load-order safe, om-emu `--cave` 15/15); RAM test of this exact image PASS 2026-12-06 (pinned `build/ram_tested/shot_L6h.decoded.bin`, `21608f0d9ecd5230…`). Emitted 2026-12-06, `DCOLYMP\E1184100.BIN` sha256 `752ee2d5a5084a78…`, **flashed 2026-12-06: PASS** (user: works) | `shot_try` on every HLS event: one event compare (key press), then `ap_post` as before | 3,532 vs L6g | `752ee2d5a5084a78…` |
| L6i | + **focus distance bar with depth of field** (notes/29 §13): GUI event filter call `0x60bb43dc` → `hud_hook` (`0x60d94af0`); 11 widgets on Panel 10, bitmap built in a `scheap_phyalloc` buffer; code and data in five reclaimed help texts (`aud`, `movp`, `mvr ctrl`, `mvr out`, `mdet`). Emulator/static cleared (plus: base = RAM-tested L6h, hook target loads with the site, om-emu HUD 13/13; four look-alike pointers checked by hand); RAM test 14 of this exact image PASS 2026-12-08 (pinned `build/ram_tested/hud_L6i.decoded.bin`, `d85a40c0d48bdea8…`). Emitted 2026-12-08, `DCOLYMP\E1184100.BIN` sha256 `d673499369c9548e…`, **flashed 2026-12-08: PASS** (user: working well) | `hud_hook` on every GUI event: the stock filter, then a pack-pointer test (0 until `LOOKS.BIN` loads) | 2,390 vs L6h | `d673499369c9548e…` |
| L6i1 | + **distance bar labels "J"** (notes/29): 0.5 1 2.5 5 10 30 and ∞ over "m" (one 17 × 21 image, our drawing); same code and scale as L6i; 12 widgets; data in two more help texts (`---rec write commands---` `0x6063dc17`, `sync upd osdm` `0x605f96a5`). Emulator/static cleared (om-emu HUD 13/13; reclaim audit covers both); RAM test 15 of this exact image PASS 2026-12-09 (pinned `build/ram_tested/hud_L6i1.decoded.bin`, `9d662312c8a82eb6…`). Emitted 2026-12-09, `DCOLYMP\E1184100.BIN` sha256 `b99806f7af2ab290…`, **flashed 2026-12-09: PASS** (user: perfect; works well with focus peaking) | as L6i | 2,627 vs L6h | `b99806f7af2ab290…` |
| L6j | + **WB unlocked in Color Creator** (notes/39): stock locks WB, A-B and G-M in Color Creator through the central setting-restriction rules (ROM records, array `0x60372e34`); three records' group count `1 → 0` (`0x60372e8c` WB, `0x60372ec8` A-B, `0x60372edc` G-M), **data only, no code**. Recipe `patch/L6j.json` (branch `wb-colorcreator-unlock`). Emulator: real rule engine stock vs patched PASS (`verify_wb_cc_rule.mjs`), om-emu SCP WB cell opens in CC (user). RAM test PASS 2026-12-12 on the L6i1-V0 camera: memload of sector `0xa0372e00` (`WBU.BIN`), before/after dumps byte-exact; user: working perfectly (WB presets, A-B/G-M, colour in photos). Emitted 2026-12-12, `DCOLYMP\E1184100.BIN` sha256 `726799030b78fd64…`, **flashed 2026-12-12: PASS** (user: all flashed and working). Flashed over L6i1-V0, so it also clears the C1 markers: L6j differs from V0 only in the 3 WB bytes and the 8 markers `GPM0…GPM7`, all back to `0xFF` as in L6i1 | nothing new: the rule engine reads the same records; three of them no longer match | 3 vs L6i1 | `726799030b78fd64…` |
| L6k | + **UP opens the Color Creator wheel** (notes/42): UP's GUI handler word `0x60dcd018` → `up_gui` (`0x60644880`), the bar's `0x9713` slot `0x60f80760` → `0x60c60b4a`, GetString entry → `hint_hook` (`0x60644900`, label "Color Creator ▲"); code in the `imgbuff` help text (NUL at `0x606447fa`); `cc_profiles/make_l6k.py`. RAM-tested and flashed 2026-12-13: PASS | nothing new: the hooks act only in the SCP's Picture Mode bar | 322 vs L6j | `9bceecd3125c9952…` |
| L6l | + **UP arrow above the icon** (notes/42): `l6l_arrow.S` at `0x60644a00`; hud_hook exit `0x60d94b37` → `arrow_post`, set-image call `0x60cd8fe9` → `sh_hook`; seven widgets from the stock descriptor `0x60e39d90` (image 747); L6k's GetString jump and hint text back to L6g / stock; `cc_profiles/make_l6l.py`. RAM-tested and flashed 2026-12-13: PASS | nothing new: acts only in the SCP's Picture Mode bar | 1,390 vs L6k | `05581be65eb6c52f…` |
| L6m | + **MENU keeps Color Creator** and **"Quit [MENU]" kept on the wheel** (notes/42): `0x60ccd89b` `beq` → `nop nop` (the CC screen always saves the current mode to setting 1512); `l6m_wheel.S` at `0x60644ea0`, `jmp`s from hook 9b at `0x60fe241e` / `0x60fe23ed`; `cc_profiles/make_l6m.py`. RAM-tested and flashed 2026-12-13: PASS | nothing new: the CC screen only | 90 vs L6l | `5a3a5e2d1a9e12fa…` |
| L6n | + **WB unlocked in RAW Data Edit's Color Creator** (notes/39): group count `0001 → 0000` of the restriction records `0x60372e98` / `0x60372eac` (settings `0x1f1` / `0x1f2`, the two RAW Data Edit sets' WB) at `0x60372ea0` / `0x60372eb4`; `cc_profiles/make_l6n.py`. om-emu PASS (real engine on the images and on the booted firmware); updater 0x0000. RAM-tested and flashed 2026-12-13: PASS (update `4e5e3440d3eb4581…`). **+ distance bar lens gate** (notes/29, 2026-12-16): `hud_update` reads the focus distance through the stock `lens_info_get(0)` (`0x6014ff1b`), null when the lens connection word `0xa1c00364` is 0, so a manual lens hides the bar; 2 bytes in the `aud` cave (980 / 981). verify_hud_dof 17/17; om-emu PASS (booted firmware, lens picker attach / detach); updater 0x0000; RAM test 2026-12-16 PASS (dumps match, connection word 1 with an electronic lens; bar shows, hides on a manual lens, returns). **+ transparent bar placeholder** (2026-12-16): the bar widget starts on our own 1 × 1 transparent image (`.rodata3`, widget table entry kind 1) instead of stock image 1147, the mode letter P that flashed when the bar first appeared; data only. verify_hud_dof 18/18 (new 3d); om-emu PASS; updater 0x0000; RAM test 2026-12-16 PASS (five sectors: dumps match before and after; no "P" on the first half-press, gate still works). Flashed 2026-12-16 (update `8920666cdbf98f5e…`): PASS | nothing new: no "P" flash when the bar first appears; the bar hides with a manual lens | 711 vs L6m | `8920666cdbf98f5e…` |
| L6o | + **feature block in the flash tail** (notes/31, 46) with the distance bar (moved) and **Preset MF** (notes/45): block of 9,600 B at flash `0x41418000`; loader and stubs in `aud`, `mvr ctrl` and two sec1 help texts; the bar's other five help texts back to stock; `cc_profiles/ext/make_ext.py`, checks `ext/preflash.py`, recipe `patch/L6o.json`. Two RAM tests PASS; flashed 2026-12-19: PASS (update `6fbd1fcca12d4446…`) | the stubs, on their stock path, until live view is up; then the block loads by itself | 2,771 vs L6n + the block | `6fbd1fcca12d4446…` |
| L6p | + **P-MF follows the Fn lever** (notes/45 §33): `premf_on` tests setting 536 in place of 290; `cc_profiles/ext/make_ext.py`, recipe `patch/L6p.json`. om-emu `levertest.mjs` 7/7; no RAM test (2 bytes of a CRC-checked block; the user's choice); flashed 2026-12-19: PASS | as L6o | 6 vs L6o | `8172fb672ee738dc…` |
| L6q | + **P-MF in both lever positions, own distances; no touch focusing** (notes/45 §34): block 9,904 B, 537's member row `0x60346e74`, `getTouchAction`'s call at `0x606e80ef` → `t_touch` (`0x6064acc0`, sec2); recipe `patch/L6q.json`. om-emu `levertest.mjs` 21/21, `touchtest.mjs` 8/8; no RAM test; flashed 2026-12-19: PASS | as L6o | 37 outside the block vs L6p | `38a8d38b333147f0…` |
| L6r | + **touch shutter doesn't refocus in P-MF** (notes/45 §35): block 9,912 B; recipe `patch/L6r.json`. om-emu `touchshoottest.mjs` 16/16, `touchtest.mjs` 8/8, `levertest.mjs` 21/21; no RAM test; flashed 2026-12-19: PASS | as L6o | 0 outside the block vs L6q | `fdf8477edce68792…` |
| L6s | + **lens safeguards in P-MF** (notes/45 §36): one lens command at a time, none to a lens that isn't ready, none after eight drop-outs: block 9,980 B; recipe `patch/L6s.json`. om-emu `lensdroptest.mjs` 17/17, `levertest.mjs` 21/21, touch tests pass; no RAM test; flashed 2026-12-20: PASS (no lens that collapses by hand tried) | as L6o | 0 outside the block vs L6r | `81dbc2eef7916ba2…` |
| L6t–L6v | + **P-MF by motor position** (notes/45 §37), **infinity from a half-press** (§38), **marks follow the lens** (§39): recipes `patch/L6t.json` to `L6v.json`. Flashed 2026-12-20, one after the other; work, but a 20 mm landed too near | as L6o | 0 outside the block | `b4db369b483a0a4f…`, `2c3564717ec0631b…`, `e9fc2a8028d51623…` |
| L6w | + **distance command again**, positions only for the Panasonic 12-32 and lenses that don't answer (notes/45 §40): block 10,516 B; recipe `patch/L6w.json`. om-emu `postest.mjs` 38/38 and the other P-MF tests pass; no RAM test; flashed 2026-12-20: PASS (20 mm matches every time, 14-42 works; no 12-32 tried) | as L6o | 0 outside the block vs L6v | `6504213db2dba30a…` |
| L6y | + **P-MF in the menu's AF Mode list** (notes/45 §44): the menu's own record and list copied with a sixth value, one hook at `0x60cddb23`; block 10,798 B; recipe `patch/L6y.json`. om-emu: the 7 P-MF tests and the menu pass; no RAM test; flashed 2026-12-22: PASS (P-MF listed and kept after power-off, SCP and distance setting as before) | as L6o | the hook and the stubs vs L6w | `1d80140a4090db06…` |
| L6z | + **correction after a move by position** (notes/45 §45): `premf_fix` compares the lens's reported distance with the set one and moves again; block 11,046 B; recipe `patch/L6z.json`. om-emu: `fixtest` and the 7 P-MF tests pass; no RAM test; flashed 2026-12-22: PASS (14-42, 20, 12, 45 all work). Released as 1.1.2 | as L6o | the block only vs L6y | `466162bf6e831212…` |
| L7a | + **Custom Features menu tab** (notes/49): five rows (three settings in property `0x919` element 2, Looks Pack, Firmware), our own tab icon, stacking and movie-limit hooks; block 13,266 B; recipe `patch/L7a.json`. om-emu: the 8 P-MF tests, the menu; flashed 2026-12-22 three times: the bar on the Preset MF screen and the Looks Pack row fixed in between; final PASS (all settings work and persist). Pre-release 1.2.0-alpha.1 | as L6o | the menu's and two switches' hooks, menu table edits, stubs vs L6z | `c129a55c61db1124…` |
| L7b | + **look info panel** (notes/51): INFO on the Color Creator wheel; tables moved to the second heap block; tab icon redrawn; block 15,690 B; recipe `patch/L7b.json`. om-emu: `lookinfocheck`, `levertest`, `taketest`, `followtest`; no RAM test; flashed 2026-12-23 twice: the look's name kept in the bottom bar in the second; PASS. Pre-release 1.2.0-alpha.2 | as L6o | the block only vs L7a | `5642d1a481b33adf…` |
| L10a | + **every setting of a look can be changed on the panel** (notes/52, 53, 55), **grey wheel on a look** (notes/54), second block at flash `0x41420000` (notes/46); blocks 13,720 B and 6,788 B; recipe `patch/L10a.json`. Flashed in parts before it, 2026-12-23: L8a, L8b, L9c, L9d. om-emu: `editcheck`, `tonecheck`, `graincheck`, `dialcheck`, `lookinfocheck`, `holdcheck`, `levertest`, `taketest`, `followtest`; no RAM test; flashed 2026-12-23: PASS. Pre-release 1.2.0-alpha.3 | as L6o; wheel hook `0x60b083a6` only when a wheel opens | the two blocks, the wheel's hook and stub, the loader stubs vs L7b | `4f317dd6fcc56c69…` |
| L10b | L10a as **version 1.2.0**: only the version text; block 13,712 B; recipe `patch/L10b.json`. om-emu: the six panel tests and nine P-MF tests pass (`postest` failed one check, "negative positions", in one of three runs, with five emulators running at once; 39/39 in the other two, as L10a); no RAM test; flashed 2026-12-26: PASS (Panasonic 20mm). Release 1.2.0 | as L10a | the first block and the stubs' calls into it vs L10a | `8d45bb38ff5c6494…` |
| L11b | + **extra look packs on the rear dial** with a menu page (notes/56): new hooks at `find_look`'s entry and at the menu's action list, four new block entries; blocks 14,554 B and 9,064 B; recipe `patch/L11b.json`. Flashed first as L11a (1.3.0-alpha.1, without the page). om-emu: all 18 tests and `campackscheck`; no RAM test; flashed 2026-12-26: PASS (Panasonic 20mm). Pre-release 1.3.0-alpha.2 | as L10a | the two blocks, the stubs, `find_look`'s first instruction, menu table edits vs L10b | `e45cf198a6ab9291…` |
| L14e | + **list of looks, My Looks, Film** (notes/57, 58, 59): new hook `0x60bb09b4` (`t_sym`), the wheel's hook `0x60b083a6` stock again; blocks 15,732 B and 16,800 B; recipe `patch/L14e.json`. Flashed in parts before it: L12b, L12c, L13a to L13c, L14b, L14d. om-emu: 24 tests; no RAM test; flashed 2026-12-27 (Panasonic 20 mm): **PASS**: Film icon on live view and in the bar, the Extra Look Packs page, a B&W look saved (Acros v2, both files valid) and a pure grey photo with its name. Pre-release 1.3.0-alpha.3 | as L10a | only the version text vs L14d | `d8f832ee75d47ad6…` |
| L15f | L14e + **the preset kept during aperture preview** (notes/45 §46 to §48; flashed first as L15a to L15c) + **unchanged looks saved in My Looks** (notes/58, L15d; long names keep the number at their end), as **version 1.3.0**; blocks 15,872 B and 17,134 B; recipe `patch/L15f.json`. om-emu: the My Looks, list, menu, Film and lens preview tests; no RAM test; flashed 2026-12-29 (Panasonic 20 mm): **PASS**: unchanged looks saved under their own names, Kodachrome64 changed and saved as Kodachro64v2, both files valid, Preset MF with aperture preview, photos. Release 1.3.0 | as L10a | the two blocks and the stubs' calls into them vs L15c | `ab9714755d526c9d…` |
| L16g | L15f + **Reduce AF Hunting** (notes/61; L16a flashed first), as **version 1.4.0-alpha.1**; recipe `patch/L16g.json`. om-emu: My Looks, list, menu, Film, lens and focus sweep tests; no RAM test; flashed 2026-12-29 (Panasonic 20 mm): less hunting by feel, 3 of 26 photos out of focus (open). Pre-release 1.4.0-alpha.1 | as L15f | the two blocks, the stubs and three focus hooks vs L15f | `cac4b4af9a411db9…` |
| L17a | L16g + Film's icon in the Fn2 button's bar (notes/59), as **version 1.4.0-alpha.2**. om-emu: the whole pre-flash set passes; no RAM test; flashed by the user 2026-12-29 (lens not stated): works |
| L17b | L17a + **Hide Info on Half-Press** (notes/62): new hook `0x60ca0e41` (`t_half`), block entry 24; Looks Pack moved from the tab to the page Extra Look Packs; `t_half` and `t_sym` in the bar's old fourth cave; blocks 15,474 B and 19,400 B; no recipe in `patch/` yet. om-emu: `halfinfomenu`, `halfinfocheck`, `halfinfoops`, `halfinfodial`, `packsmenu`, the looks and P-MF tests beside L17a; no RAM test; flashed 2026-12-31 on an E-M5 Mark II (test build): seems to work; which steps were tried is not recorded; on 1.3.0 the setting passed on the camera as L15g, 2026-12-29 (test build, notes/62) | as L10a, the fourth cave in sec2 | the two blocks, the stubs, the fourth cave, the new hook and three menu records vs L17a | `f2f0424f77b9c690…` |
| L17c | L17b, but **On hides the distance bar in MF and Preset MF too** (notes/62); first block 15,422 B; no recipe in `patch/` yet. om-emu: `halfinfomenu`, `halfinfocheck`, `halfinfoops`, `halfinfodial`; no RAM test. Test build, not flashed | as L17b | only the first block vs L17b | `1ffd815011de180f…` |
| L17d | L17c as **version 1.4.0-alpha.3**: the version text only. om-emu: the whole set; no RAM test; flashed by the user 2027-01-01: generally ok, but the distance bar ignores INFO (notes/29) | as L17b | the version text vs L17c | `6fb57f2f0a22a386…` |
| L17e | L17d + the distance bar on INFO's standard screen only (`hud_dof.s`, notes/29), still 1.4.0-alpha.3; first block 15,448 B. om-emu: `infobar` and the whole set; flashed by the user 2027-01-01 (lens not stated): the bar fix works; Hide Info on Half-Press should only concern Image Only | as L17b | the first block vs L17d | `e9f9c7e7d9fdebbd…` |
| L17f | L17e + Hide Info on Half-Press on Image Only alone (notes/62); new help texts (notes/49); first block 15,614 B, 284 B left; still 1.4.0-alpha.3. om-emu: the whole set passes. **Flashed 2027-01-01, the user: "all works really well"** (lens not stated) | as L17b | the first block vs L17e | `032f8d547d34f7ee…` |
| L17g | L17f + Hide Info on Half-Press with three choices: Off, In Image Only, In All Screens (notes/62); first block 15,774 B, 92 B left; still 1.4.0-alpha.3. om-emu: the whole set passes; flashed 2027-01-02 on an E-M5 Mark II (Panasonic 20 mm): In All Screens works with the histogram and the level gauge, Image Only is clean, a dial shows the exposure, the choice is kept after a power cycle. Release 1.4.0-alpha.3 | as L17b | the first block vs L17f | `5b4364c2bc0d7695…` |
| L7 | + **plugin layer** — **PARKED 2026-12-05** (no user-visible feature yet; also blocked: gap not boot-loaded, L1b, so `.plug` must move first); `flash_ladder.py` refuses to emit it | `pl_post` per HLS event | — | `7b31c18bb38bbf7e…` |

Code caves are written from L3 on, but cave code only runs once a hook site jumps in. In L3–L6,
`hls_exit` is rewritten to `jmp HLS_RESUME`, so the plugin layer is unreachable until L7.

## Per-step verification (`flash_ladder.py`, 2m40s for all 9) — ALL CLEARED

1. Build with `build_and_patch.py` and its audit: every changed byte lies in a written region,
   and every unselected hook site is byte-identical to stock.
2. Reference: in **L3–L6d every changed byte equals the image whose 23 slices ran live in RAM**
   (SHA-256 `6de0660b…`, notes/19), except inside a fixed list of windows (`RAM_DELTA_WINDOWS`):
   the 9 hook sites re-routed to entry stubs / the pool gate, the two reclaimed help strings
   holding `.stub3`/`.stub2`, and `.pool`. The check does not use the current build as its own
   reference, and every hook body must stay byte-identical to the RAM test. L6d touches exactly
   those 12 windows; flipping one cave byte fails it. L7 equals the current full build (port
   120/120, plugin layer 24/24, plugin layer run live in RAM, notes/22).
3. Container: payload round-trips through decode(encode()), `sum32 == 0`, 21,364,736 B.
4. Restore file == official block 0 container, byte for byte.
5. **Camera updater, emulated:** E-M5 II 4.1's own `sub_60b5eea6` in dry-check mode 2 accepts
   (`0x0000`, logs `[firmup]DeSecramble` → `[firmup]...USR Gets`), rejects a 1-bit payload flip
   (`0x3211 checksum_error`) and a header/trailer mismatch (`0x3202`).
6. Static store audit: no absolute store from our code into `0x60020000..0x61b00000`.

## Before any flash (every step)

- Fully charged battery. Never power off or open the battery door until the updater finishes.
- Card: `DCOLYMP\` contains **exactly one** `E118*.BIN`, always named `E1184100.BIN` (the name proven in L0). Remove the other files only after
  copying them off the card. The full stock package currently on the card
  (`DCOLYMP\E1184100.BIN`, 89,522,176 B, = official file) must be moved to the PC before L0.
- Keep `restore/E1184100.BIN` (stock main-only) on the PC for every step.
- Emit a step only with `flash_ladder.py --emit Lk --i-understand-brick-risk`. The flash itself
  is done by you on the camera (OK held while switching on).

## Camera pass criteria and stop rule

| Step | Pass on the camera |
|---|---|
| L0 | Updater starts, runs, reports done; note the LED/screen pattern and duration. Boots normally; Setup shows firmware 4.1; a JPEG saves; the Wi-Fi shell still connects. |
| L1 (L1b) | As L0, plus `file memdump` of `0xa068f600` (512 B) and `0xa0404000` (1024 B): the sec2 marker at `+0x1c0` proves the patched main was written; the gap marker at `+0x3c0` proves the gap is loaded. |
| L2 | As L0, plus the same dump is all `0xFF` (revert proven before any code is flashed). |
| L3 | Boots; menus, LV and capture are stock **without** `E118MOD\`. With `LOOKS.BIN`: half-press, Color Creator Slot ≥ 1 changes colour vs Slot 0; 3 power cycles. |
| L4 | L3 plus visible base curve / split tone on a v4 look. |
| L5 | Wheel shows look names, SCP/Picture Mode show names, EXIF has the look name; browse every menu page with and without `LOOKS.BIN`. |
| L6a | **Power on with Color Creator selected** (the L6 hang case) and in another mode; LV appears every time; 5 power cycles; L3–L5 features unchanged. Read-back after boot in Color Creator: `0xa1c2baec == 2` (stock). Then half-press, toggle Picture Mode away from Color Creator and back: `0xa1c2baec == 1`. |
| L6b | As L6a; then EXIF `NoiseFilter` (makernote `0x0527`): Slot 1 Velvia → 0, Slot 4 Classic Neg (Fine) → −1, Slot 14 CineStill800 (Film) → −2. |
| L6c | As L6b, booting in Color Creator; LV never freezes on grain/bloom looks (14, 27, 29); captures complete; full-res grain visible on Fine/Film looks. |
| L6d | As L6c; bloom / halation / clarity visible (14 CineStill800, 27 Polaroid, 29 Atrophy); B&W Acros `R == G == B`. Matches the notes/19 RAM results. |
| L6e | As L6d, plus: Color Creator power-on, first half-press gives pool `1` and grain with no Art Filter round trip; Natural power-on stays pool `2`; Art → CC still switches. Live View smooth, focus normal, no hangs. **Flashed 2026-12-05: PASS** — power-on in Color Creator, half-press, `PC050090` CineStill800 grain 6.03 (no Art round trip); `PC050091` Natural: stock, no look, grain 0.70. |
| L6f | As L6e, plus Setup › Firmware shows `Body  4.1 CC`; other rows stock. **Flashed 2026-12-05: PASS** — Firmware screen `4.1 CC`; `PC050092` CineStill800 grain 6.09 after power-on + half-press. |
| L6g | As L6f, plus playback detail (INFO) of Color Creator photos shows each photo's own look (colour, B&W, older pack); slot-0 and pre-port photos show "Color Creator"; Natural etc. unchanged; SCP / Picture Mode menu / wheel still show the live look; Rec View with info. |
| L6h | As L6g, plus: a button set to Button Function › Screenshot writes `SHOTnnnn.BMP` to the card root in about 1 s, on live view, menus, the colour wheel and playback; Custom Menu B › Button Function shows "Screenshot" in the row and the picker (help "Save image of current screen"); other buttons and functions unchanged; looks, grain and boot as L6g. |
| L6i | As L6h, plus: after the first half-press, live view shows the distance bar (0.5 m … ∞, white focus box, blue depth-of-field span) on the LCD and in the EVF, following focus, zoom and aperture; clear of the EVF's right-hand icons; hidden with no lens data; menus, playback, screenshots and looks as L6h. |
| L6i1 | As L6i, with the labels 0.5 1 2.5 5 10 30 evenly placed and "m" under ∞; nothing reaches the EVF icons. |
| L7 | Parked (see below). |

## Camera log

| Step | Date | Package (SHA-256) | Result |
|---|---|---|---|
| L0 | 2026-12-04 | `DCOLYMP\E1184100.BIN`, stock main-only, `6584511295c4ad72…`, the only `E118*` file | **PASS.** OK held at power-on → orange LED solid (LCD blank) → orange LED blinking = done; switched off; normal boot, "all working perfectly" (user). First proof that this body's updater accepts a **main-only** package. Solid-phase duration and blink rate not recorded. Confirms upstream's E-P7 reading (steady = writing, then blink = success) on the E-M5 II. |

| L1 | 2026-12-04 | `DCOLYMP\E1184101.BIN`, marker at `0x604043c0` (gap), `46e5d34125c3b119…` | **INCONCLUSIVE.** LED solid ~20 s, then "rapid" blink; normal boot, Setup 4.1, JPEG saves. Read-back `CG` (`a0404000`, 1 KiB, 1st boot after the update): **no marker**; `0xFF` with 113 random bit-clears (104 single-bit, 9 double-bit). |
| — | 2026-12-04 | (no flash) read-only dumps, next boot | `T0`–`T5` (sec0–sec5 free-tail windows) **== stock**, so the boot copy loads every section tail. `G1` (`a03f8800`) and `G2` (`a0404000`) **== stock clean `0xFF`, still no marker**; `G2` differs from `CG` in exactly those 113 bytes. |

| L1b | 2026-12-04 | `DCOLYMP\E1184100.BIN`, markers at `0x6068f7c0` (sec2 tail) + `0x604043c0` (gap), `5f7e5ee8fe7952d8…` | **PASS (decisive).** LED ~20 s solid, then a blink every ~0.5 s (same as L0/L1); normal boot. `S2` (`a068f600`): **sec2-tail marker present**, the only 32 B differing from stock, so **patched main-only packages are written and booted**. `G3` (`a0404000`): **no gap marker**, `0xFF` with 4 decayed bits, so **the inter-section gap is NOT loaded at boot**. |

| L2 | 2026-12-04 | `DCOLYMP\E1184100.BIN`, stock main-only restore, `6584511295c4ad72…` (== backup) | **PASS.** Flashed over L1b; normal boot, Setup 4.1, JPEG saves. `S3` (`a068f600`, 512 B) **== stock**: the L1b marker is gone, so **revert from a patched flash is proven** before any code was flashed. |

| L3 | 2026-12-04 | `DCOLYMP\E1184100.BIN`, core looks (hooks 1–5), `88d7d7670b98cfe0…` | **PASS (colour A/B pending).** First code flash. Normal boot, Setup 4.1, menus/LV/JPEG normal; **>3 power cycles OK**. Read-back after one half-press: HLS site in RAM == L3 bytes; latch `1`, pack `P = 0xa1410580`, pack == `LOOKS.BIN` byte-for-byte, B&W presets expanded. Wheel labels stock (expected until L5). JPEGs (`PC040057..60`: Natural, CC 0, CC 1, CC 4, low-saturation scene): CC 1 and CC 4 share the same small tint (a +5.2/+3.2, b −1.2/0.0) but differ ~2× in chroma (24.3 vs 13.1) and saturated pixels (15.9% vs 2.4%). Stock Color Creator rotates tint at constant saturation, so this indicates per-look sector/matrix processing. A same-firmware A/B (CC Slot 4 with and without `E118MOD`) is still to be shot. |

| L4 | 2026-12-04 | `DCOLYMP\E1184100.BIN`, + tone (hooks 6–7), `31927ad0c35d6a1f…` | **PASS.** A/B on one scene (Color Creator setting from makernote `CameraSettings 0x0532 = [hue, 0, 29, vivid, -4, 3]`): **A** looks on (`PC040061..63`: slot 4 ×2, slot 7, vivid 0) vs **B** `E118MOD` renamed off (`PC040064..65`: slot 4, slot 7, vivid **+3**). B = stock Color Creator: tint a/b +44/+38 and +57/0, chroma ~60, 75–82% saturated; WB gains (`0x2040/0x0100`) 676/346 and 696/440. A: tint ≤ ±4, chroma 13–14; WB gains 516–520/396 = the slot-0 baseline. **This confirms the L3 colour hooks** (incl. the CC WB-tint strip, hook 4b) on the flashed camera; the vivid mismatch only exaggerates the saturation gap. L4's own tone effect is not separable in the A/B. **PASS:** user sees looks override the hue in LV after the half-press; **5+ clean power cycles**; read-back (P = `0xa1474bc0`, pack == `LOOKS.BIN`) tone cache `P+3072`: `st_src 0x60607704`, `st_word 0x1118`, `st_slot 1`, **`last_tone_hue 7`** (was −1 on L3), so hooks 6 and 7 ran on Slot 7. |

| L5 | 2026-12-05 | `DCOLYMP\E1184100.BIN`, + UI/EXIF (hooks 8, 9, 9b), `ed486c0aa0522f5e…` | **PASS.** User: flashed and "working well"; **multiple clean power cycles, all menus clean, look name visible in the Super Control Panel** and on the wheel. EXIF read from the JPEGs (makernote `0x0532` for the slot): `PC050066` CC 3/0 → ImageDescription `Cl. Chrome`, UserComment `Caduceus Cl. Chrome`; `PC050067` CC 1/0 → `Velvia` / `Caduceus Velvia`; `PC050068` CC 1/−4 (B&W) → `Acros` / `Caduceus Acros`. Control `PC040063` (L4, no EXIF hook): stock `OLYMPUS DIGITAL CAMERA`, empty UserComment. |

| L6 | 2026-12-05 | `DCOLYMP\E1184100.BIN`, + pipeline (hooks 10–17, no pool hook 18), `750e713c3d4c6428…` | **FAIL — hard crash / hang.** After flashing: shutter mechanism sound but **LCD stays blank** (Live View never comes up). No L6 JPEGs were written, so it fails before any capture. **Recovered:** battery out → card with only the stock main-only restore (`6584511295c4ad72…`) → OK held at power-on → ~20 s solid + ~2 Hz blink → camera back to stock. **This proves SD recovery works on the E-M5 II from a firmware that cannot start Live View.** |

| L6a v2 | 2026-12-05 | `DCOLYMP\E1184100.BIN`, + gated pool hook (`pool_gate_hook`), `cfdc47f8c1685575…` | **PASS.** Flashed (after a card error fixed by reseating the microSD adapter; card scan and full read-back clean). Booted in Natural; read-back before any half-press: pool word `0xa1c2baec = 2` (stock), latch 0, pack pointer 0. Half-press, switch to Color Creator: **pool `1`** (196 MB), latch 1, pack `0xa1438800`. **Power-on directly in Color Creator boots normally** (the L6 failure case). |

| L6b | 2026-12-05 | `DCOLYMP\E1184100.BIN`, + NR override + REQ mode keeper via entry stubs, `d42c8641772a0161…` | **PASS.** First flash with entry stubs in freed help strings. User: "all working" (boot incl. Color Creator, L3–L6a features). EXIF (`0x0532` slot / `0x0527` NoiseFilter): `PC050069` CC 1/0 Velvia (no grain) → **0**; `PC050070` CC 4/−4 = B&W Pan F 50 (grain 0 in `bw_table`) → **0**; `PC050071` CC 14/0 CineStill800 (Film grain) → **−2**. Fine grain → −1 not shot this time (same path; RAM-proven in notes/19). |

| L6d | 2026-12-05 | `DCOLYMP\E1184100.BIN`, full Tier 2 set (L6c folded in: hooks 10–17 via entry stubs + gated pool hook), `ddeded0cad3e0fd0…` | **PASS.** L6c was not flashed on its own; L6d adds only hooks 12–13 on top of it and was flashed straight over L6b. User: "all working". Boot is normal, including power-on in Color Creator; Live View and captures complete on the grain/bloom looks. Before shooting, the user switched to an Art Filter and back to Color Creator after the half-press, to switch on the 196 MB pool. Shots `PC050072..83`, all ISO 200. NoiseFilter: Velvia → 0, Portra 400 / Polaroid → −1, CineStill800 → −2, Eterna → 0. **Grain measure:** median high-pass RMS (luma − 5×5 box blur) over the flattest 5 % of 64-px mid-tone tiles. CineStill800 **6.43 / 6.38 / 6.42** (`72`, `75`, `79`) vs **1.81** on L6b (`71`, same look before hooks 10–15 were flashed), i.e. **3.5× more**. Polaroid 4.71 and Portra 400 3.55 (Fine). Non-grain controls: Velvia 1.83 / 1.39, Pan F 1.25, Eterna 0.82. Grain is active at full resolution on the flashed camera. Bloom/halation were not measured separately; the scenes differ. |

| C1 (notes/34) | 2026-12-10 | `DCOLYMP\E1184100.BIN`, L6i1 + 8 inert 32-B markers (sec3 tail control, gaps 2/4/5/6, sec7/8 slot, tail ×2), `a68fc5b4c3030a93…` | **PASS.** Flashed over L6i1: normal boot (Body 4.1 CC, distance bar, photo). Readback (`marker_check.py`): control marker present, all seven gap/slot/tail markers absent (32 × 0xFF), though the updater writes them to flash (mode-0 trace). Empty-space route closed (notes/34 §11–12). **The camera runs L6i1-V0** (L6i1 + inert markers) until the next feature flash. |

**L6 lead (notes/19 §Tier 2 fixes).** With Color Creator selected, the camera boots in SDRAM
Pool Mode 2 (73.75 MB); multi-pass grain + bloom then waits forever in `0x60532634..0x605326df`.
Hook 18 (`pool_mode_hook`, L8) is what selects the 196 MB pool for `mode == 9`, and **every RAM
test had hooks 10–17 and 18 present together**. Splitting 18 off into L8 created an
untested combination. Next: identify which of hooks 10–17 acts before the first half-press
(i.e. without `LOOKS.BIN`) and/or without pool mode 1, then re-cut the groups.

### Pre-flash review of L6a and root cause of L6 (2026-12-05)

**Boot loads block 0 one section at a time** (like upstream's E-P7): `c_start` checks section 1
(`0x60041da2`), then the user start sequence loads sections 2…7 in turn (`0x60196f43`,
`0x60197146`, `0x60197d4c`, `0x60197d76`, `0x60197dfb`, `0x60197e0b`), interleaved with
initialisation. Load index = descriptor-table entry + 1: load 1 = port "sec0" (`.penf`),
2 = sec1 (`.text`), 3 = sec2 (most hook sites), 4 = sec3 (`.tier1`), 5 = sec4 (`.tier2`),
6 = sec5 (`.tier2b`). Loaded bits live in `0xa1c18af8` (read `0x7f` after boot).

**L6 root cause (strong):** every L6 hook jumps from its site into code in a **later-loaded**
section (upstream lesson 5, the OM-3 bootloop): `nr_get` 2→6, `gr_wl` 3→6, `gr_alloc`,
`gr_wl2`, `gr_sel`, `gr_comb`, `job_init` 3→5, `req_mode` 3→4. Any of them running during
boot before its target section loads jumps into unloaded RAM, which fits "shutter sound,
blank LCD". The RAM tests could never see this (code memloaded after boot). `exif` is also
3→5 but only runs at capture (camera-proven L5), so it is the one allowed exception.
`flash_ladder.py` now checks this for every code step: **L3–L5 and L6a pass; L6b–L6d are
blocked** until those hooks' code (or a safe entry stub) sits in a section loaded no later
than its site.

**L6a (pool_mode_hook alone) — cleared:**
- Stock 8 B at `0x60520b34` = `cmp 8,a2; beq 0x60520b6c; cmp 67,a3; beq 0x60520b6c` (i-Enhance /
  scene 67 → `mov 1,d0` = 196 MB pool). The hook = the same plus `cmp 9,a2` (Color Creator).
  `a2` is the Picture Mode (the chain also tests `cmp 100,a2` for Art Filters). No memory
  access, no stack, no calls; only flags, which both targets recompute.
- Load order: site load 3, code `0x601d6fe8` load 1 (loaded first). Callers: the wrapper
  `0x6052060d` (7 call sites: boot + record-mode changes).
- `verify_pool_hook.mjs` (om-emu, image read-only): **133,128 input combinations** (a2 0..511 +
  extremes × a3 0..255 + extremes) — identical branch target and registers as stock for every
  input except a2 = 9, which goes to the 196 MB pool path; zero stack/memory changes.
- All 14 readers of the pool word `0xa1c2baec` are inside the SDRAM pool allocator
  (`0x60532434..0x605327ac`), which is mode-generic. Pool 1 in Color Creator = the stock
  i-Enhance / Art configuration, and ran live after the RAM-test toggle (notes/19).

### Code-space survey for the L6b–L6d entry stubs (2026-12-05)

**Need.** Each of the 8 pipeline hooks needs an entry stub in a section loaded no later than
its site: `btst 0x80,(0xa1c18aff)` (7 B, no register) + `beq` + `jmp real_hook`, then the
original instructions replayed (branches re-encoded) + `jmp resume`. Sizes: `nr_get` 26 B
(site load 2, so the stub must be in load 1–2), `req_mode` 27, `job_init` 30, `gr_alloc` /
`gr_wl` / `gr_wl2` / `gr_sel` 32 each, `gr_comb` 29: **~240 B**. Available: 81 B left in the
sec2 tail after `pool_gate_hook`, ~24 B of the dead ungated `pool_mode_hook` in `.penf`.

**Filler / padding (scanned):** loads 1–3 hold ~123 KB of zero runs, but the large ones are
data tables (they border tables and ASCII strings; e.g. `0x60335ea8` runs into `"CAM_SE…"`),
not safe. True inter-function padding (filler right after an unconditional ret/jmp, ending at
a function start, nothing pointing inside) totals **36 B** in runs of 4–8 B: functions are
packed back to back. A linear-sweep "unreachable code" heuristic is swamped by data decoded as
code (runs of `0xca` = `bra`); dead-code reclamation would need real function boundaries.

**Load-padding lead (em10's technique).** The boot loader gets each section's end from
`0x600420ad` (n → end; n = 2 → `mov 0x603f8800,d0` at `0x600420d7`, constant at `0x600420d9`),
called by the per-section loader `0x6004216d` (DMA + loaded bit) and `0x600421f0`,
`0x6004228c`. Flash is linear: port sec1's source `0x404f7000` + `0x1e0800` ends at
`0x406d7800`, and the gap's bytes follow up to sec2's source `0x406f0000` (same 100 KB as the
RAM gap). Raising that one constant (e.g. to `0x603fa000`) would make the boot copy load the
first part of the gap as part of load 2, which is enough for every stub and the plugin layer.
It is a **boot-loader edit** (highest risk: a mistake there may stop boot before the SD updater
can run), with em10-fw's E-M10 as the only precedent. If pursued: its own probe step (constant
change + a data marker in the newly loaded range, no code), after reading every user of
`0x600420ad` and the DMA's length/alignment rules.

**Found: debug-shell help texts (2026-12-05).** A full reference map (every 32-bit value at
every byte offset of the image, both aliases, plus all hex/decimal immediates and branch
targets in the disassembly) shows the long U_SHELL help strings in loads 1–3 are referenced
**only at their start**, by `mov <str>,a0; call 0x60023043` (the firmware's print function),
with nothing pointing inside. Truncating such a string (an early NUL; no `%` left) frees the
rest of it; the only effect is a shorter help message in the hidden debug shell. Reclaimable
(strings ≥ 60 B, start-only references): **load 1 ≈ 10.4 KB, load 2 ≈ 12.9 KB,
load 3 ≈ 14.1 KB**. The full, stricter candidate list (every reference a print call, no aligned pointer inside) is [notes/28](28-code-caves.md), regenerated by `tools/find_caves.py`. Picks:
- `0x605f62eb` `"avm debug print tools …"` (999 B, load 3; printed by the `avm` help handler
  `0x60486dbd`): the 7 load-3 stubs (~214 B) and room for the plugin layer (388 B).
- `0x603b9e7c` `"api dbghist size <val> -- resize call history …"` (115 B, load 2; printed at
  `0x602c9edc`): the `nr_get` stub (26 B, site load 2).

Build rule for a reclaimed string: the stock bytes must match exactly, its start may be
referenced only by the known print sites, nothing may point inside (re-scanned at build), and
the kept prefix must contain no `%`.

### Entry stubs implemented (2026-12-05) — L6b–L6d cleared

- `.stub3` (214 B, 7 stubs) at `0x605f62f0` in the reclaimed `avm` help string (load 3);
  `.stub2` (26 B, `nr_get`) at `0x603b9e84` in the reclaimed `api dbghist` help string
  (load 2). The strings are truncated to `"avm
"` / `"api
"` + NUL. The build checks the
  stock string bytes and that the print site loads exactly that start; `flash_ladder.py`
  re-scans the stock image (every byte offset, both aliases): 0 pointers into the freed
  parts, both starts still referenced.
- Each stub: `btst 0x80,(0xa1c18aff)` (LOOKS.BIN pointer top byte) → 0: replay the site's
  original instructions (branches re-encoded) and resume stock; set: `jmp` to the real hook
  (all sections are loaded by then). `req_mode` therefore no longer changes REQ before the
  looks load (it only mattered for promoted jobs, which need the pack).
- `verify_stubs.mjs` (image read-only): per hook 3,072 cases (edge values around each
  compare constant + random registers/memory): **stock-equivalent exit pc, registers, flags
  and memory before LOOKS.BIN, 8/8**; with the pack set the real hook is reached with all
  registers intact, 8/8. Flags after the `nr_get` getter call are dead in stock (only moves,
  then `clr d1`), so the stand-in getter returns fixed flags.
- Load-order audit now decodes each site's real jump target: **L0–L6d cleared**; port suite
  122/122 (new pre-LOOKS `req_mode` check), plugin 24/24, pool hook equivalence PASS.
- L6b–L6d hook sets are unchanged from the failed L6 apart from the stubs and the pool gate.

### Can om-emu reproduce the L6 hang? No (2026-12-05)

om-emu supports the E-M5 II (`--model E118`, reaches the shooting screen). Run from a
Windows-patched copy (its CLIs build paths with `URL.pathname`, which breaks on Windows; the
local checkout is untouched) with the firmware unpacked from the local official `.BIN`:
- Stock and the exact L6 main block (`--main block0.decoded.bin`, 177 patches / 5,628 B) both
  boot to completion in the emulator.
- `--loaded on` is refused for E118: the lab has no model of this body's section loader, so the
  staged loading behind the suspected cause is not emulated.
- A pc trace over a full start-up + 8 s: the HLS site hit 4 times; **none of the 8 L6 hook sites
  and not the pool-init site (`0x60520b34`) ran at all**. The lab stands in for the camera
  application, CPU2 and much of record-mode set-up (`S-CAMAPP`, `S-CPU2`, …), which is exactly
  where those hooks live, so it can neither reproduce nor rule out the hang.

### L6a v2: gated pool hook (2026-12-05)

Requested before flashing: make hook 18 a no-op during boot. `pool_gate_hook` (31 B at
`0x6068f790`, sec2 free tail = same load section as the site) replays the stock
`cmp 8,a2 / cmp 67,a3` branches and adds Color Creator only when `btst 0x80,(0xa1c18aff)` finds
the `LOOKS.BIN` pointer set (top byte `0xa1..`; `.bss` is cleared at boot). So power-on takes
the stock path exactly; the 196 MB pool arrives through the stock record-mode-change path
(Picture Mode toggle after the half-press), the same path as switching to i-Enhance or an Art
Filter. The ungated `pool_mode_hook` stays in `.penf`, unreferenced, so sec0 is unchanged.

- `verify_pool_hook.mjs`: **pack pointer 0 → identical to stock for all 133,128 inputs incl.
  Color Creator**; pack pointer set → identical except Color Creator → `0x60520b6c`; no
  stack/memory change in either state.
- `verify_om_emu.mjs` 121/121 (new boot-state check), plugin layer 24/24.
- Ladder: L0–L6a cleared; L6b–L7 blocked by the load-order audit.

**Settled by L1b:**
- The E-M5 II SD updater writes patched main-only packages. **LED: ~20 s solid, then ~2 Hz
  blink = written** (matches upstream's camera-proven E-P7 reading). L0 and L1 were very
  likely written too; L1's marker just sat in memory that boot never fills.
- Boot loads every section **free tail** (`T0`–`T5` == stock, and the L1b sec2 marker came
  back), but **not the gaps between sections**. This corrects notes/02 and notes/06 ("one
  contiguous DMA, gaps included"): the gap RAM holds whatever DRAM held (`0xFF` with decayed
  bits).
- **Consequence:** `.plug` (388 B at `0x60404010`) only works when `memload`ed (notes/22 live
  test 2). A flashed L7 would jump into uninitialised DRAM. L7 stays **blocked** until `.plug`
  moves into boot-loaded space (free section-tail space left: ~120 B, mostly the 112 B sec2
  tail, so this needs new code space or a smaller plugin layer).

**Reading of L1 (before L1b).** Upstream saw the same "solid, then blink" for a file that had certainly been
rejected (SD_REJECT.md) and only settled it with a visible probe, so the LED alone does not prove
a write. With the marker in the gap, two explanations fit: (a) L1 was not written (gap loaded
from a still-stock flash), or (b) L1 was written but the gap is not loaded. **L1b** puts one
marker in the unused **sec2 free tail** (`0x6068f7c0`, proven boot-loaded by `T2`) and one in
the gap again, under the L0 file name `E1184100.BIN`:

| sec2 marker | gap marker | Conclusion |
|---|---|---|
| present | present | writes work; gap is loaded |
| present | absent | writes work; gap not loaded, so `.plug` must move into loaded space |
| absent | absent | patched packages are not being written: stop and investigate the updater path |

**L7 (plugin layer) is parked (2026-12-05).** It adds no visible feature today: the API has one call (`api_prop_get`) and no image hook, and the only plugin is the notes/22 "hello" test. Everything visible ships in L6e, the current complete build. To revive it: move `.plug` (388 B) out of the gap (L1b proved the gap is not boot-loaded), for example to the 651 B left after `.ap` in the reclaimed `avm` string (`0x605f6435..0x605f66c0`), then re-run the emulator suites, a RAM test and a flash. Only worth it once a real plugin needs an image hook and a larger API.
L3–L6 use only section free tails (`T0`–`T5` proven loaded) and are unaffected.

Stock firmware backups (gitignored): `firmware/STOCK_EM5II_4.1_DO_NOT_DELETE/` in the main
checkout (full official package moved off the card + main-only restore + README).

**Stop rule:** any boot problem, freeze, or wrong behaviour → flash the restore
(`E1184100.BIN`) at once, record what happened, and bisect from the last good step.
**E-M5 II-specific risk:** the SD updater lives in main and runs after boot (notes/09). SD
recovery from a camera that does not boot is **unproven on this body** (the E-P7 recovered
once). The ladder is ordered so that each code step adds as little new pre-shot code as
possible, and boot-time code comes last.

### External review of L6d (2026-12-05)

A second agent reviewed the flashed L6d package and the photos. Its findings and what was done:

- **Patch matches the RAM test:** L6d differs from the RAM-tested image only in 12 places
  (9 re-routed sites, `.stub3`, `.stub2`, `.pool`). Every stub replays its site's stock
  instructions exactly when `LOOKS.BIN` is not loaded. **Agreed.** This byte diff is now a
  `flash_ladder.py` check (Per-step verification, item 2). It replaces the earlier comparison
  with a fresh plugin-free build (commit `51efd2b`), which only compared the build with itself.
- **L6c was skipped** on the camera (L6b → L6d). Recorded in the camera log. L6d passed, so
  nothing to undo, but it broke the one-group-per-flash rule.
- **Power-on in Color Creator, before the pool change:** until Picture Mode changes after the
  first half-press, the pool is the stock 73.75 MB. The job setup then skips grain and glow, but
  `nr_get_hook` still overrides NoiseFilter: it checks only that `LOOKS.BIN` is loaded and the
  look's grain field, not the pool. **A Fine/Film look shot straight after power-on comes out
  with NR Low/Off and no grain.** Confirmed in `cc_stub.s`. Workaround: change Picture Mode
  once after the first half-press (README). Candidate fix: `nr_get_hook` also requires pool word
  `0xa1c2baec == 1`. This is a change to a hook body, so it needs a RAM test, then its own flash step.
- **First-shot race (low priority):** if the first press goes straight to a capture,
  `LOOKS.BIN` can finish loading during that job. The job constructor's stub then took the stock
  path (no `job[12]` promotion, no cached hue/vivid), but later stubs see the pack pointer set and
  enter `t2_job_grain`, which reads the cached look fields without checking `job[12]`. Normally the
  stock path skips those hooks for that job, so this is probably harmless, and it predates the
  stubs (same in the RAM test). Candidate fix: `t2_job_grain` requires `job[12] == 1`. It could
  be RAM-tested and flashed in the same step as the NR fix.


## L6f: custom-firmware marker (2026-12-05)

Goal: Setup › Firmware shows the body runs modified firmware. The screen's builder
(`0x60c77fcb`) fills a GUI block: four 74-B row labels, then 4-wchar version fields at
`+300/+308/+316/+324` (`L"%X.%X"`, `0x60f5887e`). Its view (`0x60c1964f`) hands each field to the
text setter `0x60bf4071` (a0 widget, a1 wide string; it heap-copies any length).

- **First try, label only** (data: Body descriptor `0x60f58800` → kind 5 ASCII "Caduceus"):
  RAM test showed "Caduceus" in place of "Body". The user wanted "Body" kept and the value marked.
- **Second try, `4.1 Caduceus`:** the value box shows at most **6 characters**, so it was cut off.
- **Final, `4.1 CC`:** `fw_val` copies the field (≤ 4 wchars) into a stack buffer, appends `" CC"`,
  calls the stock setter. An empty or null value passes through. `verify_fwver.mjs` 7/7.
  RAM test on the L6e camera (blocks `Y1` = `.fwv`, then `Y2` = call site; pre-load dumps equal
  L6e): **"Body 4.1 CC"**, other rows normal. Same method as upstream `patches/fw_version`.
