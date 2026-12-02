# 08 — HLS SD-loader stub: built and verified in-image (2026-12-02)

The loader stub is written, assembles cleanly with the native `mn10300-elf`
toolchain (notes/07), and has been spliced into the decoded block and verified
by disassembling the **patched image** in place. Source lives in `stub/`
(`hls_loader.s`, `em5ii.ld`, `patch.py`, `build.sh`, `README.md`).

## What was pinned to build it (all from the DB)
- **Hook site** `0x606cd4a8` in `sub_606cd49b`: original bytes
  `dd 69 6d c0 ff f0 54` = `call 0x602d4211,[d2,d3,a2,a3],0x54`
  (= appevent::Wait_Event). Resume at `0x606cd4af` = `mov d0,(a2); clr d0;
  ret [a2],8`. `sub_606cd49b` is HLS-task-exclusive ⇒ **no tid gate**.
- **Event in `d0`**: the HLS loop (`sub_606cd1ac`) reads the fetched event from
  `(4,sp)` and dispatches it as a 32-bit appevent code (it compares against
  `0x04030020` at 0x606cd23c), confirming `d0` right after the replayed call is
  the event code. Half-press press = `0x02000100` (notes/04).
- **Call signatures** (reg-save list + frame must match each callee's `ret`):
  scheap_alloc/scheap_free/fopen `[],4`; fread `[d2,d3,a2,a3],0x18`;
  filesize `[d2,d3,a2,a3],0x2c`; fclose `[d2,a2,a3],0x10`;
  Wait_Event `[d2,d3,a2,a3],0x54`. (fopen preserves nothing ⇒ B is spilled to a
  loader-local slot across it.)
- **fread semantics**: SD core `udf00 d3,d2` = size×count, returns bytes in d0 ⇒
  `fread(h,size,1,B)` → `d0==size`. **fseek avoided** (filesize_get + fresh
  fopen at offset 0), sidestepping the whence-code uncertainty.
- **Stub placement** = sec1 tail `0x603f8128` (1752 B free); blob = **380 B**.
  Padding is RAM-resident (notes/06), so no load-padding edit.

## Design decisions baked in
- **jmp trampoline** `dc 80 ac d2 ff cb cb` = `jmp 0x603f8128` + 2 nop over the
  7-byte call; stub replays the call PC-relatively and jumps back to resume.
- **One-shot latch** = a byte in the blob, flash value 0, re-zeroed by the
  whole-region boot DMA every power-on; set via the **uncached** alias.
- **Cache aliasing** handled by normalising B to `phys|0xa0000000` (data write,
  uncached) and `phys|0x60000000` (+32 = exec entry, cached) — correct whether
  scheap returns a cached or uncached pointer.
- **Validation**: magic `"E118"`, fwid `0x11800401`, size field, CRC-32 (zlib,
  bitwise, poly 0xEDB88320) over `[B+8 .. B+size)`; any mismatch frees B.
- External firmware addresses are **linker-script symbols** (`em5ii.ld`), not
  `.equ` constants, so `call`/`jmp` relocate PC-relatively (a `.equ` wrongly
  encoded the absolute address as the displacement — caught in the disasm).

## Verification done
`stub/build.sh` → 380-B blob; `patch.py` confirmed against the real image that
(a) the hook site holds the exact expected call and (b) the blob window is free
padding, then wrote the patched block. Disassembling the patched image shows
`0x606cd4a8: jmp 0x603f8128`, resume intact at `0x606cd4af`, and the stub at
`0x603f8128` replaying `call 0x602d4211` → latch → `cmp 0x02000100,d0` → loader.

## Test plugin + packager + API helpers (2026-12-02)
Added `plugin/` (test plugin + `pack.py`) and extended the stub with API helper
thunks. Key finding that shaped the ABI:
- **`calls (Am),regs,imm` does not exist** on this AM33 (assembler rejects it) —
  only bare `calls (a1)`. And the fileif wrappers rely on the caller's
  `call …,regs,imm` to set up their frame (`fopen` ends `ret [],4` with no
  self-allocation; `fwrite` writes to `(4,sp)` immediately). So a **PIC plugin
  cannot call them directly**.
- **Solution:** fixed-address **helper thunks in the stub** (`api_fopen`,
  `api_fwrite`, `api_fclose`, `api_trace`), each `call <fw>,regs,imm; rets`.
  The plugin calls them by pointer (from `a0`=api_table) with a plain `calls`
  (thunk↔plugin uses frameless calls/rets; thunk↔fw uses the correct frame).
- **api_table** (stub) now: `+0 abi_ver=1, +2 count=4, +4 fw_ver, +8 fopen,
  +12 fwrite, +16 fclose, +20 trace`. Stub blob grew 380→**432 B** (fits 1752).
- **`fileif_fwrite = sub_6058c5b7`** (SD core 0x6059961f), convention identical
  to fread: `a0=h, d0=size, d1=count, a1=buf -> d0=bytes`; `[d2,d3,a2,a3],0x18`.
  Write-open mode string `"wd"` @0x60658740.
- **Plugin is pure PIC**: linked at 0x20 so `label == file offset` ⇒ runtime
  addr `= B + label` (`d0` = uncached B); firmware only via api thunks; data
  only via `B`. `build.sh` asserts **zero relocations**. 136 B code →
  **168 B PLUGIN.BIN**; `pack.py` self-check (loader's own magic/fwid/size/CRC)
  **PASS** (crc 0x1019ca48). Observable = `C:\E118MOD\RAN.TXT` on the card.
- Debug print `sub_60023dfe` (api_trace) writes a trace ring buffer (gate 0x8050
  picks which; buffer 0x617fe9c4 when gate=0) — readable via the Wi-Fi/U shell,
  so it's a secondary proof that needs no card write.

## Still open (before any live test — and flashing is a separate, risky step)
1. ~~Confirm `EVENT_HALFPRESS = 0x02000100` live~~ **DONE (notes/04 "CORROBORATED"):**
   confirmed static from 5 independent sites — the Wait_Event filter (0x602d487e) and the
   HLS sender (0x6093a971) both compare the value our hook tests against 0x02000100, and
   the displaced resume instruction `mov d0,(a2)` proves the d0/a2 ABI.
2. Confirm the class-2 scheap block is usable for 16 KB (notes/07 thresholds).
3. Pin host-API `prop_get`/`text_set` entries if plugins need camera callbacks
   (current API table is minimal: abi_ver + fw_ver string).
4. The re-encode → flashable-update packaging + an independent review. **Not**
   done here; `patch.py` output is a decoded block only, never flashed.
