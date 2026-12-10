# 07 — Working disassembly toolchain + first DB-resolved addresses (2026-12-02)

The disassembly wall (notes 02/04/05 "needs objdump") is gone. We now have a full
`mn10300-elf` objdump on Windows and an E-M5 II function database, both built natively —
**no Linux/WSL**.

> **Superseded (2026-12-10):** the winget-based install recipe below was replaced by a
> fully reproducible native rebuild on a real MSYS2 base tarball — see
> `notes/32-msys2-toolchain-rebuild.md`. Same versions, smoke-tested against
> `cc_profiles/em5ii_cc.ld`.

## Toolchain (native Windows, reproducible)

- **MSYS2** installed (winget `MSYS2.MSYS2`), gcc 16.2.0 / make 4.4.1.
- **binutils 2.45** built for `--target=mn10300-elf` → `/opt/mn10300/bin/mn10300-elf-objdump.exe`
  (= `C:\msys64\opt\mn10300\bin\mn10300-elf-objdump.exe`).
  - MSYS2 fork/rebase flakiness on a fresh install: fixed with `autorebase`, a single build,
    and configure/make retry-resume loops. Build source at `C:\msys64\tmp\mn10300`.
- **DB pipeline** (em10-fw tools, GPL — invoked, not vendored), base `0x60021020`:
  ```
  mn10300-elf-objdump -D -b binary -m am33-2 --adjust-vma=0x60021020 \
      em5ii_4.1/00_0100_40300020.decoded.bin > disasm/em5ii.raw.s
  FW_BASE=0x60021020 FW_IMG=<block> FW_DB=disasm/em5ii.db FW_RAW=disasm/em5ii.raw.s \
      python em10-fw/tools/mkdb.py
  FW_BASE=0x60021020 FW_DB=disasm/em5ii.db python em10-fw/tools/funcs.py
  ```
  → `disasm/em5ii.db` (gitignored): **7,406,919 insns, 877,522 xrefs, 67,479 strings,
  74,279 functions (4,903 named)**.
- **Query:** `FW_DB=disasm/em5ii.db python em10-fw/tools/show.py <addr|name> [-fn|N]` — named
  disassembly with hex immediates, string refs, callee names and callers.
- **Validation:** objdump reproduced the hand-decoded HLS task-create byte-for-byte
  (`606cd128: mov 0x609656e3,a0` = "HLS_EVENT"; `606cd136: call 0x60069cad,...,52`).

## Addresses resolved from the DB (verified)

### Allocator (loader malloc) — COMPLETE
- **`scheap_alloc` @0x600233b6**: `d0 = size → a0 = ptr (0 on fail)`, frame `[],4`. Tiers:
  ≤0x80 → pool **0x600235fc**, ≤0x800 → pool **0x60023764**, ≤0x4000 → **class-2 pool
  0x600236b4**, else "scheap_alloc: Size Over" → 0. Common allocator 0x60023596.
  → **Loader `malloc(16384)` = `scheap_alloc(16384)`** → class-2 pool 0x600236b4 (matches
  EP7's ≤128/≤2048/≤16384 class 0/1/2 selector). 623 call sites.
- Family: scheap_free 0x600233f5, scheap_phyalloc 0x60023452, scheap_phyfree 0x60023491,
  scheap_small_alloc 0x600235c9, small/middle/large_free 0x60023819.. .

### VERIFIED — class-2 serves a 16 KiB block (2026-12-02, static)
The loader's `scheap_alloc(16384)` is confirmed to be served, with an exact-fit block:

1. **Boundary is inclusive.** In `scheap_alloc` the class-2 gate is
   `0x600233d2 cmp 16384,d0 ; bhi 0x600233e5` — `bhi` is *strictly greater* (unsigned), so
   `d0 == 16384` does **not** take the "Size Over" branch; it falls through to the class-2
   allocator at `0x600236b4`. (16385+ → "scheap_alloc: Size Over" → a0=0.)
2. **The three "pools" are allocator functions, not descriptors** — `sub_60023596` does
   `calls (a2)` (a2 = the selected function). Class-2 = the function at `0x600236b4`.
3. **Class-2 is a 3-bank bitmap slot allocator.** A global at `(0x8050)` picks bank 0/1/2;
   each calls the bitmap slot allocator `0x60023b21` (round-robin cursor at `0xa1c15a40`,
   one bit per slot) with slot counts **64 / 32 / 32 = 128 slots**.
4. **Block size = 0x4040 (16448 B) = 16384 payload + 64 header.** The index→pointer step is
   `0x6002371d udf00 16448,d1 ; add <bank_base>,d1` (ptr = base + index·16448). So a
   16384-byte request fits **one whole slot exactly** — the loader deliberately asks for the
   class-2 max, no waste, no spill to a larger class. ~**2 MiB** of class-2 storage total.
5. **Fail-safe if ever exhausted.** If the selected bank has no free slot, `0x60023b21`
   returns −1 → the class-2 fn returns a0=0 → the loader's `cmp 0,a0 ; bne` early-exits
   (no-op, camera boots). So even a full pool cannot brick; it only skips the load.

Net: `scheap_alloc(16384)` lands in class-2, gets a 16 KiB-payload slot (128 provisioned),
and the one failure mode is fail-safe. Pre-flash heap-class item is **resolved**.

### File API (AVM_FILE_IF) — LOCKED (5-call set + arg order, 2026-12-02)
The full loader file-call set, read from the `fileif_*` wrappers (used by `fileif_test_main`
@0x6058d744 / the `filetest::` harness). **All media-aware** — each dispatches by media type via
`sub_605978e7` (returns 0=SD / 1 / 2), so the SD path is automatic.

| call | entry | convention |
|---|---|---|
| fopen | **sub_6058c531** | `a0=path, a1=mode "rd"` → handle (0=fail); SD primitive sub_6058d414→sub_60598ac8 |
| fread | **sub_6058c6c3** | **a0=handle, d0=size, d1=count, a1=buf** → d0=bytes; SD core sub_60599cb9 |
| fseek | **sub_6058c7bc** | **a0=handle, d0=offset, d1=whence**; SD core sub_60599fa9 |
| filesize | **sub_6058ce3b** | direct size (use instead of fseek-END/ftell) |
| fclose | **sub_6058c53a** | `a0=handle`; SD core sub_60599020 |

- **Arg order is handle-first (a0=handle)**, unlike EP7's buffer-first `fread(a0=buf,…,a1=handle)`.
  The stub must use the E-M5 II order. (ftell also present — "ftell upper/lower" @0x60658e30 —
  but `fileif_filesize_get` is the cleaner size source.)
- Lower open layer (for reference): dispatcher **sub_60487b19** (modes "rd"/"wd"/"w+d"/"r+d") →
  primitive **sub_60486ef5**; names `fopenS`@0x605f6d44, `fopenP`@0x605f6d62.

### Section loader / stub placement — LOCKED (2026-12-02)
- `c_start` = **`sub_60041acf`**; it calls **`sub_60042276` once** (between "m_5"/"m_7" markers),
  a **single whole-region flash DMA** of RAM **0x60130000 → 0x61136000** (start=`*(0x60026d2c)`,
  end=`sub_600420ad(8)`). ⇒ **all section-tail padding is RAM-resident** on this build (opposite
  of em10-fw's E-M10; notes/06). Stub goes directly in tail padding — no load-padding edit.
- Section descriptor table @0x60026d24 = 8×`{dst_start, flash_src, dst_start}` (12 B, **no size
  field**); hardcoded padding-inclusive section-end table = `sub_600420ad`; both used **only** by
  the per-section error re-read `sub_6004210f` ← `UserSub_FlashReadErr@0x600421cd`, not boot copy.
- Flash read primitive = **`sub_60081e59`** (flash controller reg 0x99700000); address normalizer
  (cache alias) = **`sub_60080917`** (masks 0x80000000; bounds 0xa0000000/0xc0000000).

### HLS_EVENT task — create found, body/tid/trigger next
- Task-create at **0x606cd12a**: `mov "HLS_EVENT",a0; mov 0x606cd15e,a1; call 0x60069cad,…,52`.
  cre_tsk-equivalent = **sub_60069cad**; a1 = **0x606cd15e** (entry/callback passed in).
  HLS_ACTTSK create at 0x606cd14e → call 0x6006be25.

## Card paths present
`C:\` root; patterns `%c:\%s\%s`, `C:\DCIM\…`; `DCOLYMP` marker @0x603c5909. A stock card-load
self-test path exists: `%c:\SCTEST\1000TEST\SCTEST.BIN` (0x60657863) — a ready model for our
loader's own `C:\<folder>\PLUGIN.BIN`.

## Remaining (now cheap with the DB)
1. ~~HLS_EVENT trigger-tracker + tid slot~~ — **DONE** (notes/04): hook @0x606cd4a8, HLS-exclusive,
   **no tid gate needed** (cleaner than EP7).
2. ~~Confirm the file-5 convention + fclose/ftell~~ — **DONE** (locked above / notes/05).
3. ~~load-padding vs dead-code stub decision~~ — **DONE** (above / notes/06): tail padding is
   RAM-resident; stub goes in padding, no edit.

### Next (assembling the actual stub)
- "**First half-press only**" latch: a spare .bss byte / heap-P flag (notes/05 step) — pick & pin.
- Confirm `jmp`-stub **displaced-instruction replay** at 0x606cd4a8 (replay
  `call 0x602d4211,[d2,d3,a2,a3],0x54` then return) — read the exact bytes/frame at the site.
- Confirm **fseek whence codes** on E-M5 II (EP7: 2=SET/0=CUR/1=END) by reading `sub_6058c7bc`.
- A **CRC-32/zlib** routine in the image, or carry our own in the stub.
- Choose the card **folder/path** (`C:\E118MOD\PLUGIN.BIN`) and the **host API table** layout.
