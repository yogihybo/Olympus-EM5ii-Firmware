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
