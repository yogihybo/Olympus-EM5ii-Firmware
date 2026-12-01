# Olympus E-M5 II Firmware — COLOR profile port

Porting the open-source [`em5ii-fw`](https://github.com/harshmandan/em5ii-fw) /
Caduceus (Apache-2.0) color-profile firmware work onto the Olympus E-M5 Mark II
(body code `0x1180`, firmware 4.1, `OLY_E_118_4100_0000_0000.BIN`).

This is a personal reverse-engineering / modding project targeting **my own
camera**. All upstream code is Apache-2.0 and is used with credit.

## Goal

Bake the PEN-F's `COLOR` profile look into the E-M5 II, ideally via an
**SD-card loader** (flash only the hook + loader + stub, keep the builder and
looks in a card file) so that iterating on looks is a file copy, not a reflash.

## Current state (from prior-session handoff, 2026-12-01)

**Stage 1 (upstream, software side) — mostly done:**
- E-M5 II already has the PEN-F's COLOR table + image-processor code; it's
  missing the ~500-byte routine that turns 12 saturation values into a profile.
- The patch copies that routine from a PEN-F firmware file at build time, adds a
  9-byte jump to select the colour table, and places 695 bytes in free space at
  the end of a loaded firmware section.
- Emulator (`om-emu`) results match PEN-F colour output byte-for-byte; other
  picture modes unchanged. Can pack update files + a stock restore file.

**Not yet verified / open questions:**
- Does section 1 always load before section 2? (crash risk at boot if not)
- Is mode 5 really i-Enhance? (scene-adaptive processing may fight a fixed look;
  mode 2 / Natural gives an exact PEN-F match but sacrifices Natural)
- SD-card update route on this body is **unproven** — no reported E-M5 II SD
  update; how update mode starts (PEN-F: OK held at power-on) not confirmed.
- **No known recovery** from a failed write. A published 6-byte-modified 4.1
  firmware suggests only a simple checksum, not a signature, is checked.

## Address search needed (for the SD-card loader)

In decoded E-M5 II 4.1, locate: `fopen/fread/fseek/ftell/fclose`, `malloc/free`
(+ max single-block size), the half-press handler (hook site) and its task ID,
and the gate checks (card-mounted flag, task-ID call, section-loaded mask —
mask already known at `0xa1c18af8`, findings 7.1), plus one spare memory word
for the loaded-code pointer.

## Known stock debug feature (no patch required)

Olympus RTOS Wi-Fi shell: `PARAMDT/CP000001.CSV` containing `Wifi shell,0xF971,1,1`
sets an in-memory debug flag at boot → open Wi-Fi + telnet shell on port 23
(U_SHELL, 59 commands). Reported working on E-M5 III 1.7; **unknown on E-M5 II**.
Changes nothing permanent — worth trying first, on a network you control.
Not a recovery route (runs inside main firmware). `flash` command is NOT known
to be read-only; don't run flash commands until that code is reviewed.

## Firmware file

`OLY_E_118_4100_0000_0000.BIN` — SHA-256
`c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0` (confirmed
matches em5ii-fw README). **Not committed** (see `.gitignore`); place it in
`firmware/` locally.

Decode (from a folder with an `oly_fw_analysis` checkout):

```
python3 oly_fw_analysis/tools/oly_container.py OLY_E_118_4100_0000_0000.BIN \
  --expect-sha256 c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0 \
  --code-base 0x60021020 --out em5ii_4.1
```

Expected output `em5ii_4.1/00_0100_40300020.decoded.bin`, SHA-256 starts `ecd9603c`.

## Upstream references

- `em5ii-fw` — https://github.com/harshmandan/em5ii-fw (the port in progress)
- `oly_fw_analysis` — firmware container decoder + byte-pattern tooling
- Caduceus — SD-card loader + relocation routine (Apache-2.0)

## Safety

No code runs on the camera without: confirmed section load order, a proven SD
update route (test with the stock restore file first), and a recovery plan.
A bad write can brick the body with no known rescue.
