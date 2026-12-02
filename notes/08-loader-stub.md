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

## Still open (before any live test — and flashing is a separate, risky step)
1. Confirm `EVENT_HALFPRESS = 0x02000100` live (one-line constant).
2. Confirm the class-2 scheap block is usable for 16 KB (notes/07 thresholds).
3. Pin host-API `prop_get`/`text_set` entries if plugins need camera callbacks
   (current API table is minimal: abi_ver + fw_ver string).
4. The re-encode → flashable-update packaging + an independent review. **Not**
   done here; `patch.py` output is a decoded block only, never flashed.
