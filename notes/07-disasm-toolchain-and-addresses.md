# 07 — Working disassembly toolchain + first DB-resolved addresses (2026-12-02)

The disassembly wall (notes 02/04/05 "needs objdump") is gone. We now have a full
`mn10300-elf` objdump on Windows and an E-M5 II function database, both built natively —
**no Linux/WSL**.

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

### File API (AVM_FILE_IF) — candidates located, convention TBC
- **fileif wrappers** (used by `fileif_test_main`@0x6058d744, the `filetest::` harness):
  **fileif_fopen = sub_6058c531**, **fileif_fseek = sub_6058c7bc** (frame [d2,d3,a2,a3],0x14),
  **fileif_fread = sub_6058c6c3** (frame [d2,d3,a2,a3],0x18); logger sub_6058bf48.
- **Lower open layer:** fopen dispatcher **sub_60487b19** (called from PreSwitch; modes
  "rd"/"wd"/"w+d"/"r+d") → open primitive **sub_60486ef5** (both fopenS and fopenP paths) →
  returns handle, frame [d2,d3,a2,a3],0x30. Low names `fopenS`@str0x605f6d44, `fopenP`@0x605f6d62.
- Next: read sub_6058c531/6c3/7bc + sub_60486ef5 to fix the exact 5-call convention the loader
  uses (EP7 shape: fopen(a0 path,a1 mode)→handle; fread(a0 buf,d0 sz,d1 cnt,a1 h)→d0;
  fseek whence 2=SET/0=CUR/1=END; ftell→d0; fclose(a0 h)). ftell present ("ftell upper/lower"
  @0x60658e30); fclose to pin.

### HLS_EVENT task — create found, body/tid/trigger next
- Task-create at **0x606cd12a**: `mov "HLS_EVENT",a0; mov 0x606cd15e,a1; call 0x60069cad,…,52`.
  cre_tsk-equivalent = **sub_60069cad**; a1 = **0x606cd15e** (entry/callback passed in).
  HLS_ACTTSK create at 0x606cd14e → call 0x6006be25.

## Card paths present
`C:\` root; patterns `%c:\%s\%s`, `C:\DCIM\…`; `DCOLYMP` marker @0x603c5909. A stock card-load
self-test path exists: `%c:\SCTEST\1000TEST\SCTEST.BIN` (0x60657863) — a ready model for our
loader's own `C:\<folder>\PLUGIN.BIN`.

## Remaining (now cheap with the DB)
1. **HLS_EVENT trigger-tracker + tid .bss slot** (notes/04): read the HLS task body from
   0x606cd15e / the event path for 0x02000100; find where it stores its tid.
2. **Confirm the clean file-5 convention** + pin fclose/ftell entries (read the fileif/open fns).
3. **load-padding vs dead-code stub** decision (notes/06): now checkable by reading `c_start`
   (section table 0x60026d24) in the DB.
