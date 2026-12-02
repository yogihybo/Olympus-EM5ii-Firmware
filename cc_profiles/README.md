# `cc_profiles/` — Color Creator 30-Profile PEN-F COLOR Port (Static Hooks + Data-Only `PROFILES.BIN`)

Implemented on branch `color-creator-profiles` following [notes/18-independent-review.md](../notes/18-independent-review.md).

## Design

- **Static hooks + statically-relocated PEN-F builder in section-1 tail (`0x603f8128`)** — ~1.0 KB total (fits easily in section 1's 1,752-byte loaded tail; section 1 loads strictly before sections 2, 3, and 4).
- **Zero runtime writes to loaded code RAM** — the only runtime writes go to two verified zero-ref `.bss` slots (`0xa1c18afb` latch, `0xa1c18afc` `pack_ptr`, cleared at boot) and an uncached `scheap_phyalloc(2048)` data buffer.
- **Zero I-cache invalidation / multi-core coherency hazards** — all code is static from boot; `PROFILES.BIN` is pure data in uncached RAM.
- **Color Creator dial (`Fn2` + wheel, `IMGPRO_PICTURE_MODE == 9`)** selects up to **30 PEN-F 12-sector COLOR profiles** (`ucColorCreatorHue` = `0..29`) with built-in power-cycle & MySet persistence and **zero stock picture modes lost**. Any inactive slot (`active: false`) or slot `>= n_prof` runs **100% stock Color Creator**.

## Files

| File | Role |
| --- | --- |
| `cc_stub.s` | Static `hls_hook` + `PROFILES.BIN` data loader + `cc_chroma_hook` + `cc_selector_hook` + reserved PEN-F builder/gain slots |
| `em5ii_cc.ld` | Linker script (`0x603f8128`, verified firmware/BSS symbols) |
| `build_and_patch.py` | Injects local PEN-F 3.1 builder + statically-relocated gain pointers and patches the 3 static hooks into a copy of block 0 |
| `profiles.json` | SD-editable profile definitions (slot `0..29`, `active`, 12 saturation values `-5..+5`) |
| `pack_profiles.py` | Generates `C:\E118MOD\PROFILES.BIN` (pure data + CRC-32; no assembler or PEN-F binary needed to change profiles) |
| `verify_om_emu.mjs` | Real-ISA MN103/AM33 verification via `om-emu/emu/src/core/` with `K_ROM` (read-only) image + byte-exact PEN-F parity |
| `build.sh` | One-command build + pack + `om-emu` verification + OE round-trip check |

## Build & Verify (host-only, never flashes)

```bash
bash cc_profiles/build.sh
```

To edit profiles later (no rebuild/reflash needed):

```bash
python cc_profiles/pack_profiles.py --in cc_profiles/profiles.json --out cc_profiles/build/PROFILES.BIN
```

Copy `PROFILES.BIN` to `C:\E118MOD\PROFILES.BIN` on the SD card.
