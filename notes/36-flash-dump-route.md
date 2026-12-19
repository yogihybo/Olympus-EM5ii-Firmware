# 36 — Reading flash with the stock U_SHELL `flash` group (bootloader dump route)

Date: 2026-12-11 · Status: **static finding only; nothing run on the camera** · Follows notes/17
(U_SHELL command table, where `flash` is banned), notes/11 (partitions), notes/34 §12–13

## Why this matters

notes/34 §13 (on `archive/plugin-structure`) says the gap/tail flash is "not even readable at runtime" and
that there is "no zero-risk static path to settle H2/H3" because there is no bootloader dump. The
stock U_SHELL `flash` group, which notes/17 banned as a whole, has one read-only command that may
reach the bootloader: `flash p dump`, a raw NAND page dump. Its help text also advertises a logical
`dump`, but that command does not exist in this build (below), and the logical read that does exist
(`oly fmem`) is unsafe. So the gap flash stays unreadable in practice; the bootloader may be
readable page by page. A dump would show:

- whether boot stage 2 carries its own `[firmup]` SD updater, as fishcu reports for the E-M10
  (below). If it does, a broken main firmware may still be recoverable, which would soften the
  notes/34 §10 recovery caveat;
- possibly where the per-section copy limits live (notes/34 H2/H3).

## The `flash` group (block 0, firmware 4.1)

Handler `0x600740bb` (notes/17). Subcommand names are compared with `sub_60133771` (strcmp);
strings sit at `0x600a09c0..0x600a11c8`.

**The help text is stale; the code is what counts.** The help (`0x600a0d33`..) lists a "[Common]"
`dump [fmem_addr(HEX(80000000))] : dump 1KB` that would read logical flash. This build has no such
command. Every name compare in the handler (`0x600740bb..0x60074c13`):

| Level | Names compared (address of the compare) |
|---|---|
| `flash <x>` | `oly` (`0x600740d4`), `trace` (`0x6007427e`), `log` (`0x600742a9`), `addr` (`0x60074353`), `p` (`0x60074430`) |
| `flash oly <x>` | `fmem` (`0x600740e9`), `help` (`0x600741b8`) → `mode` (`0x600741cf`) |
| `flash p <x>` | `read` (`0x60074447`), `addbb` (`0x60074625`), `speed` (`0x60074675`), `dump` (`0x600746d8`), `write` (`0x60074854`), `running` (`0x6007494e`), `makebbm` (`0x60074a52`), `showbbm` (`0x60074a6f`), `erase` (`0x60074a8c`) |

The only `dump` string reference in the image is the one under `p`. So `dump`, `speed` and
`running` exist only as `p` (raw NAND) commands.

| Command | What it does | Verdict |
|---|---|---|
| `flash addr` | Prints the partition bases: `adj_addr`, `mode0_addr`, `mode1_addr`, `param0_addr`, `param1_addr`, `lensfav_addr`, `usr_addr`, `pict_addr`, `osd_addr`, `sound_addr` (`0x600a0b3a`..) | Expected harmless; handler past the compare not yet traced |
| `flash oly fmem <addr> <size> <mode>` | Logical flash operation, traced below | **Do not use**: write/erase by mode, and its read lands in image RAM |
| `flash oly help mode` | Prints the mode list | Harmless (prints only) |
| `flash p dump <addr>` | One raw 2 KB NAND page + spare, printed (traced below) | **The candidate route** (physical NAND) |
| `flash log`, `flash trace` | Access log / API trace | Untraced |
| `flash p read/write/erase/addbb/makebbm/running/speed` | Raw read into DRAM, write, erase, bad-block add, BBM rewrite ("and ROM Write"), test loops | **Dangerous**: never |

### `flash oly fmem`, traced: not usable

At entry the handler sets `*(0x6115119c) = 0xa1000000` (`0x600740c4`). `fmem` parses the flash
address (`%x`), size (`%d`) and mode (`%x`) with `sub_601325b0`, then:

- `mode & 0xff00 == 0` (modes `000`, `002`): fills the buffer at `0xa1c5cb40` with the byte `0x5a`
  (`sub_600222d7(buf, 0x5a, 128)`) and passes it to `sub_60073bd2`, which sends a **write** through
  `0x6011dad3`, the NAND block writer (the same one the updater uses, notes/34 §12). Writing test
  pattern to flash.
- otherwise: prints "ram_addr use mdump" and passes `0xa1000000` as the RAM buffer.
  `sub_60073bd2` dispatches on the mode's high byte: `0x2xx` erase (`0x6011dced`), `0x1xx` read
  (`0x6011da4b`).

So a read (`101`) lands at fixed `0xa1000000` = cached `0x61000000`, inside the boot-loaded image
range (`0x60130000..0x61136000`). That is a store into image RAM (memory rule: no CPU stores into
image RAM; it crashed the E-P7 test 7a and our first PATCH.BIN loader). One wrong mode digit is a
flash write or erase. Not usable.

`oly help mode` list (`0x600a09f6`..): `000 BML_NormalWrite`, `002 BML_AdwordWrite`,
`101 BML_NormalRead`, `102 BML_AdwordRead`, `200 BML_Erase`, `300 STL_Write`, `400 STL_Read`,
`500 STL_Delete`, `601 STL_Iinit`, `602 STL_Format`, `603 STL_Open`, `604 STL_Close`.
(BML = block management layer, STL = sector translation layer; the logical→physical map of notes/11.)

### `flash p dump`, traced (`0x600746d8`..)

`sub_601325b0` parses the address argument (`%x`); `sub_60023526` returns a buffer (no size
argument: probably a fixed driver buffer, its location not yet traced); the pointer goes to
`0x6115119c`/`0x611511a0`. `sub_600219cf(buf, 2048, addr)` reads one 2 KB page and the handler
prints "Main Area" as 128 rows of `%08X : %04X ×8`; `sub_60021af5` reads the spare area and prints
"Spare Area". Timing lines use `sub_60022ee0`. No write or erase call on this path.

It reads **physical** NAND, below the logical→physical map. Still open:

- the address unit (byte offset or page number), and how the address is bounded;
- where the `sub_60023526` buffer is (it must not be image RAM);
- where the bootloader sits physically. NAND boot ROMs normally start at physical block 0, and the
  boot area is usually outside the wear-levelled pool, but that is an assumption until a page reads
  back as a plausible boot header.

## Outside reference: E-M10 boot chain (fishcu/oly_fw_analysis)

`docs/boot/e-m10/RECOVERY.md` (E-M10 Mark I, firmware 1.4; boot-chain claims attributed to
cmdada, not independently disassembled there):

- mask ROM at `0x40000000` → stage 1 (logical `0x40000000`, `0x7800` B, runs at `0x47001000`) →
  stage 2 (logical `0x40020000`, `0x31800` B: filesystem, flash services and the `[firmup]` card
  updater) → main at `0x40300000`;
- the stock E-M10 package's components all start at `0x40300000` or above;
- cmdada reports a **simulated** SD update aimed at `0x40000000` that passed the updater's guard
  (write mode `0109`) and reported success: hand-made valid packages are not automatically harmless;
- OK + power-on recovery reported to work on the E-M10 with a good update file;
- their SYSDUMP plugin reads `0x40000000..0x40300000` in 64 KiB chunks through the native flash
  read routine; the doc warns that a full export includes per-camera calibration, serials and
  settings.

Not checked on the E-M5 II. Our updater trace (notes/34 §10, task 95 in block 0) still stands
until a dump shows otherwise.

## Plan (not approved for the camera yet)

1. **Offline:** finish the `flash addr` and `flash p dump` traces: `sub_600219cf` /
   `sub_60021af5` down to the controller (read only), the address unit and bounds, and where the
   `sub_60023526` buffer is. Dry run in the emulator.
2. **`cc_profiles/ushell.py`:** a narrow allowlist, exactly `flash addr` and
   `flash p dump <hex>` with the address limited to the bootloader's size (384 KiB from physical 0,
   in whatever unit step 1 finds). Every other `flash` command stays refused, `oly` included.
3. **Camera:** `flash addr` first (no sensitive data, proves the route). Then `flash p dump 0`;
   if it is a plausible boot header, loop the remaining pages (192 × 2 KB) over the one allowed
   connection and reassemble. If page 0 is not a boot header, stop and rethink rather than scan.

## Rules for the dump

- Read only. Reading cannot brick the camera; the risk is mistyping into a write path, which the
  allowlist removes.
- **Stop at the bootloader's end** (logical `0x40060000`, 384 KiB). `0x40060000..0x40300000` holds
  this camera's calibration, serials and settings (notes/11). Do not dump it. Physical pages past
  the boot area may hold any partition's data, so do not scan beyond it.
- The dump is Olympus code: keep it local (gitignored `firmware/`), never commit or publish it.
  Commit only addresses, sizes and hashes.
- This relaxes notes/17's "never run `flash`" for the two allowlisted forms only, by the user's go.

## Correction to the 2026-12-11 message to the plugin session

The note sent to the other session named `flash dump 80000000` (logical) as the route and said the
gap flash might be readable. Both were wrong: there is no logical `dump` in this build, and
`oly fmem` reads into image RAM. The candidate is `flash p dump` (physical) for the bootloader only.
