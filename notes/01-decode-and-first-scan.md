# 01 — Decode + first address-search pass (2026-12-01)

## Decode (verified)

- Input `firmware/OLY_E_118_4100_0000_0000.BIN` SHA-256 confirmed genuine E-M5 II 4.1.
- Decoded with `oly_fw_analysis/tools/oly_container.py` (`--code-base 0x60021020`) → `em5ii_4.1/`.
- Main code block `00_0100_40300020.decoded.bin` SHA-256 = `ecd9603c4a264a358d91ef110a05f9236055e6369399f7c7de5985b21a2fd96a` — **matches the expected `ecd9603c…`**.
- All 4 blocks decoded, every `checksum_valid: true`:

| block | decoded file | size | container addr |
|---|---|---|---|
| 0 (main code) | 00_0100_40300020.decoded.bin | 21,364,672 | 0x40300020 |
| 1 | 01_0101_41760020.decoded.bin | 27,262,912 | 0x41760020 |
| 2 | 02_0106_43160020.decoded.bin | 20,971,456 | 0x43160020 |
| 3 | 03_0102_46260020.decoded.bin | 19,922,880 | 0x46260020 |

Decoder also emitted `strings.jsonl`, `leads.jsonl`, `manifest.json` (string/lead extracts with
`analysis_address` already computed — main block analysis base ≈ 0x60021020).

## Finding A — Wi-Fi debug shell IS present on the E-M5 II

Strings in block 0 (main code):
- `WIFI SHELL` @ container 0x4105dbfc (analysis 0x60d7ebfc)
- `U_SHELL` @ 0x40321b55, 0x40376fe0; `u_shell` @ 0x404963cf
- `PARAMDT` (the debug CSV folder) @ 0x40933be1 / 0x40933dc8
- `memload` command @ 0x40935dc7 (analysis 0x60656dc7) and 0x4106df99
- `Get_Prm_Paramdt_Count` param-table reader present

→ The documented `PARAMDT/CP000001.CSV` + `Wifi shell,0xF971,1,1` path is very likely to work on
this body. This is the cheap, nothing-permanent first test (open Wi-Fi network only, on a
network you control). **Still unverified on real E-M5 II hardware.** `flash` command NOT yet
reviewed for read-only safety — do not run flash commands yet.

## Finding B — File + memory calls exist (loader prerequisites)

Block 0 has `fopen`/`fread`/`fseek` filesystem symbols and debug strings (`fopen option:%X`,
`filetest:: fileif_fread %d`, `fseek2 err`, `[SC]call malloc()`). The SD-card loader's required
primitives are therefore present; next step is locating the actual call sites/addresses (not just
the log strings) — use `leads.jsonl` and om-emu's byte-pattern finders against these.

## Next (address search proper — the long task)

1. Resolve real addresses for fopen/fread/fseek/ftell/fclose + malloc/free (max single-block size).
2. Half-press handler = hook site + its task ID.
3. Gate checks: card-mounted flag, task-ID call, section-loaded mask (known `0xa1c18af8`, findings 7.1).
4. A spare memory word for the loaded-code pointer.
5. Confirm section 1 loads before section 2; confirm mode-5 picture mode identity.
