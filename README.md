# Caduceus Film Looks for the Olympus OM-D E-M5 Mark II (fw 4.1)

**Based on [Caduceus for the Olympus PEN E-P7](https://github.com/cakelesscoder/caduceus-ep7) by cakelesscoder (`github.com/cakelesscoder/caduceus-ep7`, Apache-2.0).**

This project brings Caduceus's interchangeable **`LOOKS.BIN` (v3 & v4)** film simulation engine to the **Olympus OM-D E-M5 Mark II** (body `0x1180`, firmware `4.1`, TruePic VII) — allowing unmodified look packs exported directly from the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)** to run natively through the E-M5 II's **Color Creator** dial.

> [!WARNING]
> **Experimental reverse-engineering project. Use at your own risk.**
> This repository contains **no** Olympus / OM Digital Solutions firmware binaries and **does not flash a camera automatically**. All on-device verification so far was performed strictly in **volatile RAM** via stock `U_SHELL` (reverted by powering off). Flashing modified firmware can crash, freeze, or brick your camera — provided "as is" without warranty (see [LICENSE](LICENSE), sections 7–8).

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

### How It Works on the Camera (`Color Creator` Dial, `Fn2`)
- **Colour Mode (`Vivid = -3..+3`, default `0`):**
  - **Slot `0`:** **100% stock Color Creator** (never lost).
  - **Slots `1..29`:** **Caduceus looks `0..28`** from `C:\E118MOD\LOOKS.BIN` — a 1:1 fit for all **29 colour film simulations** in Caduceus Standard 1.3 (`Velvia` on 1, `Astia` on 2, `Cl. Chrome` on 3, `Classic Neg` on 4, …, `Portra 400` on 10, `CineStill800` on 14, `Faux IR` on 16, `Agfa Vista` on 23, `Polaroid` on 27, `Atrophy` on 29). Custom `class == 1` mono looks placed in Slots `1..29` also render as true monochrome.
- **B&W Film Mode (`Vivid = -4`, rear dial all the way down):**
  - Unlocks **10 classic Caduceus B&W film stocks** on Slots `01..10`: `Acros` (Green filter, Fine grain), `Tri-X 400` (Yellow, Film grain), `HP5 Plus` (Neutral, Film grain), `Pan F 50` (Yellow), `T-Max 100` (Neutral), `SFX 200` (Red, Film grain), `Delta 3200` (Neutral, Film grain), `Red Contrast` (Red, Fine grain), `Sepia Print` (Neutral + warm darkroom split toning, Fine grain), and `Cyanotype` (Yellow + Prussian blue split toning).
  - Turning `Vivid` back up one click returns immediately to Colour Mode.
- **Zero stock Picture Modes lost:** `i-Enhance`, `Vivid`, `Natural`, `Muted`, `Portrait`, `Monotone`, and all Art Filters remain bit-identical to stock.
- **Live On-Screen Names & EXIF:**
  - Color Creator wheel bottom bar displays **`"01: Velvia"` .. `"29: Atrophy"`** (or **`"BW 01: Acros"` .. `"BW 10: Cyanotype"`** on `Vivid = -4`), reverting to stock `"Quit [MENU]"` on Slot `0`.
  - Super Control Panel (`OK`) and Picture Mode menu display the active look name.
  - JPEG/ORF EXIF stamps `ImageDescription` (`0x010E`) = `<name>` and `UserComment` (`0x9286`) = `Caduceus <name>`.

### Static Architecture (`cc_profiles/`)
No executable code is loaded from the SD card in the flashed build and no instructions are self-modified at runtime (see [`notes/18-independent-review.md`](notes/18-independent-review.md); the optional `PLUGIN.BIN` layer of [`notes/22`](notes/22-sd-patch-loader.md) is RAM-test only and not on the flash path). All code/tables live in boot-loaded space: the five verified, zero-reference `0xFF` section free tails, the sec2 tail, and freed debug-shell help strings:

| Section | Free Tail Range | Used / Cap | Contents |
|---|---|---|---|
| `sec0` (`.penf`) | `0x601d6c54..0x601d7000` | `940 / 940 B` | Relocated PEN-F 3.1 12-sector builder (injected locally at build time) + 10 B&W film presets (`bw_table` + `bw_expand`) + the original ungated `pool_mode_hook` (kept, no longer referenced) |
| `sec1` (`.text`) | `0x603f8128..0x603f8800` | `1,752 / 1,752 B` | `LOOKS.BIN` v3/v4 half-press loader, CRC-32, shared `find_look`, H/S/L & split-tone LUTs, WB hooks, 3×3 matrix engine, `req_mode_hook`, Tier 1 trampolines |
| `sec3` (`.tier1`) | `0x60a5f3b0..0x60a5f800` | `1,100 / 1,104 B` | v4 Base Tone Curve, 10-bit RGB Split Toning, Per-Look Tone Curve (H/S/M spline + Blacks/Whites cubic remap) |
| `sec4` (`.tier2`) | `0x60fe2200..0x60fe2800` | `1,536 / 1,536 B` | EXIF look name, SCP/Menu OSD, Color Creator wheel live OSD, Job Init (`Hue/Vivid` cache + SDRAM pool & LV guards + Soft Focus `0x80`), Grain alloc/WL2/selector, Combiner 36 Film Grain & Combiner 11/12 Bloom/Halation/Clarity |
| `sec5` (`.tier2b`) | `0x61123ea0..0x61124000` | `348 / 352 B` | B&W linear-RGB channel mixer (`cc_mtx_mono`), Grain Block-1 worklist hook, Grain-aware Noise Filter override, halation/bloom tint table |
| `sec2` (`.pool`) | `0x6068f790..0x6068f800` | `31 / 112 B` | `pool_gate_hook`: gated SDRAM pool hook (stock at boot; 196 MB after `LOOKS.BIN` + a Picture Mode change) |
| `sec2` (`.stub3`) | `0x605f62f0..0x605f63c6` | `214 / 994 B` | 7 pipeline entry stubs, in the **freed `avm` debug-shell help string** (see below) |
| `sec1` (`.stub2`) | `0x603b9e84..0x603b9e9e` | `26 / 107 B` | `nr_get` entry stub, in the **freed `api dbghist` debug-shell help string** |

### Freed Code Space: Debug-Shell Help Strings

The five free tails above are full, and the flash ladder showed two hard rules for anything flashed (see [`notes/23-flash-ladder.md`](notes/23-flash-ladder.md)):
- **Boot loads block 0 one section at a time** (user start `0x60196f43 … 0x60197e0b`), and **only the section ranges**: a marker flashed in the gap between sections never reached RAM (canary L1b). A hook must only jump to code in its own or an earlier-loaded section; the first pipeline flash (L6) broke this and hung Live View at boot.
- **No code may store into the loaded image** (upstream E-P7 lesson; our first `PATCH.BIN` loader crashed this way).

The firmware packs its functions back to back (36 B of real padding in boot loads 1–3), and its large zero runs are data tables. The usable space is in the **hidden U_SHELL debug-shell help texts**: each long help string is referenced **only at its start**, by `mov <string>,a0; call 0x60023043` (the firmware's print routine, 3,133 call sites), and nothing points into its body. Shortening the string with an early NUL frees the rest; the only visible effect is a shorter help message in a debug shell that ordinary users never see.

- **Found with a full reference map:** every 32-bit value at every byte offset of the image (both the `0x6…` cached and `0xa…` uncached aliases) plus every hex/decimal immediate and branch target in the disassembly. Strings ≥ 60 B referenced only at their start: **≈ 10.4 KB in load 1, ≈ 12.9 KB in load 2, ≈ 14.1 KB in load 3**.
- **In use:** `"avm debug print tools …"` (`0x605f62eb`, 999 B, load 3; printed by `0x60486dbd`) → kept as `"avm\n"`, holds the 7 load-3 stubs. `"api dbghist size <val> …"` (`0x603b9e7c`, 115 B, load 2; printed at `0x602c9edc`) → kept as `"api\n"`, holds the `nr_get` stub (its site is in load 2).
- **Checked at every build:** `build_and_patch.py` requires the exact stock string bytes and that the print site loads exactly that start; `flash_ladder.py` re-scans the stock image for any pointer into the freed parts (0 found) and that both starts are still referenced.
- **Entry stubs:** each pipeline hook site now jumps to a small stub placed here. It tests the `LOOKS.BIN` pointer's top byte (`btst 0x80,(0xa1c18aff)`, no register; `.bss` is 0 at boot): before the looks load it replays the site's original instructions and continues stock; after the half-press, when every section is loaded, it jumps to the real hook. `verify_stubs.mjs` checks all 8 against stock (3,072 cases each, image read-only).

Runtime state is strictly **5 bytes** of verified zero-reference uncached `.bss` (`0xa1c18afb` latch, `0xa1c18afc` `pack_ptr`) plus one `8,192 B` uncached `scheap_phyalloc` buffer (`LOOKS.BIN` + split-tone cache + two alternating `3 × 512 B` RGB gamma slots + OSD UTF-16LE buffers + 10 immutable 64-B B&W preset records at `P+6400..7039`).

### Static Hook Map (E-M5 II 4.1, base `0x60021020`)

| # | Site | Role | Status |
|---|---|---|---|
| 1 | `0x606cd4a8` | `HLS_EVENT` half-press loader (`C:\E118MOD\LOOKS.BIN` v3 & v4 + `bw_expand`) | **Camera-tested (RAM)** |
| 2 | `0x6062cbe0` | Color Creator chroma curve neutralize (`0x605fd9d9`) | **Camera-tested (RAM)** |
| 3 | `0x604df2b6` | 12-sector H/S/L selector (PEN-F builder + Caduceus v0.36.1 H/L) | **Camera-tested (RAM)** |
| 4a–b | `0x604e3a5d`, `0x604e3bd6` | Per-look WB shift (`A-B`, `G-M`) + strip Color Creator 30-step WB tint | **Camera-tested (RAM)** |
| 5 | `0x604e0304` | v4 3×3 colour matrix (`N = L · M`) + B&W linear-RGB channel mixer (`N = W · M`) | **Camera-tested (RAM)** |
| 6 | `0x604de05f` | v4 Base Tone Curve (`standard..flat/log`) + 10-bit RGB Split Toning | **Camera-tested (RAM)** |
| 7 | `0x604e036d` | Per-look Tone Curve (H/S/M spline + Blacks/Whites cubic remap) | **Camera-tested (RAM)** |
| 8 | `0x60537de4` | EXIF `ImageDescription` (`0x010E`) & `UserComment` (`0x9286`) look name | **Camera-tested (RAM)** |
| 9 | `0x60bc57e0` | Global OSD `GetString` (SCP & Picture Mode look name) | **Camera-tested (RAM)** |
| 9b | `0x60c77556` | Screen 129 Color Creator wheel live bottom-bar label (`"01: Velvia"` / `"BW 01: Acros"`) | **Camera-tested (RAM)** |
| 10–13 | `0x604ae733`, `0x604ad605`, `0x604e35d3`, `0x604d2406` | Hardware Film Grain (`0x8001` tile, Combiner 35 Fine / 36 Film) + Combiner 11/12 Bloom / Red Halation / Amber Bloom / Clarity | **Camera-tested (RAM)** |
| 14–15 | `0x604a9ff7`, `0x604ad9b7` | Job ctor Hue/Vivid pre-cache + `job[12]=1` SDRAM-pool & LV guards + Soft Focus `0x80` + Block-2 composable Grain+Bloom worklist | **Camera-tested (RAM)** |
| 16 | `0x6023fb30` | Grain-aware Noise Filter override (Fine → Low `-1`, Film → Off `-2`) | **Camera-tested (RAM)** |
| 17 | `0x604ab138` | `req_mode_hook`: keeps `REQ[8..9] = 0` for `mode == 9` so Art-Filter LUTs stay bypassed while `job[12] = 1` runs Block 2 | **Camera-tested (RAM)** |
| 18 | `0x60520b34` | `pool_gate_hook` (sec2 tail): selects TruePic VII `196.65 MB` SDRAM Pool Mode `1` (`0xa1c2baec`) for `mode == 9` once `LOOKS.BIN` is loaded, on the next Picture Mode change; stock at boot | **Camera-tested (flash, L6a)** |

### Verification Status
- **Offline real-ISA MN103 emulation ([`cc_profiles/verify_om_emu.mjs`](cc_profiles/verify_om_emu.mjs)):** **`122/122 PASS`** using `om-emu` with the entire firmware mapped `K_ROM` (read-only) against unmodified official `LOOKS.BIN` v4 (`v0.36.1`) and v3 (`v0.33a`) — covering loader frames & CRC rejections, 12-sector H/S/L, 3×3 matrices, WB shifts, all 7 base curves, split toning, tone curves, Live View idempotence, EXIF, SCP/Menu & Wheel OSD, all 10 B&W linear-RGB mono presets (`R == G == B` bit-exact), hardware grain combiners 35/36, composable Grain+Bloom/Halation/Clarity combiners 11/12, grain-aware Noise Filter, the gated pool hook in both boot and post-half-press states, and SDRAM-pool / Live View fail-safe guards. `verify_stubs.mjs` and `verify_pool_hook.mjs` check the entry stubs and the pool hook against stock exhaustively.
- **On-device zero-flash RAM verification (real E-M5 II 4.1):** **100% of Tier 0, Tier 1, and Tier 2 verified live on real hardware** (full log and quantitative JPEG analysis in [`notes/19-caduceus-on-device-verification.md`](notes/19-caduceus-on-device-verification.md)) — including Wheel OSD, EXIF, B&W Mono (`R == G == B`), Grain-aware NR (`0 / -1 / -2`), Hardware Fine/Film Grain, Red Halation (`CineStill800`), Amber Bloom (`Polaroid`), Clarity (`Atrophy`), and clean Live View across all modes.

---

## 3. Build, Verify & Zero-Flash RAM Test

### Prerequisites
1. Official decoded firmware binaries placed locally (gitignored — never committed):
   - `em5ii_4.1/00_0100_40300020.decoded.bin` (E-M5 II 4.1, SHA-256 prefix `ecd9603c`, base `0x60021020`)
   - `penf_3.1/00_0100_403a0020.decoded.bin` (PEN-F 3.1, SHA-256 prefix `a2eb1d1f`, base `0x60021020`)
2. `mn10300-elf-as` / `mn10300-elf-ld` toolchain, Python 3.10+, and Node.js 20+.

### Assemble, Patch & Verify Offline
```bash
# 1. Assemble and link cc_stub.s into sec0/sec1/sec3/sec4/sec5 free tails
mn10300-elf-as cc_profiles/cc_stub.s -o cc_profiles/build/cc_stub.o
mn10300-elf-ld -T cc_profiles/em5ii_cc.ld cc_profiles/build/cc_stub.o -o cc_profiles/build/cc_stub.elf
mn10300-elf-objcopy -O binary -j .text cc_profiles/build/cc_stub.elf cc_profiles/build/cc_stub.bin

# 2. Splice PEN-F builder + 20 static hook sites into a local copy of E-M5 II 4.1 main
python cc_profiles/build_and_patch.py \
  --image em5ii_4.1/00_0100_40300020.decoded.bin \
  --penf  penf_3.1/00_0100_403a0020.decoded.bin \
  --elf   cc_profiles/build/cc_stub.elf \
  --blob  cc_profiles/build/cc_stub.bin \
  --out   cc_profiles/build/00_0100_40300020.cc.patched.bin \
  --manifest cc_profiles/build/manifest.json

# 3. Run real-ISA om-emu verification (120/120 checks against Caduceus v0.36.1 LOOKS.BIN)
node cc_profiles/verify_om_emu.mjs

# 4. Stage zero-flash RAM-only SD test files (PARAMDT/, E118MOD/LOOKS.BIN, 23 512-B slices)
python cc_profiles/make_ram_test_files.py --looks caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN
```

### Make Your Own Looks
1. Open the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)**, choose or edit up to 29 colour looks, and export **`LOOKS.BIN`** (v3 or v4 — upstream E-M5 II target PR open at [`cakelesscoder/caduceus-ep7#74`](https://github.com/cakelesscoder/caduceus-ep7/pull/74)).
2. Copy `LOOKS.BIN` to **`E118MOD/LOOKS.BIN`** on your SD card.
3. Power on, **half-press the shutter once**, open **Color Creator** (`Fn2` + dial), and spin Slots **1–29** (Slot **0** = stock Color Creator; **Vivid `-4`** = 10 B&W film stocks on Slots **1–10**).

### Zero-Flash RAM Testing Over Wi-Fi (`U_SHELL`)
See [`cc_profiles/ON_DEVICE_TEST_PLAN.md`](cc_profiles/ON_DEVICE_TEST_PLAN.md) and [`cc_profiles/ushell.py`](cc_profiles/ushell.py) (guarded telnet client that blocks `flash`/`format`/`rm`/`rmdir`/`umount` and handles E-M5 II's CRLF + single-connection `WIFI WSHELL` quirks). When testing volatile RAM slices, toggle Picture Mode away from Color Creator and back once after `U_SHELL` loads all 23 slices so `pool_mode_hook` activates the `196.65 MB` TruePic VII SDRAM pool (`0xa1c2baec = 1`). Powering off reverts volatile RAM to 100% stock firmware.

---

## 4. Next Steps & Permanent Firmware Loader

The features above were first verified in volatile RAM over Wi-Fi `U_SHELL`. They are now being flashed **one feature group at a time** on branch `sd-patch-loader`, following upstream Caduceus's incremental rules. Full record: [`notes/23-flash-ladder.md`](notes/23-flash-ladder.md).

### Flash Ladder (main-only SD update, `DCOLYMP/E1184100.BIN` + `OK + Power`)
Every step is built and checked by [`cc_profiles/flash_ladder.py`](cc_profiles/flash_ladder.py) before it goes near the camera: region/stock-site audit, byte equality with the RAM-tested image, container round trip, **restore file == official block 0**, the camera's **own updater validator run in om-emu** (accepts; corrupted copies rejected `0x3211` / `0x3202`), static store audit, **boot load-order audit**, and the freed-string audit. It writes an update file only with `--emit Lk --i-understand-brick-risk`.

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
| L7 | plugin layer | parked (no visible feature yet; its code would also need to move out of the unloaded gap) |

The SDRAM pool hook is gated: stock picks the pool at power-on, before `LOOKS.BIN` loads. Since L6e the first half-press in Color Creator makes the same call stock makes on a Picture Mode change, so grain / bloom get their 196 MB pool with no extra step (notes/24). Powering on in another mode and switching to Color Creator later uses the stock switch. Stock firmware is backed up locally under `firmware/STOCK_EM5II_4.1_DO_NOT_DELETE/` (gitignored).

### Other Planned Work
- **Upstream Control Panel support:** Follow [`cakelesscoder/caduceus-ep7#74`](https://github.com/cakelesscoder/caduceus-ep7/pull/74) so users can select **Olympus E-M5 Mark II** directly in the shared Caduceus Control Panel and export `E118MOD/LOOKS.BIN`.
- **Drop PEN-F binary build dependency:** Replace the build-time relocated PEN-F 3.1 12-sector table builder (`sec0`) with a clean-room MN103 routine so local builds only require E-M5 II `4.1` stock firmware.
- **One-command RAM test launcher:** While permanent flash validation is in progress, streamline the volatile-RAM Wi-Fi `U_SHELL` load sequence into a single scripted command for repeat testing.

---

## 5. Repository Layout

- **`cc_profiles/`** — Caduceus-compatible assembly stub, linker script, patcher, real-ISA `om-emu` verifier (`122/122`), RAM-only slice generator, and guarded `U_SHELL` client; flash-ladder builder and checks ([`flash_ladder.py`](cc_profiles/flash_ladder.py)), the camera-updater validator harness ([`verify_updater.mjs`](cc_profiles/verify_updater.mjs)), entry-stub and pool-hook equivalence checks ([`verify_stubs.mjs`](cc_profiles/verify_stubs.mjs), [`verify_pool_hook.mjs`](cc_profiles/verify_pool_hook.mjs)), and the RAM-only SD plugin layer check ([`verify_plugin.mjs`](cc_profiles/verify_plugin.mjs)).
- **`encode/`** — OE firmware container round-trip encoder (requires explicit `--i-understand-brick-risk` to emit any update file).
- **`notes/`** — Reverse-engineering notes, independent audit ([`notes/18-independent-review.md`](notes/18-independent-review.md)), live hardware verification results ([`notes/19-caduceus-on-device-verification.md`](notes/19-caduceus-on-device-verification.md)), upstream Control Panel PR blueprint ([`notes/20-upstream-caduceus-pr.md`](notes/20-upstream-caduceus-pr.md)), the SD plugin layer ([`notes/22-sd-patch-loader.md`](notes/22-sd-patch-loader.md)), and the flash ladder with its camera log, boot load order and freed code space ([`notes/23-flash-ladder.md`](notes/23-flash-ladder.md)).
- **`archive/legacy-plugin-master` branch** — Archived earlier runtime-patching `stub/` + `plugin/` prototype.

---

## 6. Credits & License

- **Upstream groundwork:** **[Caduceus for the Olympus PEN E-P7](https://github.com/cakelesscoder/caduceus-ep7)** by **cakelesscoder** (`github.com/cakelesscoder/caduceus-ep7`, Apache-2.0) — `LOOKS.BIN` v3/v4 format, Caduceus Control Panel, 12-sector H/S/L tables (incl. v0.36 `#63`), WB shift, v4 3×3 colour matrix & base curve design, split toning, tone ends, bloom/halation/clarity weights, grain-aware NR, and B&W film presets.
- **Original inspiration:** **[u/fischgurke](https://www.reddit.com/user/fischgurke/)** and the PEN-F HSL firmware mod that showed an Olympus body could get in-camera HSL editing.
- **[`fishcu/oly_fw_analysis`](https://github.com/fishcu/oly_fw_analysis)** (Apache-2.0) — PEN-F HSL discovery, OE container tools, and MN103 firmware research.
- **[`harshmandan/em5ii-fw`](https://github.com/harshmandan/em5ii-fw)** (Apache-2.0) — E-M5 II 4.1 `COLOR_TABLE` and stage-list research.
- **Earlier Olympus firmware researchers:** LightSnowDev, Altsoph/mx3 (CHDK forum), the DVXuser and Personal View Olympus threads, and iKenndac.
- **Community film recipes & look inspirations** (via Caduceus `docs/LIBRARY_V1.md`): **[Gx]Ace** (Casey Cavanaugh, [gxace.com](https://gxace.com) — *Atrophy*), **Osan** (*Classic Cuban Neg*), **GarethB** (*Kodachrome 25*, mu-43.com), and **om-recipes.com** contributors.
- **`om-emu`** — Real-ISA MN103/AM33 emulator core used for offline verification.

Released under the **[Apache License 2.0](LICENSE)** (see also **[NOTICE](NOTICE)**). No Olympus / OM Digital Solutions firmware is included or redistributed.

*"Olympus", "OM-D", "PEN", "OM SYSTEM", and film stock names are trademarks of their respective owners. Not affiliated with OM Digital Solutions, Fujifilm, or Kodak.*
