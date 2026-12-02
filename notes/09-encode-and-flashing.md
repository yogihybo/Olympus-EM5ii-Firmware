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
  recovery should survive a bad *main* flash. **Open:** confirm the updater's
  **erase scope** (that it erases only the main component's region, not the boot
  sector) and that E-M5 II recovery is bootloader-level (focus-LED-on-OK-boot
  across bodies suggests yes, but unconfirmed for this body).
- Mitigations: prefer the **main-only** package (touches only block 0); keep a
  stock `E118????.BIN` ready for re-flash; the stale-checksum reject (0x3211)
  means a mis-checksummed file is refused, not half-written.

## Still NOT done (deliberately)
- No update image is written unless `repack.py --out-… --i-understand-brick-risk`.
- No flashing. Before any flash: confirm the exact SD filename, the updater erase
  scope, and a tested recovery path on this specific body.
