# 18 — Independent review of findings, code, and implementation pathway (2026-12-02)

Independent audit of `notes/01`–`16`, `stub/`, `plugin/`, `emulate/`, and `encode/`
against the E-M5 II disassembly (`disasm/em5ii.db`), the real MN103/AM33 ISA
(`om-emu/emu/src/core/cpu.mjs`), and upstream references (`em5ii-fw`,
`caduceus-ep7`, `em10-fw`, `oly_fw_analysis`).

**Verdict:** **Do not flash the current loader stub or run the current plugins on
hardware.** Multiple guaranteed-crash / guaranteed-failure bugs exist in
`stub/hls_loader.s`, `plugin/test_plugin.s`, and `plugin/color_plugin.s`. They
passed `emulate/` (`23/23` and `27/27`) only because `emulate/mn103_trace.py`
implements incorrect MN103 call/stack/return semantics and `emulate/hls_boot_test.py`
hardcodes the same wrong firmware ABIs as the stub.

Beyond the bugs, **the currently proposed architecture (flash a runtime
self-patching code-plugin loader) is not the best pathway for the E-M5 II.** A
**static-hook + SD data-only profile pack** design achieves the exact same
SD-editable multi-profile goal while eliminating almost every hard failure mode
on TruePic VII.

---

## 1. Critical bugs found (verified against `disasm/em5ii.db` and `om-emu`)

### 1.1 MN103 `call` / `calls` / `rets` stack corruption (4 bugs, masked by `mn103_trace.py`)

In real MN103/AM33 (`om-emu/emu/src/core/cpu.mjs` L239–283):
- `call target,[regs],frame` writes the return PC to `*(sp)` **without
  decrementing `sp` first**, saves `regs` at `sp-4`, `sp-8`, …, and subtracts
  `frame` from `sp` (`frame` **includes** the saved registers, locals, and the
  callee's outgoing `(0,sp)` return-address slot).
- `calls (An)` writes `*(sp) = next` (does **not** change `sp`); `rets` jumps to
  `*(sp)` (does **not** change `sp`).
- `emulate/mn103_trace.py` L166–189 instead pushes `ret_addr` and `regs` *on top
  of* `frame`, and pushes/pops `sp` on `calls`/`rets`. That hid four fatal bugs:

1. **`stub/hls_loader.s` L83–87 — event `d0` clobbered on first half-press:**
   `add -4,sp; mov d0,(sp); call loader,[d2,d3,a2,a3],0x10; mov (sp),d0` —
   `call loader` immediately overwrites `d0` at `(0,sp)` with its own return
   address (`0x603f8153`), so `RESUME` stores a code address as the event.
   Needs `add -8,sp` and `(4,sp)`.
2. **`stub/hls_loader.s` L85, L99, L109 — `loader` frame `0x10` corrupts live
   `HLS_EVENT` registers even with no SD card / no `PLUGIN.BIN`:**
   `[d2,d3,a2,a3]` uses all 16 bytes (`0x10`): `(0,sp)=a3`, `(4,sp)=a2`,
   `(8,sp)=d3`, `(12,sp)=d2`.
   - `call SCHEAP_ALLOC` writes its return PC to `(0,sp)`, overwriting saved `a3`
     (`OlyHfwEventManager* this`, live in `sub_606cd1ac` immediately after
     `sub_606cd49b` returns, because `sub_606cd49b` only saves `[a2]`).
   - `mov a2,(8,sp)` overwrites saved `d3` (`&local_event`, also live in
     `sub_606cd1ac`).
   - Result: **guaranteed crash on the first half-press even on the "fail-safe"
     no-plugin path.** `loader` requires frame ≥ `0x18` (saved regs + spill slot
     at `(4,sp)` + outgoing `(0,sp)` return slot).
3. **`stub/hls_loader.s` L221–232 — all four `api_*` thunks infinite-loop:**
   Each thunk executes `call FW,...; rets` with no frame adjustment. `call FW`
   overwrites the caller's return PC at `*(sp)` with the address of `rets`
   itself, so `rets` jumps to itself forever. Needs `add -4,sp; call FW,...; ret [],4`.
4. **`plugin/test_plugin.s` L29–38 — plugin clobbers its own `B` pointer:**
   Stores `B` at `(0,sp)` then executes `calls (a2)`, which overwrites `(0,sp)`
   with the return address.

### 1.2 `api_trace` (`DBG_TRACE = 0x60023dfe`) call-frame mismatch

- `stub/hls_loader.s` L231 calls `DBG_TRACE` with `[d2,a2,a3],0x10`.
- `disasm/em5ii.db` shows `0x60023dfe` ends at `0x60023e49` with **`ret [],4`**
  (matching every `c_start` call site `call 0x60023dfe,[],4`). `[d2,a2,a3],0x10`
  belongs to its inner callee `0x60023e4c`.
- `emulate/hls_boot_test.py` L102 hardcoded the same wrong frame, so the test
  validated the bug against itself.

### 1.3 Four `fileif_*` ABI bugs (`stub/hls_loader.s`, `plugin/test_plugin.s`, `notes/05`, `07`, `08`)

Verified against `sub_6058d414`, `sub_60599cb9`, `sub_6059961f`, `sub_6059a539`,
and stock callers `filetest` (`0x6058bc81..0x6058bd9d`) and `fileif_test_main`
(`0x6058daa4..0x6058dafd`):

1. **`fileif_fopen` (`0x6058c531`) returns `FILE*` in `a0`, not `d0`.**
   `hls_loader.s` L114 and `test_plugin.s` L50 read `d0` (and `hls_boot_test.py`
   L77 stubbed `d0`), treating uninitialized/garbage `d0` as a file handle even
   when `fopen` fails (`a0 == 0`).
2. **`fileif_fread` (`0x6058c6c3`) and `fileif_fwrite` (`0x6058c5b7`) are
   buffer-first, not handle-first.**
   Real signature: **`a0 = buf, d0 = size, d1 = count, a1 = handle`** (standard C
   `fread`/`fwrite`, identical to E-P7), contradicting `notes/05` and `notes/07`.
3. **`fileif_fread` returns item count (`bytes / size`), not byte count.**
   `sub_60599cb9` ends with `divu d3,d0` (`0x60599d0e`, `d3 = size`). Calling
   with `d0 = size, d1 = 1` returns `1`, so `cmp d2,d0` always rejects valid
   files. Must pass `d0 = 1, d1 = size`.
4. **`fileif_filesize_get` (`0x6058ce3b`) takes `(a0 = path, a1 = &size_hi, d0 = &size_lo)`
   and returns status `0`/`-1`.**
   It does **not** take a handle and does **not** return the size in `d0`.
   Calling it with `a0 = handle` leaves `a1 = "rd"` and `d0 = garbage`;
   `sub_6059a539` treats `a0` as a path and unconditionally writes `0` through
   both `a1` and `d0` on failure (`0x6059a579`–`0x6059a57a`), corrupting memory.

### 1.4 `scheap_free` rejects uncached `0xa1...` pointers

- `scheap_alloc(16384)` (`0x600236b4`) returns a **cached** address in
  `0x6120a540..0x6140c540` (the uncached pool `0xa140c540` is `scheap_phyalloc`,
  `0x6002372c`).
- `scheap_free` (`0x600233f5`) checks `0x6120a540 <= a0 <= 0x6140c540`.
  `hls_loader.s` L105–108 converts `a2` to `0xa1...` and passes it to
  `SCHEAP_FREE` (L174–175), which rejects it (`"scheap_free: not allocated pointer :"`)
  and leaks 16 KiB on every miss/failure.
- Writing through uncached `0xa1...` into a previously cached `scheap_alloc` slot
  and then executing via cached `0x61...` also risks stale D-cache/I-cache lines.

### 1.5 `SAT_GAIN_HALFWORD` wrong by 1,024 bytes (`0x400`) in `plugin/color_plugin.s`

- `plugin/color_plugin.s` L29–30 defines `COLOR_TABLE = 0x60620f14` and
  `SAT_GAIN_HALFWORD = 0x606216e4` (commented `# COLOR_TABLE + 3024`).
- `0x60620f14 + 3024 (0xbd0)` = **`0x60621ae4`** (`*(u16*) = 0x0fff`), whereas
  `0x606216e4` is `+2000` (`*(u16*) = 0x0016`).
- `emulate/color_install_test.py` L210–214 omitted asserting `d0`, so `27/27`
  missed it.

---

## 2. Corrections to analysis notes

1. **`sub_60042276` (`0x99700000`) is the bus monitor (`FLASH_ACCESS_GARD`), not
   a boot DMA copy** (corrects `notes/02`, `05`, `06`, `07`, `08`).
   `c_start` (`0x60041c4b`) prints `= FLASH_ACCESS_GARD`, and `sub_6004210f` is
   the normal per-section wait/loader that narrows the bus-monitor window as each
   section finishes loading (matching `em5ii-fw/docs/FINDINGS.md` §3.3, §7.1 and
   `caduceus-ep7/docs/ATLAS.md`). The section-1 tail `0x603f8128..0x603f8800`
   **is** inside section 1's loaded range, so placing code there remains valid
   (provided section 1 loads before section 3's `HLS_EVENT`), but the "whole-region
   DMA re-zeroes `latch`" reasoning was wrong.
2. **Runtime writes into loaded image RAM violate `caduceus-ep7`'s crash rule.**
   `caduceus-ep7/docs/FIRMWARE_GUIDE.md` Lesson #2 / `SD_V2_CRASH.md` proved that
   a single byte store into loaded section RAM crashed E-P7 on the first
   half-press; moving the latch to `.bss` fixed it. Both `hls_loader.s` (`latch`
   at `0xa03f82d4`) and `color_plugin.s` (`0xa04df2b6`, `0xa0c012cb`) write into
   loaded image RAM at runtime. Whether TruePic VII (E-M5 II) permits this is
   untested.
3. **I-cache and multi-core coherency affect the real loader too** (corrects
   `notes/16` L174). The loader runs on the **first half-press**, *after* liveview
   and menus have already executed `0x604df2b6` and `0x60c012cb`. Uncached writes
   bypass D-cache only; they do **not** invalidate I-cache, and TruePic VII has
   three MN103 cores with non-coherent caches (`em10-fw/notes/plugins.md`).
4. **`sub_605978e7` is a CPU/task context classifier, not a media-type dispatcher**
   (corrects `notes/05`, `07`): `0` = `FILECLBK` on CPU0 (direct), `1` = other
   CPU0 task such as `HLS_EVENT` (RPC to `FILECLBK`), `2` = CPU1/CPU2
   (`scheap_phyalloc` + cross-CPU RPC).
5. **Carrier mode IDs were already mapped in `em5ii-fw`.** `notes/15` and
   `plugin/profiles.json` use placeholders `11` (Custom) and `7` (Muted), but
   `em5ii-fw/docs/FINDINGS.md` §5.2 already identified E-M5 II's table:
   `1=Vivid, 2=Natural, 3=Muted, 4=Portrait, 5=i-Enhance, 8=e-Portrait` (neither
   `7` nor `11` exists in E-M5 II's lookup table `[1,2,3,4,5,8,10]`). Whether
   "Custom" produces its own mode ID (e.g. `10`) or forwards its underlying base
   mode still needs checking.
6. **Minor items:**
   - `color_plugin.s` `init()` clobbers callee-saved `a2/a3/d3` (unsafe if called
     directly from `U_SHELL` in Stage 4).
   - `"rd"`/`"wd"` sets mode bit `0x10` (direct/unbuffered read path
     `sub_60599e0c`); stock `filetest` and `caduceus-ep7` use `"r"`/`"w"`.
   - `README.md` and `build_all.sh` lag behind `notes/12`–`16`.
   - `0xF971` (`63857`) **is** referenced in E-M5 II 4.1 (`0x60075eb5`,
     `0x600760f0`), and `memdump`/`memload` strings exist in the FS debug shell.

---

## 3. What held up well

- `encode/repack.py` OE container round-trip and checksum repair.
- `notes/11` partition-bounded erase scope (`usr_addr = 0x40300000`, bootloader
  separate via `S118`).
- `notes/04` `EVENT_HALFPRESS = 0x02000100` corroboration and `sub_606cd49b`
  HLS-exclusivity.
- `notes/14` string getter `0x60c012cb` (exact 9-byte overwrite boundary, no
  interior branch targets, `relabel_stub` preserves `MDR` for `retf [],0`).
- `0x604df2b6` selector hook (`mov imm32,a0` leaves PSW flags untouched for
  `RESUME_STOCK`'s `beq`).
- `notes/13` honest Tier-2 OSD scoping and `notes/16`'s RAM-first `U_SHELL`
  verification strategy.

---

## 4. Pathway evaluation: is the current SD code-plugin loader the best way?

**No.** For the actual goal on E-M5 II — **multiple SD-editable named COLOR
profiles selected from the picture-mode menu** (`notes/15`, with Tier-2 in-camera
OSD editor ruled out in `notes/13`) — **a static-hook + SD data-only profile
loader** is substantially simpler, safer, and better suited to TruePic VII than
a runtime self-patching code-plugin loader.

### Why the current runtime code-plugin pathway carries avoidable risk

Runtime code injection + runtime hook patching forces us to solve five hard
problems that the feature does not actually need:
1. **Writing into loaded code RAM at runtime** (`latch`, `0xa04df2b6`,
   `0xa0c012cb`) — a proven crash source on E-P7.
2. **Post-boot I-cache invalidation across multiple non-coherent CPU cores**
   (CPU0 + whichever core runs the ISP selector) plus **torn 9-byte write races**
   while liveview/UI is active.
3. **Executing code out of `scheap`** (stale cache lines in reused cached slots,
   runtime relocation of builder/gain pointers, self-modifying stub immediates).
4. **PIC/API-thunk ABI plumbing** (`calls`/`rets` trampolines, fixed-address
   thunks).
5. **Untestable in `om-emu` end-to-end** without simulating the whole half-press
   loader + dynamic code patch lifecycle.

### Better pathway: Static hooks + builder in flash tail, **data-only** `PROFILES.BIN` on SD

E-M5 II already has **5,812 bytes** of loaded free tail across sections 0–5
(`1,752 B` in section 1 alone). Everything needed in flash fits comfortably
inside section 1's tail (with ~650 B to spare) or split cleanly across sec1 + sec3:

| Piece (static in flash) | Size | Notes |
| --- | ---: | --- |
| PEN-F builder + 12 gain ptrs + 40 B gain data | 592 B | Statically relocated at build time (matches `em5ii-fw` Stage 1) |
| `color_stub` (selector hook `0x604df2b6`) | ~100 B | Checks `.bss` `pack_ptr`; if `NULL` or no match -> stock |
| `relabel_stub` (getter hook `0x60c012cb`) | ~90 B | Checks `.bss` `pack_ptr`; if `NULL` or no match -> stock |
| SD **data-only** loader (reads `C:\E118MOD\PROFILES.BIN`) | ~320 B | Allocates uncached buffer (`scheap_phyalloc`), reads + validates CRC-32, publishes `pack_ptr` via one atomic 32-bit `.bss` store |
| **Total** | **~1,100 B** | Fits in section 1 tail (`1,752 B`) alone |

What this pathway achieves:
- **Zero runtime writes to code RAM** — all three hooks are patched statically in
  the image; the only runtime state is a 1-byte latch + 4-byte `pack_ptr` in
  proven `.bss` (strictly following `caduceus-ep7`'s rule).
- **Zero I-cache invalidation or cross-core code-coherency bugs** — all code is
  static from boot; `PROFILES.BIN` is **pure data** stored in an uncached
  `scheap_phyalloc` buffer (`0xa140c540+`), immediately visible to all three CPU
  cores.
- **Zero torn-patch races** — hooks gracefully fall through to stock while
  `pack_ptr == 0`, then switch atomically on one aligned 32-bit `.bss` write.
- **Still 100% SD-editable with one flash** — tuning profiles, adding/removing
  looks, or renaming slots only rewrites `PROFILES.BIN` on the SD card (no
  reflash, no assembler, no PEN-F file needed after the initial build).
- **Directly verifiable in `om-emu` right now** — `om-emu` (already in the repo,
  with Node v24 installed) boots E-M5 II 4.1 and already has `em5ii-fw`'s
  `emu_color_check.mjs` to validate byte-identical COLOR output against PEN-F.

### Recommended staged execution order

1. **Stage 0 (no flash, `U_SHELL` recon via `PARAMDT/CP000001.CSV`):** Test
   whether `U_SHELL` comes up on E-M5 II 4.1. Use it read-only to confirm live
   addresses (`0x604df2b6`, `0x60c012cb`, `0x60620f14`), verify how "Custom"
   maps to `IMGPRO_PICTURE_MODE`, and find a clean unused `.bss` word (and
   optionally test whether `memload` can write code RAM if RAM-only prototyping
   is desired).
2. **Stage 1 (host emulation in `om-emu`, not custom `mn103_trace.py`):**
   Build the **static-hook + data-only `PROFILES.BIN`** image (or, as a minimal
   first hardware proof, `em5ii-fw` Stage 1 with one baked look on carrier mode 3
   Muted or 5 i-Enhance). Validate full boot + `emu_color_check.mjs` + relabel
   getter + `HLS_EVENT` data-loader path in **`om-emu`** using real MN103 ISA
   semantics.
3. **Stage 2 (optional, only if ever needed):** Only pay for a runtime code-plugin
   loader if a future feature genuinely outgrows the 5.8 KB of free flash tail
   (e.g., if `load-padding` / section-end extension isn't preferred — and even
   then, `em10-fw` showed extending a section end + loading in `FILEFGND` is
   cleaner on TruePic VII than self-modifying code from `HLS_EVENT`).
