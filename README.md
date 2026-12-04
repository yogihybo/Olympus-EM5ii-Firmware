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
No executable code is loaded from the SD card and no instructions are self-modified at runtime (see [`notes/18-independent-review.md`](notes/18-independent-review.md)). All code/tables live in five verified, zero-reference loaded `0xFF` section free tails:

| Section | Free Tail Range | Used / Cap | Contents |
|---|---|---|---|
| `sec0` (`.penf`) | `0x601d6c54..0x601d7000` | `940 / 940 B` | Relocated PEN-F 3.1 12-sector builder (injected locally at build time) + 10 B&W film presets (`bw_table` + `bw_expand`) + `pool_mode_hook` |
| `sec1` (`.text`) | `0x603f8128..0x603f8800` | `1,752 / 1,752 B` | `LOOKS.BIN` v3/v4 half-press loader, CRC-32, shared `find_look`, H/S/L & split-tone LUTs, WB hooks, 3×3 matrix engine, `req_mode_hook`, Tier 1 trampolines |
| `sec3` (`.tier1`) | `0x60a5f3b0..0x60a5f800` | `1,100 / 1,104 B` | v4 Base Tone Curve, 10-bit RGB Split Toning, Per-Look Tone Curve (H/S/M spline + Blacks/Whites cubic remap) |
| `sec4` (`.tier2`) | `0x60fe2200..0x60fe2800` | `1,536 / 1,536 B` | EXIF look name, SCP/Menu OSD, Color Creator wheel live OSD, Job Init (`Hue/Vivid` cache + SDRAM pool & LV guards + Soft Focus `0x80`), Grain alloc/WL2/selector, Combiner 36 Film Grain & Combiner 11/12 Bloom/Halation/Clarity |
| `sec5` (`.tier2b`) | `0x61123ea0..0x61124000` | `348 / 352 B` | B&W linear-RGB channel mixer (`cc_mtx_mono`), Grain Block-1 worklist hook, Grain-aware Noise Filter override, halation/bloom tint table |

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
| 18 | `0x60520b34` | `pool_mode_hook`: selects TruePic VII `196.65 MB` SDRAM Pool Mode `1` (`0xa1c2baec`) for `mode == 9` (preventing multi-pass Grain+Bloom pool exhaustion) | **Camera-tested (RAM)** |

### Verification Status
- **Offline real-ISA MN103 emulation ([`cc_profiles/verify_om_emu.mjs`](cc_profiles/verify_om_emu.mjs)):** **`120/120 PASS`** using `om-emu` with the entire firmware mapped `K_ROM` (read-only) against unmodified official `LOOKS.BIN` v4 (`v0.36.1`) and v3 (`v0.33a`) — covering loader frames & CRC rejections, 12-sector H/S/L, 3×3 matrices, WB shifts, all 7 base curves, split toning, tone curves, Live View idempotence, EXIF, SCP/Menu & Wheel OSD, all 10 B&W linear-RGB mono presets (`R == G == B` bit-exact), hardware grain combiners 35/36, composable Grain+Bloom/Halation/Clarity combiners 11/12, grain-aware Noise Filter, `pool_mode_hook`, and SDRAM-pool / Live View fail-safe guards.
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

Everything above is **live-verified on real E-M5 II 4.1 hardware in volatile RAM only** (loaded over Wi-Fi `U_SHELL` telnet; powering off reverts the camera to 100% stock). **No permanent flashable firmware release has been emitted yet.**

### What Is Required for a Permanent (Flash) Install
Because all 20 hooks and 5 code sections are static in ROM, a permanently flashed build will load Caduceus automatically at boot — including the `196.65 MB` SDRAM pool (`pool_mode_hook`) with no Wi-Fi `U_SHELL` session and no manual Picture Mode toggle.

The container encoder ([`encode/repack.py`](encode/repack.py)) already round-trips the patched Block 0 image (`00_0100_40300020.cc.patched.bin`) cleanly back into the Olympus OE container format (`sum32` checksums verified, changes strictly localized to Block 0). Before publishing any permanent flash workflow, the **E-M5 II SD card updater (`DCOLYMP/` + `OK + Power`)** must be validated step by step on real hardware following Caduceus's 5-step safety ladder:

1. **Stock SD update & restore round trip:** Confirm the E-M5 II `OK + Power` SD updater accepts the official stock `4.1` OE image and restores cleanly.
2. **Updater erase-scope & recovery check:** Confirm the main-only OE container never touches the bootloader and that `OK + Power` reliably recovers back to stock `4.1`.
3. **Harmless canary flash & restore:** Repack and flash a minimal text-only change (e.g., firmware version label on the setup screen), verify boot, then restore stock `4.1`.
4. **No-op hook flash & restore:** Flash a single harmless hook in Block 0 and confirm normal boot, capture, shutdown, and stock restore.
5. **Full Caduceus Block 0 flash & local builder:** Once steps 1–4 pass on hardware, test the full patched Block 0 flash image and provide a local builder script (like upstream Caduceus) that downloads official stock `4.1` on the user's machine and builds the SD update file locally without redistributing Olympus binaries.

### Other Planned Work
- **Upstream Control Panel support:** Follow [`cakelesscoder/caduceus-ep7#74`](https://github.com/cakelesscoder/caduceus-ep7/pull/74) so users can select **Olympus E-M5 Mark II** directly in the shared Caduceus Control Panel and export `E118MOD/LOOKS.BIN`.
- **Drop PEN-F binary build dependency:** Replace the build-time relocated PEN-F 3.1 12-sector table builder (`sec0`) with a clean-room MN103 routine so local builds only require E-M5 II `4.1` stock firmware.
- **One-command RAM test launcher:** While permanent flash validation is in progress, streamline the volatile-RAM Wi-Fi `U_SHELL` load sequence into a single scripted command for repeat testing.

---

## 5. Repository Layout

- **`cc_profiles/`** — Caduceus-compatible assembly stub, linker script, patcher, real-ISA `om-emu` verifier (`120/120`), RAM-only slice generator, and guarded `U_SHELL` client.
- **`encode/`** — OE firmware container round-trip encoder (requires explicit `--i-understand-brick-risk` to emit any update file).
- **`notes/`** — Reverse-engineering notes, independent audit ([`notes/18-independent-review.md`](notes/18-independent-review.md)), live hardware verification results ([`notes/19-caduceus-on-device-verification.md`](notes/19-caduceus-on-device-verification.md)), and upstream Control Panel PR blueprint ([`notes/20-upstream-caduceus-pr.md`](notes/20-upstream-caduceus-pr.md)).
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
