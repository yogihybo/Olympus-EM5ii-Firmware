# Note 22 — Track E: SD `PATCH.BIN` Loader Hook (E-M5 II 4.1)

**Body:** Olympus E-M5 Mark II (`0x1180`), firmware 4.1. "Caduceus" below always means
**our E-M5 II port** of the upstream E-P7 project, i.e. the image
`cc_profiles/build/00_0100_40300020.cc.patched.bin`, never E-P7 firmware.
**Branch:** `sd-patch-loader` · **Status:** v2 built + om-emu verified (38/38); v1 crashed live.
Nothing flashable has been emitted.

Implements Track E from [`notes/21`](21-permanent-sd-flash-handoff.md) §4: a small resident
loader that, on the first half-press, reads `C:\E118MOD\PATCH.BIN` and installs the E-M5 II port
(Tier 2: 5 caves + 20 hooks) into RAM. A volatile-RAM bring-up is **2** `U_SHELL` memloads
instead of 23. If a 1-hook flash is ever chosen, the flashed bytes are exactly the ones tested here.

| File | Role |
|---|---|
| [`cc_profiles/patch_loader.s`](../cc_profiles/patch_loader.s) + [`.ld`](../cc_profiles/patch_loader.ld) | Loader v2, 824 B @ `0x60404000` (sec1→sec2 gap) |
| [`cc_profiles/make_patch_bin.py`](../cc_profiles/make_patch_bin.py) | Builds `PATCH.BIN`, loader image, 2 RAM slices, manifest; Python mirror of the loader rules |
| [`cc_profiles/verify_patch_loader.mjs`](../cc_profiles/verify_patch_loader.mjs) | Runs the real loader bytes in om-emu: **38/38 PASS** |
| [`cc_profiles/patch_ram_test.py`](../cc_profiles/patch_ram_test.py) | Live gap pre-check + read-back commands + dump verifier |
| [`cc_profiles/build_patch_loader.sh`](../cc_profiles/build_patch_loader.sh) | Assemble → build → verify (run `build.sh` first) |

## Live test 1 (v1) — camera froze and restarted (2026-12-04)

v1 placed the loader at `0x603f8128` (the sec1 cave, same address as the port's `hls_hook`)
and ran it **only through the uncached `0xa0…` alias**, with the copy loop in the sec2 tail
(`0x6068f790`) and a 16 KiB buffer. All three memloads (`LM`/`LA`/`LT`) returned
`status = 0x0000` while in the Menu, and the camera stayed up. On the first half-press
(Live View running) it froze and rebooted. No crash log was written to the card.

**Root-cause analysis** (static; no crash log available):
1. **Patching CPU2 code under a running Live View.** Most likely. The image-pipeline hooks run on
   CPU2 every frame. Two hooks straddle a 32-byte cache line (gamma `0x604de05f`, WB-shift
   `0x604e3a5d`, plus tone `0x604e036d` on 16-byte lines), so a mix of a stale and a fresh line
   on CPU2 is a corrupt instruction. This matches the CPU2 NMI already seen in the 23-slice
   bring-up when the selector hook was written during Live View, and why loading in the Menu
   worked there.
2. **Instruction fetch from the uncached alias.** Unproven on this SoC: the stock firmware never
   branches into `0xa0000000–0xbfffffff`, and all earlier live tests executed cached.
3. **`scheap_phyalloc(16384)`.** Only 8192 had been exercised live (by the LOOKS loader).
4. Ruled out: the `LA` window's stock bytes (`0x6068f600..0x6068f790`, a LUT + function-pointer
   table, no direct references; memload rewrites identical values).

## v2 design (removes all three suspects)

1. **Resident loader in the sec1→sec2 gap, cached.** `0x603f8800..0x60411000` is 100 KB of
   `0xFF` in the image, RAM-resident through the single boot DMA (`0x60130000→0x61136000`). The
   firmware's only reference is the section-end boundary constant (two more hits are data
   mis-decoded as code). The loader lives at `0x60404000` (1 KiB window) and runs from the
   **cached** alias. `PATCH.BIN` may never write the gap, so the loader is never overwritten and
   CPU1 never holds stale lines of it. The live test dumps the window first to prove it is still
   `0xFF` at runtime.
2. **3-state byte** `pl_state`: 0 idle, 1 done-stock, 2 applied. State 2 forwards every event to
   `hls_hook + 7`, so a stale CPU1 I-cache copy of the HLS site (`jmp 0x60404000`) behaves
   exactly like the rewritten site (`jmp hls_hook`).
3. **8 KiB buffer** (`PATCH.BIN` is 6,196 B).
4. **Procedure: half-press while the Menu is still open**, so the records land while CPU2 /
   Live View is paused. Leaving the Menu then restarts Live View on the new code (the same
   condition the working 23-slice tests had).
5. Unchanged from v1: validate everything before writing (size, magic `E11P`, version, fw id
   `0x11804100`, size field, zlib CRC-32, per-record window, **expected original bytes vs live
   RAM** for hooks); writes go through `dst + 0x40000000`; PSW.IE masked during the copy; caves
   first, then hooks, HLS site last; `hls_hook` chain check at `0x603f8128`.

## `PATCH.BIN` format (LE)

```
+0  "E11P"  +4 u16 version=1  +6 u16 count (1..64)  +8 u32 fwid 0x11804100
+12 u32 file size  +16 u32 crc32(zlib) of [0..16) || [20..size)  +20 12 B reserved
+32 records, 4-aligned: u32 dst (0x60.. VMA), u16 len, u16 flags
    flags=1 CAVE : new[len]              inside one of the 5 free tails
    flags=0 HOOK : orig[len] new[len]    len <= 16, block 0, outside 0x603f8800..0x60411000
```

## Verification (offline)

- `make_patch_bin.py`: loader image + `PATCH.BIN` == E-M5 II port image byte-for-byte (+ the
  resident loader); the same file is rejected on stock RAM and on already-patched RAM.
- `verify_patch_loader.mjs` (om-emu, image writable at both aliases): happy path (exact image,
  LOOKS loaded on the same half-press, buffer freed, SP / callee-saved regs / PSW.IE restored,
  IE masked during apply, **zero uncached instruction fetches**), next half-press, stale-site
  entry, a positive CRC control, and 28 rejection cases. Each rejection leaves the image
  identical except `pl_state = 1`, and later half-presses are no-ops.
- Unchanged port build: `verify_om_emu.mjs` 120/120. `build.sh` now writes the
  `manifest.json` the verifier reads.

## Live test 2 procedure (v2)

Card root: `LM`, `LT`; `E118MOD\PATCH.BIN`, `E118MOD\LOOKS.BIN`. Fresh power-on (no other
slices loaded), Wi-Fi shell, **Menu open**. One shell connection per power-on, so all steps run
in one session:
1. `file memdump LG a0404000 1024`. Card → PC is not needed: if the dump replies
   `status = 0x0000`, continue. The gap is verified later from the card with `--gap`.
2. `file memload LM a0404000` → `file memload LT a06cd400` (trigger last).
3. Half-press **with the Menu still open**. Then leave the Menu and check the Color Creator wheel
   (Slot ≥ 1 shows a look name).
4. Read back: `patch_ram_test.py --commands` (25 dumps), then on the PC
   `patch_ram_test.py --gap <card>/LG --verify <card>`.

## Remaining risks / open items

- If half-press in the Menu does not reach the HLS task before Live View restarts, the CPU2
  hazard remains. The next mitigation is a trigger that runs only while Live View is stopped.
- Stale D-cache on the Color Creator jump-table slot (`0x6062cbe0`, read as data): stock
  behaviour until the line is evicted (same as the shell test).
- `pool_mode_hook` runs at boot, before the loader, so the manual Picture Mode toggle is still
  needed in RAM tests and in a flashed **loader-only** image.
- **This runs code from the SD card**, reversing the notes/18 property. CRC is integrity, not
  authenticity: anyone who can write the card can install code. Treat it as a dev path unless
  that trade-off is accepted.
- **Flash:** `00_0100_40300020.loader.patched.bin` is the decoded 1-hook image; emitting or
  flashing it still goes through the notes/21 Track C ladder.
