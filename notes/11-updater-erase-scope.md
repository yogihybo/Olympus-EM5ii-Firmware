# 11 — Updater erase scope: the bootloader is a separate partition (2026-12-02)

Last pre-flash item from notes/09/10: does the SD updater erase only the main
component, leaving the bootloader intact? **Answer (static, high confidence): yes
— the main (E118) update only addresses flash partitions at ≥0x40300000; the
bootloader and the settings/calibration partitions are separate, lower partitions
with their own update paths and are not targeted by any block in a main update.**

## The flash partition table (read first-hand from block 0)
A registration run at `0x600743c0..` calls `sub_600232bd(name, base)` for each
named flash region (`name` ptr in `a0`, base address in `d0`). Resolved:

| partition name | base | role | in our E118 update? |
|---|---|---|---|
| `adj_addr`      | 0x40060000 | AF/sensor adjustment | no |
| `mode0_addr`    | 0x400c0000 | mode bank 0 | no |
| `mode1_addr`    | 0x400e0000 | mode bank 1 | no |
| `param0_addr`   | 0x40100000 | params 0 | no |
| `param1_addr`   | 0x40120000 | params 1 | no |
| `lensfav_addr`  | 0x40140000 | lens favourites | no |
| **`usr_addr`**  | **0x40300000** | **main firmware (user area)** | **block 0 / kind 0x100** |
| `osd_addr`      | 0x41760000 | OSD/graphics | block 1 / kind 0x101 |
| (unnamed here)  | 0x43160000 | — | block 2 / kind 0x106 |
| `pict_addr`     | 0x46260000 | picture/UI assets | block 3 / kind 0x102 |

`usr_addr = 0x40300000` is our main component **exactly**, and block 0's size
`0x1460000` (21,364,672 B) fills `usr_addr` right up to `osd_addr` (0x41760000) —
a clean partition boundary. Our four update blocks target **0x40300000 /
0x41760000 / 0x43160000 / 0x46260000**, all **≥ 0x40300000**.

## Why the bootloader is safe
- The firmup partition map begins at **`adj_addr = 0x40060000`**. Everything below
  that — **0x40000000..0x40060000 (384 KiB)** — is outside the firmup-managed data
  partitions: the **IPL/bootloader** loaded by the SoC at reset. (This refines
  notes/09's "0x40000000..0x40300000 bootloader"; 0x40060000..0x40300000 is in
  fact the settings/calibration partitions above.)
- A **main (E118) update writes each component to its named partition by the
  destination address in the block header** (data-driven; the modeled
  `penf_update_probe` writes to the block's physical address, and our headers say
  0x40300000/0x41760000/0x43160000/0x46260000). None is below 0x40300000, and all
  are 128 KiB-aligned, so erase units start **at** 0x40300000, never lower.
- The **bootloader has its own update path**: on the PEN-F twin, boot is updated
  via **`S122????.BIN` → logical `0x80000000`**, distinct from the main `E`-file
  (oly_fw_analysis `docs/boot/pen-f/RECOVERY.md`). The E-M5 II has the **same
  split** — `S118????BIN` exists alongside `E118????BIN` (and the per-component
  `G/H/W/A/M/V/D/T/I/K/N` siblings), plus a `CapBoo_BootManager.cpp` / `Boot_LBA`
  subsystem. We ship an **E-file only**, so the S/boot path is never invoked.
- NAND is accessed through a **logical→physical block map with wear-levelled block
  replacement** (`docs/boot/pen-f/FLASH_READERS.md`): writes target logical
  partitions, the translation layer handles physical placement. Boot is a
  separate logical region from the main component.
- Malformed packages don't get a partial write: the updater **rejects a stale/bad
  checksum (0x3211) before any flash-backend request** (RECOVERY.md; notes/09).

## Scope / caveats (honest)
- This proves the updater's component writes are **partitioned** and our file
  targets **only partitions ≥0x40300000**, so a main flash does not erase the
  bootloader or the settings/calibration region. It does **not** independently
  trace the erase primitive's byte-range for every code path, and it does **not**
  establish a working **recovery** if the bootloader were somehow corrupted by
  other means — upstream has found **no** immutable OK-button boot ROM or USB
  rescue loader for this family (notes/09; RECOVERY.md). "Won't boot" from a bad
  *patch* remains potentially SD-unrecoverable — but the patch itself is now
  emulation-clean and fail-safe (notes/10).
- Prefer the **main-only** package (touches only usr/osd/block2/pict), keep a
  stock `E118????.BIN` for re-flash, and never flash the `S118` boot file.

## Pre-flash checklist — now all three analysis items resolved
1. ✅ `EVENT_HALFPRESS = 0x02000100` — 5 independent static sites (notes/04).
2. ✅ class-2 heap serves a 16 KiB block, fail-safe on exhaustion (notes/07).
3. ✅ updater erase scope — main update is partition-bounded ≥0x40300000; boot is
   a separate partition with its own S-file path (this note).

Remaining before any real flash are **operational**, not analysis: confirm the
exact SD filename digits against a genuine OM-System E-M5 II update, and have a
tested stock-restore path on this specific body. **No flashing is done here.**
