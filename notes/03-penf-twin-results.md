# 03 — PEN-F twin results (2026-12-01)

PEN-F 3.1 (`OLY_E_122_3101_0000_0000.BIN`, v3101, 2020/1/28) downloaded from OM's
official server into `Dropbox/Personal/`, decoded → block-0 SHA `a2eb1d1f…` (verified).
With it, the full twin toolchain runs. All scripts' built-in assertions pass.

## Resolved E-M5 II addresses (PEN-F twin, verified)

### Stage-1 COLOR path
- **COLOR table (shared):** 0x60620f14. Table after it byte-identical to PEN-F.
  No 32-bit pointer refers directly to the COLOR slot; neighbour slots are
  referenced from 0x6062de60.. (selector table).
- **ISP writer twin:** PEN-F 0x604b5006 → E-M5 II **0x6049d252** (459/462 window agree).
- **Selector hook site:** **0x604df2b6** holds the recorded bytes (the 9-byte jump
  that selects the colour table — the stage-1 patch site).
- **Custom-table applier:** byte-exact twin (0 of 427 differ).
- **COLOR builder:** absent on E-M5 II (15/494 — no twin). This is the ~504-byte
  routine copied from PEN-F at build time. Layout gap = 504 bytes, as recorded.
- **Saturation gain data:** absent on E-M5 II (must be copied from PEN-F).
- E-M5 II picture modes < 0x100: **[1, 2, 3, 4, 5, 8, 10]**. Mode 11 not present.

### SD update route (directly relevant to flashing safety)
`updater_twins.py`, both bodies pass:
- **E-M5 II SD updater task = task 95**, dispatch at 0x6003a128, **enters 0x60b5e53d**.
- **SD card filename pattern: `E118????BIN`** (+ `DCOLYMP` marker). (PEN-F uses `E122????BIN`.)
- Shared updater checks model code **0x1180** eight times.
- SD pre-check stub = `clr d0; retf`.
- SD client has same priority/stack on both bodies.

### Editor (stage 3) — confirmed mostly absent
wheel viewer/update/draw and Draw_C3d_Async have weak or no twins → the on-camera
wheel editor screen is largely new work on the E-M5 II, as the roadmap warned.

## Resolved earlier on E-M5 II image alone (see 02-address-search.md)
- Free space map (≈5.8 KB), file API `fileif_*` @ 0x6058d8xx, heap `scheap_*` @ 0x60023xxx,
  Wi-Fi shell present.

## Still open — the SD-card loader (stage 2C / Caduceus-style)
The twin targets above cover stage 1 + editor, not the loader. To resolve the loader
pieces still need:
- **Half-press handler hook site + its task ID** — add as a new twin target using the
  PEN-F half-press address, or run the oly_fw_analysis capture/half-press probes.
- Exact `fileif_fopen/fread/fseek/ftell/fclose` + `scheap_alloc` entry addresses and
  calling convention (disasm at the pinned clusters, now matchable against PEN-F).
- Card-mounted flag + task-ID call; a spare memory word for the loaded-code pointer.
- Confirm section 1 loads before section 2; confirm mode-5 (i-Enhance) identity.

## Inputs now on disk
- `Dropbox/Personal/OLY_E_118_4100_0000_0000.BIN` (E-M5 II 4.1) + decoded `em5ii_4.1/`
- `Dropbox/Personal/OLY_E_122_3101_0000_0000.BIN` (PEN-F 3.1) + decoded `penf_3.1/`
- Both decoded block-0s copied to `em5ii-fw/fw/{em5ii_4.1,penf_3.1}/` for the tools.
