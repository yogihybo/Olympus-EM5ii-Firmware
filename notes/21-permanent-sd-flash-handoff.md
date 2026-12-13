# Note 21 — Handoff: Permanent SD Firmware Loader & Next-Session Playbook

**Date:** 2026-12-04  
**Repo commit baseline:** `1723a85` (`yogihybo/Olympus-EM5ii-Firmware`, `main`)  
**Upstream Control Panel PR:** https://github.com/cakelesscoder/caduceus-ep7/pull/74 (merged 2026-12-11)  
**Hardware status:** Full Caduceus Tier 0 + Tier 1 + Tier 2 **100% live-verified on real E-M5 Mark II (`0x1180`, fw `4.1`) strictly in volatile RAM** via Wi-Fi `U_SHELL` telnet (`120/120 PASS` in `om-emu` with firmware mapped `K_ROM`). **No flashable update image has been emitted or flashed yet.**

---

## 1. Can Volatile RAM Testing Validate the Loader Before Flashing?

**Short answer: Yes for almost everything *except* physical NAND writes and cold-boot `c_start` loading.**

### A. Validating the E-M5 II's Built-In SD Firmware Updater (`DCOLYMP\E118????.BIN`) in Volatile RAM
The camera's SD updater (`task 95`, `sub_60b5e53d` → `sub_60b5eea6`, `notes/09`, `notes/11`, `notes/20-pre-flash-safety-audit.md`) runs in normal Block 0 RAM after boot. Using the exact same `U_SHELL` volatile-RAM workflow, we can validate **on the real camera with zero NAND writes**:
1. **Container & SD path validation:** Stub the final NAND erase/program call inside `sub_60b5eea6` (after `0x60b5efc7` `[firmup]...USR Gets`) in volatile RAM so it logs and returns cleanly without writing flash, or invoke `sub_60b5eea6(..., mode=2)` (built-in dry-check mode).
2. **What that proves live on hardware (zero brick risk):**
   - Exact SD folder (`DCOLYMP\`) and filename matching (`E1184100.BIN` / `E1184101.BIN`)
   - Full 21.4 MB SD read into RAM (`0xa33e8c00`)
   - OE descrambling (`0x60b5e49e`), header/trailer match (`0x60b5e3dc`), `sum32 == 0` (`0x6017697e`), body ID `0x1180` (`0x60176995`), and `USR Gets` (`0x60b5efc7`) dispatch.
3. **What volatile RAM testing *cannot* prove:**
   - The physical NAND erase/program transaction itself
   - Cold-boot IPL → `c_start` loading Block 0 from NAND into RAM before `U_SHELL` exists.
   - That remaining gap is why the staged **5-step flash safety ladder** (Section 4 below) starts with a stock restore round trip and a 1-string canary flash before flashing full Caduceus Block 0.

### B. Static Caduceus Flash vs. Flashing a Dynamic SD Code-Loader Hook
If considering flashing a minimal "SD-card patch-loader hook" once instead of flashing our static Caduceus Block 0 directly:
- **Both require flashing Block 0 once** through the exact same `DCOLYMP\E118????.BIN` SD updater (identical flash risk).
- **Static Caduceus Block 0 (`cc_profiles/`) is strictly safer** than a dynamic SD code-loader because:
  1. **Zero runtime self-modifying code** and **zero executable code loaded from SD** (already audited in [`notes/18-independent-review.md`](18-independent-review.md)).
  2. **Zero CPU1/CPU2 Live View I-cache race** — we directly observed during `U_SHELL` RAM testing that overwriting `0x604df2b6` (`RS`) while CPU2 is running Live View can trigger `[SYS WANA] CPU2 NMI`. A static flashed image is resident in RAM from `c_start` before CPU2 ever starts Live View.
  3. **All film looks already live on the SD card** (`E118MOD/LOOKS.BIN` v3/v4), so users never need to re-flash to add, edit, or swap looks.
- *(If a developer still wants a volatile-RAM SD code-loader hook purely for rapid firmware iteration, it can be prototyped and tested 100% in volatile RAM via `U_SHELL` first — just ensure it runs strictly at boot/before CPU2 starts Live View, or flushes D-cache + invalidates CPU1/CPU2 I-cache.)*

---

## 2. Updated Pre-Flash Safety Audit — Full Tier 2 (`sec0..sec5`, 20 Static Sites)

Extends [`notes/20-pre-flash-safety-audit.md`](20-pre-flash-safety-audit.md) (which audited Tier 1) to our final live-verified **Tier 2** image (`cc_profiles/build/00_0100_40300020.cc.patched.bin`).

### Boot-Time Section Load Bounds (`0x60026d24`, 12 B/entry)
`c_start` copies Block 0 `0x60130000..0x61136000` in one contiguous DMA (`sub_60041acf` → `sub_60042276`), and the per-section descriptor table at `0x60026d24` covers every patched section:

| Section | Boot-Loaded RAM Range | Flash Source | Our Placement | Used / Cap |
|---|---|---|---|---|
| `sec0` | `0x60130000..0x601d7000` | `0x4040f000` | `.penf` `0x601d6c54..0x601d7000` | `940 / 940 B` |
| `sec1` | `0x60218000..0x603f8800` | `0x404f7000` | `.text` `0x603f8128..0x603f8800` | `1,752 / 1,752 B` |
| `sec2` | `0x60411000..0x6068f800` | `0x406f0000` | In-place hooks (`0x604a9ff7..0x6062cbe0`) | in-place |
| `sec3` | `0x606c6000..0x60a5f800` | `0x409a5000` | Hook 1 (`0x606cd4a8`) + `.tier1` `0x60a5f3b0..0x60a5f800` | `1,100 / 1,104 B` |
| `sec4` | `0x60aaa000..0x61042000` | `0x40d89000` | Hooks 9/9b (`0x60bc57e0`, `0x60c77556`) + `.tier2` `0x60fe2200..0x60fe2800` | `1,536 / 1,536 B` |
| `sec5` | `0x61042000..0x61132000` | `0x41321000` | `.tier2b` `0x61123ea0..0x61124000` | `348 / 352 B` |

- **`.bss` zeroing at boot:** `c_start` (`0x6002104d..0x60021096`) zeroes `0x61b83a40..0xa1c55b18`, which covers both `0xa1c18afb` (`latch`) and `0xa1c18afc` (`pack_ptr`).
- **Boot-time execution check of all 20 hooks:**
  - **Hooks 1–17:** Either gated behind `BSS_PACK_PTR != 0` (guaranteed `0` until first shutter half-press) or only entered when `mode == 9` post-boot.
  - **Hook 18 (`pool_mode_hook` @ `0x60520b34`, code in `sec0` @ `0x601d6c54`):** **Runs during boot** inside `0x6052090d` (TruePic VII SDRAM pool init). Verified boot-safe: `sec0` is resident before `sec2`, and `pool_mode_hook` is a pure register check (`cmp 9,d0; bne; mov 1,d0; jmp 0x60520b3c`) with **zero** RAM reads, **zero** stack usage, and **zero** function calls. In a flashed build, this automatically activates the `196.65 MB` SDRAM pool (`0xa1c2baec = 1`) at boot when the camera powers on in Color Creator — eliminating the manual Picture Mode toggle required during volatile-RAM testing.
  - **Hook 16 (`nr_hook` @ `0x6023fb30`, in `sec1`):** Checks `BSS_PACK_PTR != 0` immediately and falls back to stock until half-press.

### Verified `encode/repack.py` Dry-Run Fingerprint (Tier 2)
```text
image OLY_E_118_4100_0000_0000.BIN: 89,522,176 B, 4 blocks, round-trip OK
  block 0: kind 0x0100 addr 0x40300000 payload 21,364,672 B
block 0: patched payload differs in 5636 of 21,364,672 bytes (unchanged=False)
full vs original: 208 changed spans, encoded range [0x1b5c54..0x1460000]; localized to block 0 [0x0..0x1460000]: True
  checksum a7d3bc58 -> eebeb7a9

main-only update: 21,364,736 B  sha af69d359081fdc6348ba4ebcdcae9d6d8fa1f305cc70e69ac8be24c832ebc942
full   update:    89,522,176 B  sha cf64483556932326534f99cece52f6f3f85e4fca6178fbdcceef42afe561bd19
```

---

## 3. Next-Session Action Plan (Once Battery Is Charged)

### Track A — Finish Full `800×600` Color Creator UI Screenshots (Zero-Flash, ~5 min)
Already tested and confirmed working pixel-for-pixel on top 93 rows (`Wi-Fi`, `S-IS AUTO`, and top 3 px of Color Creator wheel header at `y = 90..93` on Plane 2).
1. Connect Wi-Fi `U_SHELL` and load only the 6 UI slices (`RP`, `RB`, `R2`, `RO`, `RK`, `RH`, 24-char length-less `file memload`, zero CPU2 hooks):
   ```powershell
   python cc_profiles/ushell.py --interactive "file memload RP a01d6c00" "file memload RB a03f8000" "file memload R2 a0fe2200" "file memload RO a0bc5600" "file memload RK a0c77400" "file memload RH a06cd400"
   ```
2. Half-press once, open Color Creator wheel, and dump with **decimal** lengths (`2048`, `512`, `537600`) — only 2 commands (~1.8 s) per full `800×600` capture:
   ```text
   file memdump P 618c5600 2048
   file memdump S 615e8500 512
   file memdump 2 bfcec800 537600
   file memdump 3 bfd6fc00 537600
   ```
   *(Use 1-char filenames `a`/`b`, `c`/`d`, `e`/`f`, `g`/`h`, `i`/`j` for 5 rapid grabs across Colour looks, `Vivid -4` B&W, and SCP.)*
3. Decode and composite over real test photos with `python cc_profiles/osd_screenshot.py --src D:\ --out osd_shots\ --bg photo.jpg`.

### Track B — Volatile-RAM Dry-Run of the SD Updater (`sub_60b5eea6`)
Before any real flash, inspect `0x60b5f180..0x60b5f500` in `disasm/em5ii.db` to locate the exact flash-commit call site after `0x60b5efc7` (`[firmup]...USR Gets`) and verify:
1. Run `verify_om_emu.mjs` (or a small `om-emu` check) on the **Tier 2** repacked container through `sub_60b5eea6(..., mode=2)` (re-running the Tier 1 check from `notes/20-pre-flash-safety-audit.md` §3 against the current Tier 2 binary).
2. Optionally place a temporary volatile-RAM return stub on the NAND write call in `sub_60b5eea6`, copy a test `DCOLYMP\E1184101.BIN` onto the SD card, and confirm the real E-M5 II updater discovers, reads, descrambles, checksums, and accepts the container live without writing a single byte to NAND.

### Track C — 5-Step Permanent SD Flash Ladder (Explicit User Approval + Full Battery Only)
> **Superseded by [`notes/23-flash-ladder.md`](23-flash-ladder.md):** a 9-step ladder (L0–L8) that
> follows upstream's one-feature-group-per-flash rule, with a data-only canary instead of a
> version-string edit, and per-step emulator verification through the camera's own updater
> validator (`cc_profiles/flash_ladder.py`).

Never emit a flashable image without explicit user request and `--i-understand-brick-risk`. Always keep an unmodified stock `4.1` main-only `E1184100.BIN` on hand.
1. **Step 1 (Stock SD update):** Emit unmodified stock Block 0 (`--patched em5ii_4.1/00_0100_40300020.decoded.bin --out-main DCOLYMP\E1184100.BIN`), test `OK + Power` SD update on E-M5 II with a full battery, confirm clean completion and boot.
2. **Step 2 (Stock restore verification):** Confirm repeating `OK + Power` with `E1184100.BIN` works reliably (establishes the revert path).
3. **Step 3 (Harmless canary flash + restore):** Patch a single visible version string (e.g., `"4.1"` → `"4.1C"` in the firmware info screen), flash via `DCOLYMP\E1184101.BIN`, confirm it displays `"4.1C"`, then restore stock `E1184100.BIN`.
4. **Step 4 (Minimal hook flash + restore):** Flash Block 0 with only `pool_mode_hook` (or a single no-op hook), verify cold boot, shooting, and stock restore.
5. **Step 5 (Full Tier 2 Caduceus Block 0 flash):** Flash the verified Tier 2 main-only container (`21,364,736 B`, SHA-256 `af69d359...`), verify cold-boot auto-activation of `0xa1c2baec = 1` + `E118MOD/LOOKS.BIN` + all Tier 2 FX with zero `U_SHELL` involvement.

### Track D — Follow-Ups After Permanent Flash Works
- ~~Update PR [`cakelesscoder/caduceus-ep7#74`](https://github.com/cakelesscoder/caduceus-ep7/pull/74) / `docs/BODIES.md` once permanent SD flashing is verified on hardware.~~ Done: the PR was updated to the flashed L6f build and merged 2026-12-11.
- Add a clean local end-user builder script (fetches stock E-M5 II `4.1` locally and builds `DCOLYMP/E1184101.BIN`, zero Olympus binaries redistributed).
- Optionally replace the build-time relocated PEN-F `3.1` 12-sector builder (`592 B` in `sec0`) with a clean-room MN103 implementation so users only need E-M5 II `4.1` firmware.

---

## 4. Track E — RAM-Tested SD-Card Patch Loader Hook (`C:\E118MOD\PATCH.BIN`)

> **Superseded — see [`notes/22-sd-patch-loader.md`](22-sd-patch-loader.md).** The runtime
> `PATCH.BIN` loader below crashed the E-M5 II on the first live half-press. It stored into
> image RAM, the same failure as upstream E-P7 test 7a ("never store into the loaded image").
> The branch now follows upstream's model instead: static hooks + an SD **plugin layer**
> (`PLUGIN.BIN` into a heap block, run via its cached alias, state in the heap). The plan
> below is kept for the record only.

An alternative/companion path to flashing full Caduceus Block 0 directly: build a **minimal 1-hook SD patch loader** and **validate the entire loader hook in volatile RAM first** via `U_SHELL` (loading only 2 slices — the tiny loader stub + its 1 trigger hook — and letting the loader itself pull the rest of Caduceus from `C:\E118MOD\PATCH.BIN` on the SD card!).

### Why This Is Great to Test in RAM First
- Cuts volatile-RAM bring-up from 23 `U_SHELL` commands down to **2 commands** (loader stub + trigger hook), proving the loader end-to-end on real hardware with **zero flash writes**.
- If we ever choose to flash only a single tiny loader hook into Block 0 later, the exact same binary stub has already been proven in `om-emu` + live RAM.

### Minimal Safe `PATCH.BIN` Format (Verify Entire File Before Writing Any Byte)
- Header (`16 B`):
  - `+0`: magic `"E11P"` (`u32`)
  - `+4`: version (`u16 = 1`) + patch-record count (`u16`)
  - `+8`: total payload byte length (`u32`)
  - `+12`: **CRC-32** of `[0..12]` + entire payload (computed in a temporary `scheap_phyalloc` buffer **before** touching any code RAM; missing or bad-CRC file → free buffer and leave camera 100% stock!)
- Records (each `{ u32 dst_vma, u32 len, u8 bytes[len] }`):
  - **Order:** Write all 5 code-section blobs (`sec0`, `sec1`, `sec3`, `sec4`, `sec5`) **first**, then apply the 20 hook sites (with `hls_hook` **last**).
  - **Address whitelist:** Reject any record outside `0x60130000..0x61136000`; write via uncached alias `dst_vma | 0x40000000`.
  - **One-shot latch:** Uses a dedicated uncached `.bss` byte so the loader runs at most once per power-on.

### Critical E-M5 II Hardware Hazards to Check First (Next Session)
1. **CPU2 Live View race (observed live on `RS` @ `0x604df2b6`):**
   - Overwriting `IMGPRO` hooks (`0x604df2b6`, etc.) while CPU2 is actively running Live View 30×/sec can tear a multi-byte jump or hit stale CPU2 I-cache (`[SYS WANA] Genba Ha CPU2 !`).
   - **Check in `disasm/em5ii.db` first:**
     - Locate the **post-SD-mount, pre-Live-View** boot hook candidate (and check whether SD mount completes before or after `0x6052090d` SDRAM pool init).
     - Locate E-M5 II `4.1`'s **D-cache flush / I-cache invalidate** routines (for both CPU1 and CPU2 if cross-CPU cache sync exists).
   - **During volatile-RAM testing:** Trigger the loader while the camera is in **Menu** (Live View paused, CPU2 idle) — or test with an explicit 1-shot trigger hook before enabling Live View hooks — and dump/verify all 23 slices back against `00_0100_40300020.cc.patched.bin` using `make_ram_test_files.py --verify-dumps`.
2. **Prior art already in this repo:**
   - See [`notes/05-sd-loader-design.md`](05-sd-loader-design.md), [`notes/08-loader-stub.md`](08-loader-stub.md), [`notes/17-ushell-command-table-and-cache.md`](17-ushell-command-table-and-cache.md), and the `archive/legacy-plugin-master` branch for earlier SD-loader / cache findings.

