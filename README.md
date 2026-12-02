# Olympus E-M5 II Firmware — COLOR profile port (SD-card loader)

Porting the open-source [`em5ii-fw`](https://github.com/harshmandan/em5ii-fw) /
Caduceus (Apache-2.0) color-profile firmware work — and the
[`caduceus-ep7`](https://github.com/cakelesscoder/caduceus-ep7) SD-card loader
design — onto the Olympus OM-D E-M5 Mark II (body code `0x1180`, firmware 4.1,
`OLY_E_118_4100_0000_0000.BIN`).

Personal reverse-engineering / modding of **my own camera**. All upstream code is
Apache-2.0 and used with credit. **Nothing here flashes a camera.**

## Approach — flash a tiny loader, iterate looks from an SD card

Instead of baking each change into a reflash, flash a small, fail-safe **loader**
once; the actual payload (color profiles, etc.) lives in a **card file** the
loader validates and runs on demand. Iterating becomes a file copy, not a
reflash. This is the caduceus-ep7 model, ported to the E-M5 II.

```
 half-press ─▶ HLS_EVENT task ─▶ [our hook @0x606cd4a8] ─▶ loader stub
                                                            │ (first press only)
                                   scheap_alloc(16KiB) ─────┤
                                   fopen C:\E118MOD\PLUGIN.BIN, validate
                                   magic/fwid/size/CRC-32 ───┤
                                   calls plugin(api_table, buf)
                                                            ▼
                               resume original: mov d0,(a2) ─▶ event continues
```

## Status — loader implemented, emulation-clean, pre-flash analysis complete

| Component | Where | State |
|---|---|---|
| Hook + loader + CRC-32 + API thunks (stub) | [`stub/`](stub/) | built, patched into block 0, disassembly-verified |
| Test plugin + packager (`PLUGIN.BIN`) | [`plugin/`](plugin/) | built, PIC, zero-relocation, CRC matches loader |
| Re-encode patched block → flashable OE update | [`encode/`](encode/) | byte-exact round-trip; produces main-only / full image |
| Boot-safety emulation (hook→loader→plugin→resume) | [`emulate/`](emulate/) | **23/23** incl. negative controls (notes/10) |

**Pre-flash analysis items — all resolved** (details in `notes/`):
1. **Trigger** `EVENT_HALFPRESS = 0x02000100` — 5 independent static sites; the
   firmware's own `Wait_Event` filter and HLS sender compare the hooked `d0`
   against it, and the displaced resume instruction `mov d0,(a2)` proves the ABI
   (notes/04).
2. **Heap** `scheap_alloc(16384)` → class-2, exact-fit 16 KiB slot, 128 slots,
   fail-safe on exhaustion (notes/07).
3. **Erase scope** — the firmup partition table puts the main component at
   `usr_addr = 0x40300000`; every E118 block targets a partition ≥0x40300000, and
   the bootloader (0x40000000..0x40060000) + settings partitions are separate and
   lower, with their own `S118` update path. A main flash cannot erase the
   bootloader (notes/11).

The loader is **fail-safe by construction**: it runs at most once per power-on
(latch), only on the half-press event, validates the card file end-to-end, and on
*any* failure (no file, bad magic/fwid/size/CRC, heap full, wrong event) returns
to the original code path and the camera boots normally. The emulator proves this.

## Build & verify (no camera involved)

Prereqs: the `mn10300-elf` binutils at `/c/msys64/opt/mn10300/bin` (assembler +
objdump), Python 3, and the decoded block (below). Then:

```
bash build_all.sh
```

This assembles/links/patches the stub, builds + packages the plugin, verifies the
re-encode round-trip, and runs the boot-safety emulation — printing a pass/fail
line for each stage. Per-stage detail is in each directory's `README.md`.

## What is still NOT done (deliberately)

- **No flashing.** Producing an update image needs `encode/repack.py
  --i-understand-brick-risk`, and even then it is bytes on disk, never sent to a
  camera. Before any real flash: confirm the exact SD filename digits against a
  genuine OM-System E-M5 II update, and have a tested stock-restore on this body.
- **The real payload.** The shipped plugin is a proof-of-life (writes
  `C:\E118MOD\RAN.TXT`). The actual **COLOR-profile** payload — the ~500-byte
  PEN-F profile routine as a loader plugin — is the next milestone.
- **Recovery** if the boot were corrupted by other means is unestablished for this
  body (no immutable OK-button ROM / USB rescue proven upstream). The mod never
  writes the boot partition, so this is not on the mod's failure path.

## Firmware file

`OLY_E_118_4100_0000_0000.BIN` — SHA-256
`c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0`. **Not
committed** (`.gitignore`); place it in `firmware/` locally. Decode:

```
python3 oly_fw_analysis/tools/oly_container.py OLY_E_118_4100_0000_0000.BIN \
  --expect-sha256 c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0 \
  --code-base 0x60021020 --out em5ii_4.1
```

Expected `em5ii_4.1/00_0100_40300020.decoded.bin`, SHA-256 starts `ecd9603c`.

## Upstream references

- `em5ii-fw` — https://github.com/harshmandan/em5ii-fw (the COLOR port in progress)
- `caduceus-ep7` — https://github.com/cakelesscoder/caduceus-ep7 (SD-loader model)
- `oly_fw_analysis` — container decoder, update/flash analysis, twin (PEN-F) docs
- Caduceus — SD-card loader + relocation routine (Apache-2.0)

## Known stock debug feature (no patch required)

Olympus RTOS Wi-Fi shell: `PARAMDT/CP000001.CSV` with `Wifi shell,0xF971,1,1`
sets an in-memory debug flag at boot → Wi-Fi + telnet shell on port 23 (U_SHELL).
Reported on E-M5 III 1.7; **unknown on E-M5 II**. Changes nothing permanent — a
useful first probe (and a way to read the plugin's trace output). Its `flash`
command is **not** known to be read-only; don't run it until reviewed.

## Safety

No code runs on the camera without a proven SD update route (test with the stock
restore file first) and a recovery plan. A bad write can brick the body with no
established rescue. The analysis above minimizes — but does not eliminate — that
risk; the final operational checks are the user's to make, deliberately, on real
hardware.
