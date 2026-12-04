# Note 19 — On-Device Zero-Flash RAM Verification (E-M5 II 4.1)

All live tests were run on a physical **Olympus OM-D E-M5 Mark II** (body `0x1180`,
official stock firmware `4.1`, decoded main SHA-256 `ecd9603c…`) strictly in
**volatile RAM** via stock `U_SHELL` (`PARAMDT/CP000001.CSV` with
`Wifi shell,0xF971,1,1`) over Wi-Fi TCP port 23 (`192.168.0.10:23`). Zero
firmware flashing was performed.

## Stock `WIFI WSHELL` Hardware Quirks Confirmed
- Accepts **only one TCP connection per power-on** (`0x60ade61b` calls `ext_tsk`
  after `accept`). Keep one persistent `--interactive` session (`cc_profiles/ushell.py`).
- Requires **CRLF (`\r\n`)** line endings and an initial `\r\n` wakeup for `USR>`.
- `rxd.block_size = 0x20` (32 B @ `0x60ade855`) — commands must be ≤ 30 chars
  before `\r\n` (hence short 2-char filenames `RB`/`RP`/`RH`/`RJ`/`RS`/`RW`/`RM`).
- `file memload` (`0x6058a60a`) rounds lengths up to 512-byte sectors; all RAM
  test slices are 512-byte-aligned stock-padded windows.

## Verification Stages Passed on Real Hardware

### Stage 1 & 2 — Stock Baselines
- Stock `U_SHELL` confirmed live over Wi-Fi on E-M5 II 4.1.
- Full-sector read-only `file memdump` verified **byte-for-byte identical** to
  `em5ii_4.1/00_0100_40300020.decoded.bin`:
  - `B` (`0x603f8000..0x603f8800`, 2048 B) — PASS
  - `H` (`0x606cd400..0x606cd600`, 512 B) — PASS
  - `J` (`0x6062ca00..0x6062cc00`, 512 B) — PASS
  - `S` (`0x604df200..0x604df400`, 512 B) — PASS
  - `W` (`0x604e3a00..0x604e3c00`, 512 B) — PASS
  - `Z` (`0xa1c18af0`, 512 B) — `latch=0x00`, `pack_ptr=0x00000000`, `sec_mask=0x7f` — PASS

### Stage 3a–3d — Initial 3-Hook + WB Bypass Bring-Up
- **Code-RAM writability (`RB` -> `0xa03f8000`, `VB` readback):** byte-exact PASS.
- **Half-press loader (`RH` -> `0xa06cd400`):** after two half-presses, live
  `VZ` readback showed `latch = 0x01`, `pack_ptr = 0xa15d2880` (valid uncached
  `scheap_phyalloc` buffer), zero crash.
- **Color Creator chroma neutralize (`RJ` -> `0xa062ca00`):** at Color Creator
  Vividness `-4` (stock B&W), Slots 0 and 5–29 remained pure B&W (`meanS = 0.000`),
  while active Slots 1–4 snapped to full color in Live View and saved JPEGs.
- **12-sector PEN-F engine (`RS` -> `0xa04df200`):** `PC030001–0007.JPG` proved
  distinct 12-sector saturation profiles (e.g. Faded Matte all `-3` cut `meanS`
  from `0.368` → `0.192`; Teal & Orange boosted reds `0.49` & blues `0.53` while
  crushing greens to `0.00`), and revealed that stock Color Creator applies its
  30-step global hue tint by shifting `WB_RBLevels` (`R = 416 → 546 → 672 → 788`).
- **Color Creator WB tint bypass (`RW` -> `0xa04e3a00`, `0x604e3bd6`):**
  `PC030008–0013.JPG` proved flat, untinted camera Auto WB across active Slots
  1–4 (`WB_RB = (444,528), (436,540), (444,532), (442,528)`), while inactive
  Slot 5 snapped back to stock Color Creator WB `(976, 448)` + B&W.

### Stage 3e — Full Caduceus `LOOKS.BIN` v4 (v0.36.1 Standard 1.3) Live Run
- Upgraded `cc_stub.s` to load unmodified **Caduceus `LOOKS.BIN` (v3 & v4)**
  from `C:\E118MOD\LOOKS.BIN` (`scheap_phyalloc(4096)`), mapping Color Creator
  Slot 0 = stock and Slots 1–29 = all 29 Caduceus colour looks with:
  - 12-sector **Saturation (`S`)**, **Hue (`H`, v0.36 `#63` `+1000*u`)**, and
    **Lightness (`L`)**
  - Per-look **White Balance A-B / G-M shift** + Color Creator WB tint bypass
  - v4 **3×3 Colour Mix Matrix (`N = L · M`)** via stock packer `0x604dc445`
- Verified **46/46 PASS** in real-ISA `om-emu` (firmware mapped `K_ROM`) against
  official `caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN` (2,624 B) and
  `v0.33a/card/EP7MOD/LOOKS.BIN` (2,112 B).
- Loaded all 7 slices (`RP`, `RB`, `RH`, `RJ`, `RS`, `RW`, `RM`) into volatile
  RAM on the real E-M5 II (`9/9 status = 0x0000`, incl. stock `P`/`M` dumps)
  with official `E118MOD/LOOKS.BIN` on the SD card — confirmed working live on
  the camera across the 29 Caduceus looks with zero crashes.

### Stage 3f — Tier 1 (Base Tone Curve, Split Toning & Per-Look Tone Curve) Live Run
- Added the remaining Tier 1 Caduceus `LOOKS.BIN` colour/tone features in sec3
  free tail (`0x60a5f3b0..0x60a5f800`, 1,060 B, gated behind `BSS_PACK_PTR != 0`)
  and upgraded `scheap_phyalloc` to `8192 B` (holding alternating `3 × 512 B`
  10-bit RGB split-toning slots at `P+3088` / `P+4624`):
  - **Hook 6 (`0x604de05f`, `gamma_stage`):** v4 Base Tone Curve (`ext[0]` = `1..7`)
    + 10-bit RGB Split Toning (`rec[61..62]`, exact Caduceus `st_k` table).
  - **Hook 7 (`0x604e036d`, `sub_604e02c6`):** Per-Look `Highlights`/`Midtones`/`Shadows`
    (`-7..+7` via stock `0x604a6018` + `0x604a62d9`, `[0, 0, Hi, Mid, Sh]`) +
    `Blacks`/`Whites` (`-5..+5` cubic toe/shoulder/endpoint remap on `O+4660`),
    with Live View idempotence and clean Slot 0 revert.
- Verified **77/77 PASS** in real-ISA `om-emu` (firmware mapped `K_ROM`).
- Dumped stock baselines `T` (`0xa0a5f200`, 1,536 B) and `G` (`0xa04de000`, 512 B)
  and loaded all 9 volatile RAM slices (`RP`, `RB`, `RT`, `RH`, `RJ`, `RS`, `RW`,
  `RM`, `RG`) in one `U_SHELL` session (`11/11 status = 0x0000`) — confirmed
  working live on the real E-M5 II across the Caduceus Standard 1.3 looks.

### Stage 3g — Full Tier 2 Live Verification (EXIF, Wheel OSD, B&W Mono, Grain, Bloom/Halation/Clarity & Grain-Aware NR)
- Expanded the static patch set across all five verified `0xFF` free tails
  (`sec0` `940/940 B` @ `0x601d6c54`, `sec1` `1,752/1,752 B` @ `0x603f8128`,
  `sec3` `1,100/1,104 B` @ `0x60a5f3b0`, `sec4` `1,536/1,536 B` @ `0x60fe2200`,
  `sec5` `348/352 B` @ `0x61123ea0`) — 19 hook entries (20 static sites) total,
  exported as **23** 512-byte RAM slices (`make_ram_test_files.py`, `RH` loaded
  last) and verified **120/120 PASS** in real-ISA `om-emu`.
- **Full stock baseline check:** All **23/23** `file memdump` baselines verified
  byte-identical to `em5ii_4.1/00_0100_40300020.decoded.bin` (including
  `DI` `0x604a9e00`, `DQ` `0x604ab000`, and `D1` `0x60520a00`).
- **Two real-hardware issues uncovered & solved via live RAM diagnosis:**
  1. **Capture stall on grained / bloomed stills (`job[12] = 1`):**
     Live RAM dump `D:\PM` (`0xa1c2bae0..+64`) confirmed that Color Creator
     (`mode == 9`) boots in TruePic VII SDRAM Pool Mode `2` (`73.75 MB`,
     `*(u16*)0xa1c2baec == 2`), whereas Art Filters (`>= 100`) and `i-Enhance`
     (`8`) select Pool Mode `1` (`196.65 MB`, chunk table `0x6064559c = [0, 8, 3]`
     × `25,776,128 B` via `0x6052090d` -> `0x6053240b`). Multi-pass hardware
     grain + bloom requires `~75–95 MB` peak, causing `0x60532634..0x605326df` to
     wait indefinitely when Pool Mode `2` is active.
     - **Fix:** Added **Hook 18 (`pool_mode_hook` @ `0x60520b34`, 8 B)** so
       `mode == 9` activates Pool Mode `1` (`196.65 MB`), plus a fail-safe check
       in `job_init_hook` requiring `*(u16*)0xa1c2baec == 1` before promoting
       `job[12] = 1`. *(Note: during volatile-RAM testing, stock firmware has
       already run `0x6052090d` at boot, so toggling Picture Mode away from Color
       Creator and back once after `U_SHELL` load triggers
       `api_rec_Notify_Rec_Mode_Change` and switches `0xa1c2baec` to `1`; in a
       flashed build this occurs automatically at boot.)*
  2. **Live View preview freeze on grain-only looks (e.g. `BW 01: Acros`, `Classic Neg`):**
     When `eff == 0` and `grain != 0`, `job_init_hook` initially promoted
     `job[12] = 1` for Live View jobs too (`(job+20) & 0xF0 != 0`). With
     `gr_wl_hook` skipping Live View and Soft Focus `0x80` clear, Block 2 wrote
     to scratch buffer `0x1000` instead of the LCD/EVF display buffer.
     - **Fix:** Guarded the `eff == 0` branch in `job_init_hook` via
       `t2_job_grain` so grain-only looks promote `job[12] = 1` **only on
       full-res stills**, keeping Live View and thumbnails on `job[12] = 0`.
- **Live on-camera results (`PC040026–0031.JPG`, ISO 200, plus final LV verification):**
  - **Wheel OSD & EXIF:** Color Creator wheel bottom bar displays
    `"01: Velvia"`..`"29: Atrophy"` and `"BW 01: Acros"`..`"BW 10: Cyanotype"`
    live; EXIF stamps `ImageDescription` (`0x010E`) and `UserComment` (`0x9286`).
  - **`PC040026.JPG` (`01: Velvia`, Clean):** `NoiseFilter = 0` (Standard),
    smooth-wall high-pass RMS `1.48`, razor-sharp, zero grain.
  - **`PC040027.JPG` & `PC040031.JPG` (`BW 01: Acros`, Fine Grain):**
    `NoiseFilter = -1` (Low), exact neutral monochrome (`Chrm = 0.00`, `R == G == B`),
    high-pass RMS `4.29` (`2.9×` vs clean), organic `0x8001` fine grain in 1:1 crops.
  - **`PC040028.JPG` (`14: CineStill800`, Film Grain + Red Halation):**
    `NoiseFilter = -2` (Off), high-pass RMS `4.92` (`3.3×`), distinct pink/red
    halation glow along bright high-contrast roof/gutter edges + colour-preserving
    Film grain in 1:1 crops.
  - **`PC040029.JPG` (`27: Polaroid`, Fine Grain + Amber Bloom):**
    `NoiseFilter = -1` (Low), high-pass RMS `3.95` (`2.7×`), warm golden bloom
    halo on highlights + Fine grain.
  - **`PC040030.JPG` (`29: Atrophy`, Clarity + Fine Grain):**
    `NoiseFilter = -1` (Low), high-pass RMS `3.96` (`2.7×`), punchy unsharp-mask
    micro-contrast (`A = 1260, B = -236`) on roof tiles + Fine grain.
  - **Final Live View + Still run (`23/23` slices, `status = 0x0000`, zero retries):**
    Smooth Live View and clean full-res capture verified across B&W (`Acros`,
    `Tri-X 400`, `SFX 200`, `Sepia Print`, `Cyanotype`), colour grain-only
    (`Classic Neg`), and Bloom/Halation/Clarity looks (`CineStill800`,
    `Polaroid`, `Atrophy`).
