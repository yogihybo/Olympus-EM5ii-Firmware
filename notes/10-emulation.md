# 10 — Boot-safety emulation of the hook path (2026-12-02)

Before any flash, we **executed the patched image's own bytes** for the half-
press hook → latch → loader → CRC-32 → API thunks, plus the real `PLUGIN.BIN`,
and checked the invariants a bad flash would break. **`23/23` checks pass.**
Tooling in `emulate/` (`mn103_trace.py` engine, `hls_boot_test.py` harness,
`build.sh` to regenerate + run); see `emulate/README.md`.

## Why this and not the GPL libsim lab
`oly_fw_analysis` has a full MN103 sim, but building it needs a pinned 150 MB
binutils-gdb archive + the PEN-F harness port (see its `EMULATOR.md`), and it is
not built here. Instead: an **objdump-driven** executor. objdump (the real
disassembler) decodes the bytes; the interpreter runs only the ~20 mnemonics our
stub/loader/thunks/plugin actually use, with correct `call/calls/ret/rets` frame
semantics and the cache-alias fold (`0x6/0x8/0xa` tops → one cell). Reads/writes
outside declared regions **fault**, matching the strict lab.

**Key design point — the frames are checked, not assumed.** Each firmware entry
is stubbed to **pop with its ground-truth `ret mask,imm`** (from notes/05 and
notes/08), independent of the frame our *call site* wrote. So if a call site's
frame disagreed with the real ABI, the stack would desync and fault in emulation
rather than on the camera. Verified call-site == true frame for all 11 entries:
Wait_Event `[d2,d3,a2,a3],0x54`; scheap_alloc/free `[],4`; fopen `[],4`;
filesize `[d2,d3,a2,a3],0x2c`; fread/fwrite `[d2,d3,a2,a3],0x18`; fclose/trace
`[d2,a2,a3],0x10`.

## What passed
**Run 1 — first half-press (latch clear):**
- no memory fault / bad fetch across the whole path (12,776 steps);
- control returns to `RESUME 0x606cd4af` with **`d0 = 0x02000100`** (event) and
  **`a2` (out-ptr) intact**, and **`sp` balanced** to its entry value — i.e. the
  HLS half-press handler continues exactly as if unhooked;
- the latch byte (`0xa03f82d4`) is **set** after the press;
- loader calls `scheap_alloc → fopen(C:\E118MOD\PLUGIN.BIN,"rd") → filesize →
  fread → fclose` in order;
- after **magic ("E118") / fwid (0x11800401) / size / CRC-32** all validate, it
  enters the plugin at **cached `B+32`** with **`a0 = api_table (0x603f8284)`,
  `d0 = B (0xa1800000)`**;
- the plugin reaches firmware **only through the API table**:
  `trace("E118 plugin ran\n") → fopen(C:\E118MOD\RAN.TXT,"wd") → fwrite(16×1) →
  fclose`.

**Run 2 — second half-press (latch set):** the loader is **not** re-entered;
control still reaches RESUME with `d0` passed through and the stack balanced. The
loader runs **at most once** per power cycle.

**Negative controls (teeth + fail-safe):**
- corrupt-CRC, wrong-magic, wrong-fwid, undersize (<33 B) and oversize (>16 KiB)
  card files are each **rejected, and the camera still boots** (fail-safe: a bad
  or foreign `PLUGIN.BIN` cannot break boot — the loader closes/frees and returns
  to RESUME with event/out-ptr intact);
- a deliberately wrong `fread` ret-frame (`0x10` vs the true `0x18`) **desyncs
  the stack and faults** — proving the all-green run is not vacuous.

Bonus cross-check: the stub's hand-written **bitwise CRC-32** (poly `0xedb88320`)
accepts a `PLUGIN.BIN` whose header CRC was produced by `zlib.crc32` — two
independent implementations agree.

## Scope / what this does NOT prove
This is a mnemonic-level executor, not silicon, and not a full-system model. It
establishes **control-flow and ABI safety** of the patch. (The trigger constant
`EVENT_HALFPRESS = 0x02000100` is separately confirmed static — notes/04
"CORROBORATED".) It does **not** prove:
- ~~the class-2 heap serves the 16 KiB `scheap_alloc`~~ **confirmed static** (notes/07
  "VERIFIED": inclusive boundary, 16384-payload slot, 128 slots, fail-safe on exhaustion);
- the updater's **erase scope** leaves the bootloader untouched (notes/09);
- hardware timing, cache coherency of the self-modified region at runtime, or
  SD/media behavior.

These remain the gating pre-flash items in `notes/09`. The emulation removes the
**patch-correctness** class of brick risk (bad frames, bad cache math, runaway
control flow, non-fail-safe loader) that notes/09 flagged as where the risk is
concentrated.

## Reproduce
```
stub/build.sh && plugin/build.sh && bash emulate/build.sh
```
