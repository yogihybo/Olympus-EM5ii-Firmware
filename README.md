# Caduceus Film Looks for the Olympus OM-D E-M5 Mark II (fw 4.1)

Based on **[Caduceus for the Olympus PEN E-P7](https://github.com/cakelesscoder/caduceus-ep7)** by **cakelesscoder** (Apache-2.0).

This project brings Caduceus's interchangeable **`LOOKS.BIN` (v3 & v4)** film simulation engine to the **Olympus OM-D E-M5 Mark II** (body `0x1180`, firmware `4.1`, TruePic VII) — allowing unmodified look packs exported directly from the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)** to run natively through the E-M5 II's **Color Creator** dial.

> [!WARNING]
> **Experimental reverse-engineering project. Use at your own risk.**
> This repository contains **no** Olympus / OM Digital Solutions firmware binaries and **does not flash a camera automatically**. All on-device verification so far was performed strictly in **volatile RAM** via stock `U_SHELL` (reverted by powering off). Flashing modified firmware carries brick risk.

---

## 1. Upstream Concept — Caduceus (`cakelesscoder/caduceus-ep7`)

**[Caduceus](https://github.com/cakelesscoder/caduceus-ep7)** is an open-source firmware mod for the Olympus PEN E-P7 (inspired by [fishcu's PEN-F HSL mod](https://github.com/fishcu/oly_fw_analysis)) that unlocks in-camera film simulations stored as **data-only SD card packs (`LOOKS.BIN`)** rather than hard-coded firmware presets:

- **One shared look format (`LOOKS.BIN` v3 & v4):** Create, customize, preview, and share up to 32 film simulations (Velvia, Classic Chrome, Classic Neg, Kodachrome 64, Portra 400, CineStill 800T, Faux IR, etc.) in the browser via the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)**.
- **Hardware-native colour pipeline (zero capture latency):**
  - **12-sector Hue, Saturation, and Lightness (HSL)** written directly into the TruePic 12-sector colour engine (`12 × 24 B` hardware records; includes Caduceus v0.36 `#63` hue direction fix).
  - **Per-look White Balance fine-tune (`A-B`, `G-M`, −7..+7)** applied through the camera's own WB gain math.
  - **Per-look 3×3 Colour Mix Matrix (`LOOKS.BIN` v4)** applied in linear RGB through the camera's matrix packer (`N = L · M`, rows summing to `0x80` so greys stay neutral).
- **Fail-safe half-press SD loader:** Nothing is read from the SD card at boot. A one-shot latch on the first shutter half-press loads and CRC-32-verifies `LOOKS.BIN` into uncached heap; missing/corrupt files leave the camera 100% stock.

---

## 2. Implementation on the E-M5 Mark II (fw 4.1)

The E-M5 Mark II (TruePic VII) predates the PEN-F / E-P7 `COLOR 1–4` picture modes, **but** shares the same underlying 12-sector TruePic colour hardware (`COLOR_TABLE` at `0x60620f14` is byte-identical to PEN-F 3.1) and the same 3×3 colour matrix and WB pipelines.

### Architecture (`cc_profiles/`)
- **Home for looks — Color Creator dial (`Fn2` + dial, `IMGPRO_PICTURE_MODE == 9`):**
  - **Slot `0`:** **100% stock Color Creator** (never lost).
  - **Slots `1..29`:** **Caduceus looks `0..28`** — a 1:1 fit for all **29 colour film simulations** in Caduceus Standard 1.3 (`Velvia` on 1, `Astia` on 2, `Cl. Chrome` on 3, `Classic Neg` on 4, …, `Kodachrome64` on 9, `Portra 400` on 10, `CineStill800` on 14, `Faux IR` on 16, `Cuban Neg` on 20, …, `Atrophy` on 29).
  - **Zero stock Picture Modes lost** (`i-Enhance`, `Vivid`, `Natural`, `Muted`, `Portrait`, `Monotone`, Art Filters all remain bit-identical to stock). Mono looks (`class != 0`) or out-of-range slots fall back cleanly to stock Color Creator.
- **Static hooks + data-only `C:\E118MOD\LOOKS.BIN` (zero runtime writes to code RAM):**
  - Unlike the archived legacy `stub/` + `plugin/` approach (see [`notes/18-independent-review.md`](notes/18-independent-review.md) and branch `archive/legacy-plugin-master`), no executable code is ever loaded from the SD card and no instructions are self-modified at runtime — eliminating multi-core I-cache coherency hazards.
  - All code/tables sit in verified, zero-reference loaded free tails:
    - **Section 1 tail** (`0x603f8128..0x603f8800`): `1,348 B` used (`404 B` free) — loader, CRC-32, shared lookup, Caduceus H/L LUTs, WB hooks, and 3×3 matrix engine ([`cc_profiles/cc_stub.s`](cc_profiles/cc_stub.s)).
    - **Section 0 tail** (`0x601d6c64..0x601d7000`): `592 B` used (`332 B` free) — statically-relocated PEN-F 3.1 12-sector saturation builder & gain tables (injected locally at build time, never committed).
  - Runtime state is strictly **5 bytes** of verified zero-reference uncached `.bss` (`0xa1c18afb` latch, `0xa1c18afc` `pack_ptr`) plus one `4096 B` uncached `scheap_phyalloc` buffer.

### Static Hook Map (E-M5 II 4.1, base `0x60021020`)

| # | Site | Function | Role |
|---|---|---|---|
| 1 | `0x606cd4a8` | `HLS_EVENT` (`sub_606cd49b`) | Replays `appevent::Wait_Event`; on first `EVENT_HALFPRESS` (`0x02000100`), loads & CRC-32-verifies `C:\E118MOD\LOOKS.BIN` (v3 & v4) into uncached `scheap_phyalloc(4096)` |
| 2 | `0x6062cbe0` | `sub_604da4d2` (mode-9 jtab slot) | Replaces Color Creator's Vividness/chroma curve with neutral `0x605fd9d9` on active looks |
| 3 | `0x604df2b6` | 12-sector selector (`sub_604df257`) | Unpacks Caduceus `sat[12]` (both v0.24+ nibbles & legacy v3 bytes) → PEN-F builder → writes Caduceus v0.36.1 **Hue (`+1000·u`, `rec+18`)** & **Lightness (`L_LUT`, `rec+22`)** in `PERM` order |
| 4a | `0x604e3a5d` | WB gain calc (`sub_604e3a24`) | Substitutes look's `wb_ab` / `wb_gm` (`-7..+7`) when `wb_flags & 0x81 == 1` into the camera's own stock A-B/G-M math (preserves user WB shift otherwise) |
| 4b | `0x604e3bd6` | WB gain calc (`sub_604e3a24`) | Bypasses stock Color Creator's 30-step `WB_RB` hue tint on active looks (live view, stills, thumbnails, RAW edit) |
| 5 | `0x604e0304` | `sub_604e02c6` (`call 0x604dc4f0`) | Applies Caduceus v4 3×3 colour matrix (`N = L · M`) via E-M5 II's stock matrix packer `0x604dc445` (row sums = `0x80`) |

### Verification Status

- **Offline real-ISA MN103 emulation ([`cc_profiles/verify_om_emu.mjs`](cc_profiles/verify_om_emu.mjs)):** **`46/46 PASS`** using `om-emu` with the entire firmware mapped **`K_ROM` (read-only)** directly against official unmodified `LOOKS.BIN` v4 (`v0.36.1`, 2,624 B) and v3 (`v0.33a`, 2,112 B) — checking loader ABI frames, CRC-32 rejections, chroma neutralize, byte-for-byte PEN-F + Caduceus v0.36.1 H/S/L records, exact `N = L · M` 3×3 matrices, and WB A-B/G-M overrides.
- **On-device zero-flash RAM verification (real E-M5 II 4.1):** **PASSED** (full log in [`notes/19-caduceus-on-device-verification.md`](notes/19-caduceus-on-device-verification.md)). All stock baselines matched verbatim, half-press SD load verified live (`latch=1`, valid uncached heap pointer), JPEGs confirmed both flat untinted `WB_RBLevels` and distinct 12-sector profiles, and all 7 slices ran live with official Caduceus v0.36.1 `LOOKS.BIN` across the 29 looks with zero crashes.

---

## 3. Build, Verify & Zero-Flash RAM Test

### Prerequisites
1. Official decoded firmware binaries placed locally (gitignored — never committed):
   - `em5ii_4.1/00_0100_40300020.decoded.bin` (E-M5 II 4.1, SHA-256 prefix `ecd9603c`, base `0x60021020`)
   - `penf_3.1/00_0100_403a0020.decoded.bin` (PEN-F 3.1, SHA-256 prefix `a2eb1d1f`, base `0x60021020`)
2. `mn10300-elf-as` / `mn10300-elf-ld` toolchain, Python 3.10+, and Node.js 20+.

### Assemble, Patch & Verify Offline
```bash
# 1. Assemble and link cc_stub.s into sec1 (0x603f8128) + sec0 (0x601d6c64)
python -c "from pathlib import Path; Path('cc_profiles/build/cc_stub_arch.s').write_text('\t.am33_2\n' + Path('cc_profiles/cc_stub.s').read_text())"
mn10300-elf-as -o cc_profiles/build/cc_stub.o cc_profiles/build/cc_stub_arch.s
mn10300-elf-ld -T cc_profiles/em5ii_cc.ld -o cc_profiles/build/cc_stub.elf cc_profiles/build/cc_stub.o

# 2. Splice PEN-F builder + 6 static hooks into a local copy of E-M5 II 4.1 main
python cc_profiles/build_and_patch.py \
  --image em5ii_4.1/00_0100_40300020.decoded.bin \
  --penf  penf_3.1/00_0100_403a0020.decoded.bin \
  --elf   cc_profiles/build/cc_stub.elf \
  --blob  cc_profiles/build/cc_stub.bin \
  --out   cc_profiles/build/00_0100_40300020.cc.patched.bin \
  --manifest cc_profiles/build/build.json

# 3. Run real-ISA om-emu verification (46/46 checks against Caduceus v0.36.1 LOOKS.BIN)
node cc_profiles/verify_om_emu.mjs

# 4. Stage zero-flash RAM-only SD test files (PARAMDT/, E118MOD/LOOKS.BIN, RB/RP/RH/RJ/RS/RW/RM)
python cc_profiles/make_ram_test_files.py
```

### Using Custom Looks from the Caduceus Control Panel
1. Open the **[Caduceus Control Panel](https://cakelesscoder.github.io/caduceus-ep7/)**, choose or edit up to 29 colour looks, and export **`LOOKS.BIN`** (v3 or v4, E-P7 target).
2. Copy `LOOKS.BIN` to **`E118MOD/LOOKS.BIN`** on the camera's SD card.
3. Power on, **half-press the shutter once**, open **Color Creator** (`Fn2` + dial), and turn through Slots **1–29** (Slot **0** remains stock Color Creator).

### Zero-Flash RAM Testing Over Wi-Fi (`U_SHELL`)
See [`cc_profiles/ON_DEVICE_TEST_PLAN.md`](cc_profiles/ON_DEVICE_TEST_PLAN.md) and [`cc_profiles/ushell.py`](cc_profiles/ushell.py) (guarded telnet client that blocks `flash`/`format`/`rm`/`rmdir`/`umount` and handles E-M5 II's CRLF + single-connection `WIFI WSHELL` quirks). Powering off reverts volatile RAM to 100% stock firmware.

---

## 4. Credits & Repository Layout

- **`cc_profiles/`** — Current Caduceus-compatible implementation, linker script, patcher, real-ISA `om-emu` verifier, RAM-only slice generator, and guarded `U_SHELL` client.
- **`encode/`** — OE firmware container round-trip encoder (requires explicit `--i-understand-brick-risk` to emit any update file).
- **`notes/`** — Full reverse-engineering notes, independent audit ([`notes/18-independent-review.md`](notes/18-independent-review.md)), and live hardware verification results ([`notes/19-caduceus-on-device-verification.md`](notes/19-caduceus-on-device-verification.md)).
- **`archive/legacy-plugin-master` branch** — Archived earlier runtime-patching `stub/` + `plugin/` prototype.

### Upstream Credits
- **[Caduceus for the Olympus PEN E-P7](https://github.com/cakelesscoder/caduceus-ep7)** by **cakelesscoder** (Apache-2.0) — `LOOKS.BIN` v3/v4 format, Caduceus Control Panel, H/S/L tables, WB & 3×3 matrix design.
- **[`oly_fw_analysis`](https://github.com/fishcu/oly_fw_analysis)** by **fishcu** (Apache-2.0) — PEN-F HSL discovery & container tools.
- **[`em5ii-fw`](https://github.com/harshmandan/em5ii-fw)** by **harshmandan** (Apache-2.0) — E-M5 II 4.1 firmware research.
- See [`NOTICE`](NOTICE) for full attribution details.
