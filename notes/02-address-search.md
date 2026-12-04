# 02 — Address search progress (2026-12-01)

Method: all resolved on the **E-M5 II decoded image alone** (no PEN-F file needed),
by cross-referencing log strings to their pointer-load sites
(`tools/xref_strings.py`). These pin *regions/functions*; exact entry addresses
need a disassembly pass (see "Blocked on" below). BASE = 0x60021020.

## Resolved — free space (where hook/loader/stub go)

> **Correction superseded — VERIFIED on this build (notes/05, notes/06):** the em10-fw
> "skip-padding" warning does **NOT** apply to the E-M5 II. `c_start` (`sub_60041acf` →
> `sub_60042276`) loads block-00 in **one contiguous DMA** `0x60130000 → 0x61136000`, so the
> tail padding below **IS RAM-resident** as-is (camera-confirmed for every section tail, notes/23 L1b).
> The stub goes straight into tail padding — **no load-padding edit, no dead-code hook needed.**
> (The 0x60026d24 descriptor table is used only by the per-section error re-read path.) The
> free-tail figures below stand.
>
> **Correction (2026-12-04, notes/23 L1b, camera):** the *gaps between* sections (e.g.
> `0x603f8800..0x60411000`) are **not** loaded at boot; a flashed marker there never reached RAM.
> Only use space inside a section's loaded range.

`section_tails.py` on this exact build (all tails match recorded findings):

| section | loaded range | free tail | free from |
|---|---|---|---|
| 0 | 0x60130000..0x601d7000 | 940 | 0x601d6c54 |
| 1 | 0x60218000..0x603f8800 | 1752 | 0x603f8128 |
| 2 | 0x60411000..0x6068f800 | 112 | 0x6068f790 |
| 3 | 0x606c6000..0x60a5f800 | 1120 | 0x60a5f3a0 |
| 4 | 0x60aaa000..0x60fe2800 | 1536 | 0x60fe2200 |
| 5 | 0x61042000..0x61124000 | 352 | 0x61123ea0 |
| 6,7 | (zero-length) | 0 | - |

Total ≈ **5.8 KB** flash free → confirms the SD-card loader approach (card block up
to 16 KB) is the right design; flash holds only hook + loader + stub.

## Resolved — file I/O API (`fileif_*` wrapper layer)

The camera's file API is named `fileif_*` (AVM_FILE_IF layer). Wrapper functions
that log these strings sit in **0x6058d8xx – 0x6058e4xx**:

| wrapper | string-ref site(s) |
|---|---|
| fileif_filesize_get | 0x6058d87c, 0x6058d8a4, 0x6058d8b1 |
| fileif_fopen (err path) | 0x6058d9af, 0x6058dab0, 0x6058e41e |
| fileif_fseek | 0x6058d9b7, 0x6058dab8, 0x6058dc9f, 0x6058dcbb |
| fileif_fread | 0x6058d9d9, 0x6058dcd8, 0x6058d9ec |

Separate `filetest::` self-test harness (calls the same API) is at **0x6058bce5–0x6058bf04**.
Lower-level `fopenS`/`fopenP`/`fopenchg`/`fready` refs at 0x60487c48, 0x60487cb3, 0x601999f8, 0x601999f0.

→ The loader's fopen/fread/fseek/ftell/fclose are these `fileif_*` entries. Exact
entry addresses = disassemble these clusters and read the common `call` targets.

## Resolved — heap allocator (the camera's malloc)

Allocator family is **`scheap_*`**, code at **~0x600233e7 – 0x60023742** (right after BASE):
`scheap_alloc` (~0x600233e7), `scheap_free` (~0x60023446), `scheap_phyalloc`/`phyfree`,
and tiered `scheap_small/middle/large_alloc[2]`.

→ The loader's malloc = `scheap_alloc`. The "largest single block" question maps to
the small/middle/large heap tiers — needs reading the tier size thresholds (disasm).

## Resolved earlier — Wi-Fi debug shell present

`WIFI SHELL`, `U_SHELL`, `PARAMDT`, `memload`, `Get_Prm_Paramdt_Count` all in block 0
(see 01-decode-and-first-scan.md). Cheap on-camera test, nothing permanent.

## Blocked on (pick one to proceed)

Exact entry addresses, calling convention, section-load order confirmation, and the
**half-press handler hook site + task ID** need one of:

1. **MN103/AM33 cross-objdump** (`mn10300-elf` binutils) so `penf_disasm.py --image <em5ii>`
   can disassemble the pinned clusters here. Self-contained; no extra firmware. Build
   is heavy (binutils 2.45 for mn10300).
2. **PEN-F 3.1 decoded file** (`penf_3.1/00_0100_403a0020.decoded.bin`, SHA `a2eb1d1f…`)
   — unlocks `match_penf_code.py` and all `penf_*` twin scripts, which resolve these
   against known-good PEN-F addresses. This is the method the repo is built around.

Known already: section-loaded mask @ 0xa1c18af8 (findings 7.1); section table @ 0x60026d24;
end selector @ 0x600420cf.
