# On-Device Test Plan — E-M5 II Color Creator Profiles (`cc_profiles/`)

**Goal:** Prove `cc_profiles` on a physical E-M5 II (fw 4.1) **completely in volatile
RAM with zero firmware flashing first**, using the stock `U_SHELL` debug shell
(`file memdump` / `file memload`). Every RAM-only test is 100% reverted by a
power cycle (or battery pull). Flashing is an optional final step only after
Stages 1–3 pass on hardware.

---

## Verified E-M5 II 4.1 shell facts (from `disasm/em5ii.db`)

- **Wi-Fi shell boot gate (`0x60075eb5`):** Reads parameter `0xF971` via
  `sub_60076bc6`; if non-zero, waits for section 6 (`sub_60042037(6)`) and starts
  the Wi-Fi debug shell (`0x60ade722` / `0x60ade762`) listening on TCP port 23.
  Matches the E-M5 III 1.7 / PEN-F `PARAMDT/CP000001.CSV` path.
- **`file` shell handler (`0x60588bc5`):** Includes:
  - `file ls`, `file pwd`, `file cd`
  - `file memdump NAME ADR LEN` (`sub_6058a26a`) — `ADR` in bare hex (`%x`),
    `LEN` in decimal (`%d`).
  - `file memload NAME ADR [LEN]` (`sub_6058a4f7`) — `ADR` in bare hex (`%x`),
    optional `LEN` in decimal (`%d`).
- **CRITICAL `file memload` quirk (`0x6058a60a..0x6058a617`):**
  `memload` computes `sectors = (len + 511) / 512` and reads **whole 512-byte
  sectors** directly into `ADR`!
  - **NEVER** `memload` a tiny 4/7/9-byte patch directly into a code/table address
    — it would overwrite the remaining ~500 bytes of the 512-byte sector.
  - **ALWAYS** pad `memload` payloads to a **512-byte-aligned base** whose
    surrounding bytes are copied verbatim from stock `00_0100_40300020.decoded.bin`.
  - **NEVER** `memload` into live `.bss` (`0xa1c18a00..`) because active RTOS
    variables share the same 512-byte sector.
- **DO NOT RUN `flash`** (`0x600740bb`) or `file format` at any point.

---

## Stage 1 — Confirm `U_SHELL` access (non-destructive, **GATE**)

1. Use a spare FAT32 SD card. Create `PARAMDT\CP000001.CSV` containing one line:
   ```text
   Wifi shell,0xF971,1,1
   ```
   Also copy `cc_profiles/build/PROFILES.BIN` to `E118MOD\PROFILES.BIN`.
2. Insert card, power on camera (if Wi-Fi does not start automatically, try a
   brief battery pull before power-on, as reported on E-M5 III). Use a controlled
   test environment — the diagnostic Wi-Fi AP may be open/unauthenticated.
3. Join the camera's Wi-Fi network from your PC and connect via telnet to port
   `23` (check your PC's default gateway IP on the Wi-Fi interface, typically
   `192.168.0.10`).
4. Run:
   ```text
   help
   file help
   file pwd
   file ls
   ```
5. **Pass criteria:** `USF debugging shell Version 1.10` prompt responds, `file`
   lists `memdump`/`memload`, and `file ls` shows the SD card root (`PARAMDT`,
   `E118MOD`).
6. **If Stage 1 fails:** Stop and investigate `PARAMDT` filename/Wi-Fi activation
   before doing anything else. Do **not** skip straight to flashing.

---

## Stage 2 — Read-only live memory verification (`file memdump`)

Confirm live RAM on your physical camera matches our decoded 4.1 image
byte-for-byte before writing a single byte:

```text
file memdump D_SEC1.BIN 603f8128 1536
file memdump D_HLS.BIN  606cd4a8 512
file memdump D_JTAB.BIN 6062cbe0 512
file memdump D_SEL.BIN  604df2b6 512
file memdump D_BSS.BIN  a1c18af0 512
```

Pull the SD card (power off first) and inspect the 5 dump files on PC:

| Dump | Live address | Expected |
| --- | --- | --- |
| `D_SEC1.BIN` | `0x603f8128` | First 1,100 B (and up to 1,752 B) all `0xFF` (confirms section-1 tail is RAM-resident and untouched) |
| `D_HLS.BIN` | `0x606cd4a8` | First 7 B = `dd 69 6d c0 ff f0 54` (`call Wait_Event`) |
| `D_JTAB.BIN` | `0x6062cbe0` | First 4 B = `b7 a5 4d 60` (`0x604da5b7`) |
| `D_SEL.BIN` | `0x604df2b6` | First 9 B = `f8 02 38 fc ec 2e 20 64 00` |
| `D_BSS.BIN` | `0xa1c18af0` | Offset `+0x0b` (`0xa1c18afb`, latch) == `0x00` and `+0x0c..+0x0f` (`0xa1c18afc`, `pack_ptr`) == `00 00 00 00`; `+0x08` (`0xa1c18af8`) == `0x7f` (all 7 sections loaded) |

**Go/no-go:** Any mismatch stops testing immediately — fix the address map first.

---

## Stage 3 — Zero-flash RAM-only test of `cc_profiles` (reversible by power-off)

Because `cc_stub.bin` is **statically linked and relocated** (no runtime `init()`
required), every stage below uses only 512-byte-aligned `file memload` slices
built from stock bytes + our exact patch bytes.

### Stage 3a — Code-RAM writability probe (no hooks installed yet)

Prepare `R_BLOB.BIN` (2,048 B = 4 sectors for `0xa03f8000..0xa03f87ff`: bytes
`0x000..0x127` copied verbatim from stock `0x603f8000..0x603f8127`, bytes
`0x128..0x573` = our 1,100-B patched `cc_stub.bin` with relocated PEN-F builder,
bytes `0x574..0x7ff` = `0xFF`).

```text
file memload R_BLOB.BIN a03f8000 2048
file memdump V_BLOB.BIN 603f8128 1536
```

- **If camera stays alive and `V_BLOB.BIN` matches `cc_stub.bin`:** Code RAM is
  writable via `0xa0...` on E-M5 II! Proceed to Stage 3b.
- **If camera immediately resets (like E-P7 Test 7a):** Code RAM is
  write-protected at runtime, so RAM-only code patching is impossible — note that
  our **flashed static design is unaffected** because it never writes to code RAM
  at runtime (it only writes `.bss`).

### Stage 3b — Test Hook 1 (`HLS_EVENT` + `PROFILES.BIN` loader) in isolation

Prepare `R_HLS.BIN` (512 B for `0xa06cd400..0xa06cd5ff`: stock bytes with only
`+0xa8..+0xae` patched to `jmp 0x603f8128 + 2×nop`). Ensure
`E118MOD\PROFILES.BIN` is on the SD card.

```text
file memload R_HLS.BIN a06cd400 512
```

Half-press the shutter **once** (nothing visual changes yet — Hooks 2 & 3 aren't
installed). Then dump `.bss`:

```text
file memdump V_BSS1.BIN a1c18af0 512
```

- **Pass criteria:**
  - Camera does not hang or reset on half-press.
  - In `V_BSS1.BIN`: byte `+0x0b` (`0xa1c18afb`, `latch`) == `0x01`, and
    u32 `+0x0c` (`0xa1c18afc`, `pack_ptr`) is a valid uncached pointer in
    `0xa15d1800..0xa15dc540` (`scheap_phyalloc` middle pool)!
  - Optional: `file memdump V_PACK.BIN <pack_ptr_hex> 512` → first 96 bytes match
    `PROFILES.BIN` byte-for-byte!
  - Half-press a **second** time → `pack_ptr` stays identical (latch prevents
    re-loading).
- *(If `latch` stays `0x00`, `0x606cd4a8` is still in I-cache — see I-cache note
  below.)*

### Stage 3c — Test Hook 2 (`0x6062cbe0` Color Creator chroma-tint neutralize)

`0x6062cbe0` is a **data** jump-table pointer (no I-cache staleness), and
`cc_chroma_hook` at `0x603f826c` has never executed before (not cached).
Prepare `R_JTAB.BIN` (512 B for `0xa062ca00..0xa062cbff`: stock bytes with only
`+0x1e0..+0x1e3` changed from `0x604da5b7` to `0x603f826c`).

```text
file memload R_JTAB.BIN a062ca00 512
```

Open **Color Creator** (`Fn2` + dial) in Live View and take test shots:
- **Slot 0 (`active: false`):** Stock Color Creator global tint still works!
- **Slot 1 (`active: true`):** Global Color Creator tint disappears → clean
  neutral Natural image!
- **Slot 5 (`>= n_prof`):** Stock Color Creator global tint still works!

### Stage 3d — Test Hook 3 (`0x604df2b6` 12-sector COLOR selector) — full feature!

Prepare `R_SEL.BIN` (512 B for `0xa04df200..0xa04df3ff`: stock bytes with only
`+0xb6..+0xbe` patched to `jmp 0x603f829a + 4×nop`).

```text
file memload R_SEL.BIN a04df200 512
```

Shoot a colourful test scene across modes and compare the real JPEGs on PC:
1. **Color Creator Slot 0 (`active: false`):** Stock Color Creator tint.
2. **Color Creator Slot 1 (`Sunset Warm` `[3,3,2,1,0,-1,-2,-2,-1,0,1,2]`):**
   Warm reds/oranges boosted, blues/cyans muted.
3. **Color Creator Slot 2 (`Faded Matte` `[-3×12]`):** Globally desaturated
   12-sector matte look.
4. **Color Creator Slot 4 (`Teal & Orange` `[4,4,2,-3,-4,-2,3,3,1,-3,-3,2]`):**
   Strong teal/orange split — unmistakable visual confirmation of per-hue
   12-sector control!
5. **Vivid / Natural / Muted / Portrait / i-Enhance:** 100% stock, unaffected.
6. **Power cycle:** Camera returns cleanly to 100% stock firmware.

### Note on I-cache during Stage 3b / 3d (RAM-only only)

In Stage 3b (`0x606cd4a8`) and Stage 3d (`0x604df2b6`), those two code lines may
already sit in the CPU I-cache from boot/liveview, so a `memload` write might not
take effect until the cache line is evicted (open/scroll a few menus or switch to
playback and back to churn I-cache — see `notes/17`). Note that this **only**
affects post-boot RAM injection; in a flashed image (Stage 4), all code is loaded
before execution so there is zero I-cache staleness.

---

## Stage 4 — Optional one-time flash (owner decision, **BRICK RISK**)

Only consider this **after Stages 1–3d pass on hardware** and only if you accept
the irreducible risk of flashing a body with no confirmed bootloader recovery
(`notes/09`, `notes/11`):

1. **Test stock SD update first:** Confirm the exact `DCOLYMP\E118????.BIN`
   filename using the **unmodified** stock `OLY_E_118_4100_0000_0000.BIN`.
2. **Generate main-only update image** (touches only block 0 / `usr_addr =
   0x40300000`, never the bootloader):
   ```bash
   python -I encode/repack.py \
     --image firmware/OLY_E_118_4100_0000_0000.BIN \
     --patched cc_profiles/build/00_0100_40300020.cc.patched.bin \
     --out-main encode/build/E1184100.BIN \
     --i-understand-brick-risk
   ```
3. **First boot WITHOUT `E118MOD\PROFILES.BIN` on the SD card:** Verify the
   camera boots, half-presses, and shoots 100% stock (`pack_ptr == 0`).
4. **Second boot WITH `E118MOD\PROFILES.BIN` on the SD card:** Half-press once,
   open Color Creator (`Fn2`), and enjoy up to 30 SD-editable PEN-F COLOR looks.
   To tune profiles afterward, just edit `cc_profiles/profiles.json`, run
   `python cc_profiles/pack_profiles.py`, and copy `PROFILES.BIN` to the card.
