# Note 22 — Track E: SD `PATCH.BIN` Loader Hook (built + om-emu verified, not yet on camera)

**Date:** 2026-12-04 · **Branch:** `sd-patch-loader` · **Status:** offline only. Nothing has
been loaded onto the camera and nothing flashable has been emitted.

Implements Track E from [`notes/21`](21-permanent-sd-flash-handoff.md) §4: a minimal loader
that, on the first half-press, reads `C:\E118MOD\PATCH.BIN` and installs all of Caduceus
Tier 2 (5 caves + 20 hooks) into RAM. A volatile-RAM bring-up needs **3** `U_SHELL` memloads
instead of 23. If a 1-hook flash is ever chosen, the flashed bytes are exactly the ones tested here.

| File | Role |
|---|---|
| [`cc_profiles/patch_loader.s`](../cc_profiles/patch_loader.s) + [`.ld`](../cc_profiles/patch_loader.ld) | Loader (`pl_main` 724 B in sec1 tail, `pl_apply` 95 B in sec2 tail) |
| [`cc_profiles/make_patch_bin.py`](../cc_profiles/make_patch_bin.py) | Builds `PATCH.BIN`, the loader image, 3 RAM slices; Python mirror of the loader rules |
| [`cc_profiles/verify_patch_loader.mjs`](../cc_profiles/verify_patch_loader.mjs) | Runs the real loader bytes in om-emu: **36/36 PASS** |
| [`cc_profiles/build_patch_loader.sh`](../cc_profiles/build_patch_loader.sh) | Assemble → build → verify (run `build.sh` first) |

## Design decisions

1. **Shared entry address.** The loader's entry is `0x603f8128`, the same address where Caduceus
   puts `hls_hook`. The HLS site (`0x606cd4a8`) is patched to `jmp 0xa03f8128` (the **uncached**
   alias). The loader is linked at `0xa0…` VMAs and only ever runs uncached, so it never leaves
   CPU1 I-cache lines over the code it replaces. After apply, the bytes at `0x603f8128` *are*
   `hls_hook`. The loader refuses any `PATCH.BIN` whose record there doesn't start with
   `hls_hook`'s exact `call Wait_Event,[d2,d3,a2,a3],0x54`. So if CPU1 still has the old site
   bytes cached, the stale `jmp 0xa03f8128` still lands on valid code (verified).
2. **The apply loop lives where nothing is written.** `pl_main` is overwritten by the sec1
   cave record it applies, so the copy loop (`pl_apply`) sits in the sec2 tail
   (`0x6068f790..0x6068f800`, 112 B). Caduceus doesn't use that tail, and `PATCH.BIN` may never
   target it. After apply it is dead code (the only byte-level difference from the plain
   Caduceus image).
3. **Validate everything, then write.** File size 48..16384, magic `E11P`, version 1, fw id
   `0x11804100`, size field, zlib CRC-32, every record's window, and for hook records the
   **expected original bytes against live RAM** (read uncached). The orig check pins the exact
   base firmware + loader state: stock 4.1 without the loader, an already-patched camera, or
   another fw version all fail safe. Any failure → free buffer, resume stock, latch set.
4. **Address policy (not a blanket block-0 range).** CAVE records: whole range inside one
   of the 5 free tails (sec0/1/3/4/5, notes/02), no orig bytes. HOOK records: ≤ 16 B, inside
   `0x60130000..0x61136000`, outside the apply window, orig bytes must match. No wraparound.
5. **Writes go through `dst + 0x40000000`.** That is the uncached alias. `notes/21` §4 wrote
   `| 0x40000000`, which is a no-op on `0x6…` addresses; fixed there.
6. **IRQs masked during apply** (`mov psw,d3; and 0xf7ff,psw … mov d3,psw`, the firmware's own
   idiom). That way no CPU1 task can run a half-written hook. Records are applied caves first,
   then hooks in address order, with the HLS site last.
7. **Same-half-press chain.** After apply, `pl_apply` frees the buffer, restores
   `d2,d3,a2,a3`, the event in `d0` and `sp`, then `jmp 0x603f812f` (`hls_hook` + 7). As a
   result `LOOKS.BIN` loads on that same half-press.
8. **One-shot latch** = last byte of `pl_main` (boot DMA re-zeroes it; overwritten by Caduceus on success).

## `PATCH.BIN` format (LE)

```
+0  "E11P"  +4 u16 version=1  +6 u16 count (1..64)  +8 u32 fwid 0x11804100
+12 u32 file size  +16 u32 crc32(zlib) of [0..16) || [20..size)  +20 12 B reserved
+32 records, 4-aligned: u32 dst (0x60.. VMA), u16 len, u16 flags
    flags=1 CAVE : new[len]
    flags=0 HOOK : orig[len] new[len]   (len <= 16)
```
Current build: **6,192 B, 25 records** (5 cave = 5,676 B, 20 hook), CRC `82e35a88`.

## Verification (offline)

- `make_patch_bin.py` self-check: loader image + `PATCH.BIN` == Caduceus Tier 2 image
  byte-for-byte (outside the dead apply loop). The same file is rejected on stock RAM and on
  already-patched RAM.
- `verify_patch_loader.mjs` (om-emu, image mapped writable at both aliases): happy path
  (exact image; LOOKS loaded on the same half-press; buffer freed; SP, all callee-saved
  regs and PSW.IE restored; IE masked during apply), next half-press, stale-I-cache entry,
  a positive control proving the CRC helper is right, and **27 rejection cases** (bad CRC,
  magic, version, fw id, size, counts, orig mismatch, apply-window, out-of-block, oversize
  hook, cave escapes, wraparound, bad flags, missing/forged entry, size limits, OOM, fopen
  fail, short read). Each one leaves the image byte-identical except the latch, and later
  half-presses are no-ops.
- Unchanged Caduceus build still **120/120** (`verify_om_emu.mjs`).
- Fixed a pre-existing bug: `build.sh` wrote `build.json` but the verifier reads
  `manifest.json` (stale file masked it in the main checkout).

## Proposed volatile-RAM test (not run; needs a charged battery)

1. Fresh power-on (the caves must be stock; a camera with the 23 slices already loaded is
   correctly rejected by the orig check). Card: `E118MOD/PATCH.BIN`, `E118MOD/LOOKS.BIN`,
   and `LM`, `LA`, `LT` from `cc_profiles/build/patch_loader/` in the root.
2. Open the **Menu** first (Live View paused), then:
   `file memload LM a03f8000` → `file memload LA a068f600` → `file memload LT a06cd400` (**trigger last**).
3. Leave the menu and half-press once. Then, as in notes/19: Picture Mode toggle for the SDRAM
   pool, Color Creator slots, Live View, captures.
4. Read back for proof: `file memdump` the 23 windows and compare them to
   `00_0100_40300020.cc.patched.bin` (`make_ram_test_files.py --verify-dumps` style).

## Remaining risks / open items

- **CPU2 torn-write / stale I-cache race** (notes/21 §4.1). Unchanged in kind from the 23-slice
  test, but the window is much shorter (an IRQ-masked burst instead of seconds of shell
  writes). IRQ masking does **not** stop CPU2, so it still matters if the half-press happens
  while Live View is running. Mitigation for now: the menu-first procedure above. A real fix
  would need a trigger hook that fires after the SD card mounts and before Live View starts
  (still not located in `em5ii.db`).
- **Stale D-cache** on the Color Creator jump-table slot (`0x6062cbe0`, read as data). Same as
  the shell test: it behaves stock until the line is evicted.
- **`pool_mode_hook` runs at boot**, before any half-press, so the loader installs it too late.
  The manual Picture Mode toggle is still needed. A flashed **full** Caduceus image doesn't have
  this problem; a flashed **loader-only** image does.
- **This runs code from the SD card.** That reverses the notes/18 audit property ("zero
  executable code loaded from SD"). Code is only installed into fixed caves/hook sites after
  CRC + orig + window checks. CRC is integrity, not authenticity: anyone who can write the card
  can install code. Treat this as a dev/iteration path unless that trade-off is accepted.
- **Coupling:** `PATCH.BIN` must keep `hls_hook` first at `0x603f8128`, and Caduceus must keep
  the sec2 tail free. Both are asserted by the builder and enforced by the loader.
- **Flash:** `00_0100_40300020.loader.patched.bin` is the 1-hook block image (loader + trigger).
  It is decoded only. Emitting or flashing it still goes through the notes/21 Track C ladder.
