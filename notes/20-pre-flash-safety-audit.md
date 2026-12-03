# Note 20 — Pre-Flash Safety Audit (E-M5 II 4.1, Caduceus Tier 1)

Read-only static and real-ISA `om-emu` pre-flash verification performed against
the current hardware-verified Tier 1 image
(`cc_profiles/build/00_0100_40300020.cc.patched.bin`, commit `315c817`).
**No flashable update image was written to disk during this audit.**

---

## 1. Boot-Time Section Loading & Checksum Audit (`c_start`)

Verified directly from E-M5 II 4.1 (`00_0100_40300020.decoded.bin`, base `0x60021020`):

- **`.bss` zero-clear (`0x6002104d..0x60021096`):**
  Three boot `memset(0)` calls run in `c_start`:
  1. `0x6166b900..0x616dd924`
  2. **`0x61b83a40..0xa1c55b18`** — covers our two uncached `.bss` slots
     **`0xa1c18afb`** (`latch`) and **`0xa1c18afc`** (`pack_ptr`), guaranteeing
     both start at `0` on every cold boot.
  3. `0xa1c66140..0xa1c667e8`
- **No boot-time checksum/signature check:** `c_start` (`0x60021020..0x60021160`)
  and the boot section loader (`0x60041acf..0x600422be`) perform **zero** CRC,
  `sum32`, SHA, or cryptographic signature checks on block 0 (`usr_addr`).
- **Contiguous NAND→RAM DMA (`sub_60041acf` → `sub_60042276` → `sub_60081e59`):**
  At boot (`0x60041b04`), `sub_60042276` queries `0x600420ad(8)` → `0x61136000`
  and reads start `0x60130000` from `0x60026d2c`, copying the entire block 0
  payload `0x60130000..0x61136000` in one contiguous DMA.
- **Per-section fallback descriptor table (`0x60026d24`, 12 B/entry) + end selector (`0x600420ad`):**
  Even under the per-section reload path (`0x6004210f`), every patched byte sits
  strictly inside its loaded section bounds:

| Section | Loaded RAM Range | Flash Source | Our Placement | Headroom |
|---|---|---|---|---|
| `sec0` | `0x60130000..0x601d7000` | `0x4040f000` | `.penf` `0x601d6c64..0x601d6eb4` (592 B) | 332 B |
| `sec1` | `0x60218000..0x603f8800` | `0x404f7000` | `.text` `0x603f8128..0x603f8770` (1,608 B) | 144 B |
| `sec2` | `0x60411000..0x6068f800` | `0x406f0000` | Hooks 2–7 (`0x604de05f..0x6062cbe0`) | in-place |
| `sec3` | `0x606c6000..0x60a5f800` | `0x409a5000` | Hook 1 (`0x606cd4a8`) + `.tier1` `0x60a5f3b0..0x60a5f7d4` (1,060 B) | 44 B |

- **Boot-order & residency safety:** Every hook checks `BSS_PACK_PTR != 0`
  before doing any mod work or jumping into `sec3`. Because `BSS_PACK_PTR` is
  published only by `hls_hook` (called from `HLS_EVENT` inside `sec3` on the
  first shutter half-press), zero mod logic executes during boot and `sec3` is
  guaranteed resident before `.tier1` is ever entered.

---

## 2. SD Updater (`sub_60b5e53d` / `sub_60b5eea6`) & Filename Rules

Verified directly from E-M5 II 4.1 disassembly:

- **SD folder & filename pattern (`0x60dac478`, `0x60dac568` row 10, `0x601e1fcc`):**
  - Folder: **`DCOLYMP`** (`'DCOLYMP    '`)
  - Main component (`comp_id = 1`, `TYPE_FIRMUP_USR`, max `0x05000000` = 80 MiB):
    matches **`E118????BIN`** (any 8.3 name such as **`E1184100.BIN`** or
    **`E1184101.BIN`**).
  - **No version-number comparison or downgrade lock:** `sub_60b5e803` matches
    the wildcard `E118????BIN` and `sub_60b5eea6` checks only:
    1. OE container unscramble (`0x60b5e49e`, if `hdr[21] == 1`)
    2. Header/trailer match on first 20 bytes (`0x60b5e3dc`, error `0x3202`)
    3. `sum32(header + unscrambled_payload + trailer) == 0` (`0x6017697e`, error `0x3211`)
    4. Magic `'O'` / `'OE'` (`0x60176a12`) and `hdr[1] == 'E'` (`0x6017698f`)
    5. Body ID `hdr[2..3] == 0x1180` (`4480` big-endian, `0x60176995`)
    6. Component kind byte `hdr[20] == 0` (`usr_addr`, sets `d3` bit 0 only)
  - **Zero RSA / SHA / cryptographic signature checks** exist anywhere in the
    updater path.
- **Main-only flash scope:** A 1-block (`kind = 0x0100`, `addr = 0x40300000`)
  OE package sets only bit 0 of `d3`, translating `0x40300000 → 0x80300000`
  (`0x6008095d`) and writing only the `usr_addr` partition. Bootloader
  (`0x40000000..0x40060000`), calibration/settings (`0x40060000..0x40300000`),
  and OSD/UI blocks (`>= 0x41760000`) are never touched.

---

## 3. Dry-Run `repack.py` & Real-ISA `om-emu` Updater Verification

1. **`encode/repack.py` dry-run (no output file written):**
   - Original `OLY_E_118_4100_0000_0000.BIN` (89,522,176 B, 4 blocks): **round-trip identical (`PASS`)**.
   - Patched Tier 1 block 0: **3,221 / 21,364,672 bytes** modified; all diffs
     strictly localized inside block 0 `[0x1b5c64..0x1460000]`.
   - Trailer `sum32`: `a7d3bc58` → `41548e61`.
   - Deterministic main-only OE container: **21,364,736 B**, SHA-256
     `6a4aac5882a539976816a7ec09b5df95a5b4ad9443f86291edbb382bfcb70a12`.
2. **Real-ISA `om-emu` execution of E-M5 II's actual `sub_60b5eea6(..., mode=2)`:**
   - **Valid repacked Tier 1 OE block:** **ACCEPTED (`ret = 0x0000`)**, logs
     `[firmup]DeSecramble` → `[firmup]...USR Gets`, and in-place unscrambled
     bytes match our Tier 1 image **bit-for-bit**.
   - **Negative control (1-bit flip in payload):** **REJECTED (`0x3211`)**,
     logs `[firmup]...usr_checksum_error 0x3211` (refused before any flash write).
   - **Negative control (header/trailer mismatch):** **REJECTED (`0x3202`)**.

---

## 4. Remaining Honest Risk & Practical Checklist (If You Choose to Flash)

- **Residual risk:** Because the `DCOLYMP` SD updater (`sub_60b5e53d`) resides
  inside block 0 (post-boot), a non-booting main image cannot be guaranteed
  recoverable via SD card. That risk is minimized here because:
  1. All 8 hooks + all 3 blobs have already run live on your exact E-M5 II body
     in volatile RAM across Live View and captures;
  2. All 77 real-ISA `om-emu` checks pass with firmware mapped `K_ROM`;
  3. Zero mod code runs during boot (`BSS_PACK_PTR == 0` until first half-press).
- **Recommended pre-flash habits if you decide to flash:**
  1. Keep an unmodified copy of stock `OLY_E_118_4100_0000_0000.BIN` (or
     stock main-only `E1184100.BIN`) safely on your PC to revert any time.
  2. Verify the SD card dumps `T`, `G`, and `VZ` from your last RAM session
     first if you want one extra sanity check on `scheap_phyalloc(8192)`.
  3. Use a **fully charged battery**, a reliable SD card with only
     `DCOLYMP\E1184101.BIN` (main-only, 21,364,736 B, SHA-256
     `6a4aac5882a53997...`), hold **`OK`** while turning the power switch ON,
     and **do not power off or remove the battery** until the camera displays
     **OK** on the LCD.
  4. Once finished, delete `DCOLYMP\` (and `PARAMDT\`), copy
     `E118MOD\LOOKS.BIN` onto your shooting SD card, and shoot normally.
