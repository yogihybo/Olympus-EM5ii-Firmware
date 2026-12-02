# 09 — Re-encode to a flashable update + SD install / recovery (2026-12-02)

The decoded block can be turned back into a flashable Olympus update, and the
re-encoder is **proven byte-exact** (manifest `roundtrip_identical: true`).
`encode/repack.py` does it; see `encode/README.md`.

## Container format (OE blocks)
`firmware/OLY_E_118_4100_0000_0000.BIN` = 4 concatenated blocks, each:
`header(32) + scrambled_payload + trailer(32)`.
- **Scramble is NOT encryption**: per 16-byte column, reorder columns by
  `DECODE_ORDER = (1,3,0,2,6,4,7,5,11,10,9,8,13,14,12,15)` and XOR every byte
  with 0xFF. `encode()` is the exact inverse of `decode()`. (Transform credited
  to Altsoph & mx3, CHDK thread 2471; impl in oly_fw_analysis, Apache-2.0.)
- **Integrity** = additive `sum32(header)+sum32(payload)+sum32(trailer) == 0`
  (mod 2^32). The trailer is a copy of the header with the 32-bit checksum in its
  last 4 bytes (header's are 0). To re-encode a modified payload: zero the
  trailer checksum, set it to `-(sum32(header)+sum32(payload)+sum32(trailer))`.
- Our 4 blocks: kind **0x100** @0x40300000 (main, 21,364,672 B), 0x101
  @0x41760000, 0x106 @0x43160000, 0x102 @0x46260000. **None is a bootloader.**

## Re-encode path (verified against the real E-M5 II firmware)
`repack.py --image OLY_E_118_… --patched <patched block0> --block 0`:
- original round-trips identically (matches the manifest);
- patched block 0 differs in **418 / 21.4 M** bytes; all encoded diff spans are
  **localized to block 0** `[0x0..0x1460000]`; checksum `a7d3bc58 → 10282c6d`;
- both outputs re-parse to our exact patched payload.
- **main-only** update = block 0 only (~21.4 MB); **full** = all 4 (89.5 MB).
  A main-only package is accepted by the updater (preflight precedent below).

### The native updater itself handles the container
`oly_fw_analysis` emulates the updater (`penf_update_probe`): it decodes the OE
package (scramble + sum32), **accepts** a valid package (result 0) and writes the
payload to the block's physical address (PEN-F: 0x80300000 for the 0x40300000
block), and **rejects a stale checksum** (result 0x3211). Mode 0 = SD, 2 = USB
check, 1 = USB commit. An E-M1 hack precedent (`historical_headers`) shows the
exact "same header, modified payload+checksum" operation on a real body.
Caveat (upstream's own words): this proves the updater *accepts and would write*
the package — **not** that the result boots or that recovery works.

## SD install path — pinned from the firmware strings (block 0)
- Folder: **`DCOLYMP`** (8.3, space-padded `DCOLYMP   `) @0x603c5909.
- Main-firmware filename pattern: **`E118????BIN`** @0x60dac4a8 ⇒
  `\DCOLYMP\E118nnnn.BIN` (E = body firmware, `118` = E-M5 II, `nnnn` = version
  wildcards). Component siblings: `S/G/H/W/A/M/V/D/T/I/K/N 118????.BIN`
  (lens/strobe/etc.). So the SD name for our main update is e.g. **`E1184100.BIN`**
  in `DCOLYMP` (confirm the exact version digits against a real OM-System E-M5 II
  SD update; the distributed `OLY_E_118_4100…BIN` is the Workspace name, the
  DCOLYMP name follows the `E118????.BIN` pattern).
- Community method (consistent with the DCOLYMP scan): copy the file to
  `DCOLYMP`, insert card, **boot holding OK**; the AF-assist LED lights when the
  install starts. Not officially supported (warranty/anecdotal).

## Risk / recovery analysis (addresses the two caveats raised)
- The DCOLYMP/`E118????.BIN` scan strings are in **block 0 (main app)** — the
  normal-boot updater. A bricked-camera "hold OK at boot" recovery runs in the
  **bootloader**, which is separate.
- **Our update contains no bootloader block** (only kinds 0x100/0x101/0x106/
  0x102), so flashing it cannot overwrite the bootloader. ⇒ bootloader-level
  recovery should survive a bad *main* flash. **Erase scope now CONFIRMED
  (notes/11):** the firmup partition table puts the main component at
  `usr_addr = 0x40300000`; all our blocks target partitions ≥0x40300000, boot is a
  separate lower partition (0x40000000..0x40060000) with its own `S118` update
  path. Still unconfirmed (out of analysis scope): that E-M5 II recovery is
  bootloader-level on *this* body (focus-LED-on-OK-boot across bodies suggests yes).
- Mitigations: prefer the **main-only** package (touches only block 0); keep a
  stock `E118????.BIN` ready for re-flash; the stale-checksum reject (0x3211)
  means a mis-checksummed file is refused, not half-written.

## Bootloader recovery — what we know and don't (2026-12-02)
Question: does the bootloader have its own recovery, or is the OK-button path
post-boot? **Answer: the documented OK/DCOLYMP path is post-boot; a separate
bootloader recovery is NOT established — we cannot even see the bootloader.**

Established:
- The body-firmware SD update is **task 95, `sub_60b5e53d`** — a µITRON task in
  the **main app (block 0)**. It mounts the card, scans `DCOLYMP`, reads
  `E118????.BIN`, loads it to a RAM buffer (`0xa33e8c00`) and flashes. It needs
  the **main app to boot**. (The other DCOLYMP refs are the lens/strobe accessory
  updaters — also post-boot.) ⇒ the "hold OK, scan DCOLYMP" path is post-boot.
- A **separate bootloader/IPL must exist**: block 0 runs from RAM (0x6002xxxx)
  after `c_start` copies it from flash, so something loads block 0 at reset and
  jumps in. That loader is **not in the update file** and we have **zero bytes**
  of it (it lives in flash `0x40000000..0x40300000`, 3 MiB, or on-SoC mask ROM).
- A normal/our-mod flash **cannot overwrite it**: all 4 update blocks target
  `>= 0x40300000`, 128 KiB-aligned (erase blocks don't straddle below), so the
  sub-0x40300000 region is never erased/written.
- **No evidence** in block 0 of a bootloader-level DCOLYMP/recovery scanner
  (searched boot/loader/IPL/recover/RCU/mask-ROM/erase strings; only main-app
  FIRMUP tasks + NAND BML/STL erase layer appear).

Therefore, for risk:
- If the mod is **correct, the camera boots** (our mod runs nothing at boot — the
  loader is lazy, validated, fail-safe), and the **normal DCOLYMP updater remains
  available** to re-flash stock `E118????.BIN`. This is the expected case.
- If a **bug breaks boot**, SD recovery may be **unavailable** (it's post-boot),
  since we can't confirm a bootloader-level recovery. Treat "won't boot" as
  **potentially unrecoverable by SD**; hardware recovery (UART/JTAG/NAND
  reflash) is unverified and out of scope.
- Net: the brick risk is concentrated in **the correctness of the patch itself**,
  not in the bootloader being overwritten (it isn't). De-risk by **emulating the
  patched image first** and keeping stock `E118????.BIN` ready.
  - **DONE (notes/10):** emulated the hook→loader→plugin→resume path on the
    patched image's own bytes, `23/23` — no fault, returns to RESUME with
    event/out-ptr intact and the stack balanced, loader runs ≤once, and every
    malformed card file is **rejected with the camera still booting** (fail-safe).
    This clears the patch-correctness (control/ABI) class of brick risk.
  - **DONE (notes/04):** the trigger id `EVENT_HALFPRESS = 0x02000100` is confirmed
    static from 5 independent sites (Wait_Event filter + HLS sender both compare the
    hooked `d0` against it).
  - **DONE (notes/07 "VERIFIED"):** `scheap_alloc(16384)` lands in class-2 (inclusive
    boundary), which hands out a 16384-payload slot (128 provisioned, ~2 MiB); if ever
    exhausted it returns 0 and the loader no-ops (fail-safe).
  - **DONE (notes/11):** updater **erase scope** is partition-bounded. The firmup flash
    partition table puts `usr_addr` (main) at exactly 0x40300000; all four E118 blocks
    target partitions ≥0x40300000, while the bootloader (0x40000000..0x40060000) and
    settings/calibration (0x40060000..0x40300000) are separate, lower partitions. Boot
    has its own `S118`→0x80000000 update path we never invoke. ⇒ a main flash cannot
    erase the bootloader. **All three analysis-level pre-flash items are now resolved;**
    only operational checks remain (exact SD filename; tested stock-restore on-body).

## Still NOT done (deliberately)
- No update image is written unless `repack.py --out-… --i-understand-brick-risk`.
- No flashing. Before any flash: confirm the exact SD filename, the updater erase
  scope, and a tested recovery path on this specific body.
