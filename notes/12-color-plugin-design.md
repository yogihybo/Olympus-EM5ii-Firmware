# 12 — COLOR profile as a loader plugin: design (2026-12-02)

The loader (stub + plugin API) is built and emulation-clean (notes/08, /10) and
all pre-flash items are resolved (notes/04, /07, /11). This note designs the
**real payload**: deliver the PEN-F COLOR profile as a card plugin our loader
runs, instead of the proof-of-life plugin.

## What the COLOR patch actually is (from em5ii-fw Stage 1, addresses re-verified)
em5ii-fw's Stage-1 patch hooks the **picture-mode selector** and, for a chosen
carrier mode, calls a ~500-byte PEN-F "builder" that writes the COLOR profile.
All of these were re-read first-hand from our `disasm/em5ii.raw.s`:

| symbol | E-M5 II 4.1 addr | what |
|---|---|---|
| selector entry | 0x604df257 | `mov a0,a2; mov (4,a2),a3; …` |
| **HOOK** | **0x604df2b6** | `mov (56,a2),d0` + `btst 0x64202e,d0` (9 bytes: `f8 02 38 fc ec 2e 20 64 00`) |
| **RESUME_STOCK** | **0x604df2bf** | the `beq 0x604df2f5` after the displaced btst |
| **EXIT_CACHE_TAG** | **0x604df2a6** | `add 52,a2; tag check; ret` |
| **EXIT_CLEAR_DIRTY** | **0x604df2f5** | `add 100,a2; clear bit; ret` |
| **COLOR_TABLE** | **0x60620f14** | 3,028-byte COLOR table, byte-identical to PEN-F; **unreferenced** by any pointer (the E-M5 II selector has no COLOR case) |

Builder + gain data are **not in the E-M5 II** (FINDINGS 1.1) — they come from the
owner's **PEN-F 3.1** file at build time (copyright; local-only, hash-checked):
`PENF_BUILDER = [0x604f7272, 0x604f746a)` (504 B), `PENF_GAIN_POINTERS = 0x6062fef8`
(12 ptrs → 40 B of gain data).

The stub (em5ii-fw `patches/stage1/stub.s`) composes the mode id from the request
(`byte8<<24 | byte9<<16 | halfword10`), compares to `CARRIER_MODE`; on match it
calls `BUILDER(a0=COLOR_TABLE, a1=SAT_VALUES, d0=movhu(COLOR_TABLE+3024), d1=(12,a2))`
then replays the stock tail (cache-tag / clear-dirty); otherwise it replays the two
displaced instructions and jumps to RESUME_STOCK.

## Why the loader fits this perfectly
- Our loader **does not free the plugin buffer `B` on success** (stub.dis: success
  path `calls (a1); ret` — `scheap_free` is only on failure). So code/data the
  plugin leaves in `B` **persists** for the power cycle — exactly what a resident
  selector hook + builder need.
- `B` is a 16 KiB class-2 slot (notes/07). The whole COLOR payload is ~1.2 KiB
  (sat 16 + gain ptrs 48 + gain 40 + builder 504 + stub ~90 + init code) — fits
  with wide margin.

## Plugin architecture (caduceus-ep7 model)
`PLUGIN.BIN` (delivered into `B`, validated, `init(a0=api_table, d0=B)` called) =
header(32) + **init code** + **color_stub** + **builder(504)** + **gain_ptrs(48)**
+ **gain_data(40)** + **sat(16)**. Layout offsets fixed at pack time.

`init()` turns the relocatable image into a resident patch:
1. `Bc = (d0 & 0x1fffffff) | 0x60000000` — the **cached** alias (hook target and
   builder must execute cached).
2. **Relocate data to runtime B** (B is dynamic, unlike the static PATCH_BASE):
   - write the 12 `gain_ptrs` = `Bc + OFF_GAIN_DATA + (penf_ptr − lo)`;
   - patch the builder's **one** absolute ref (to `PENF_GAIN_POINTERS`) →
     `Bc + OFF_GAIN_POINTERS`;
   - patch the color_stub's B-relative immediates: `SAT_VALUES → Bc+OFF_SAT`,
     and the builder-call target `→ Bc+OFF_BUILDER`.
   (Firmware-fixed targets — COLOR_TABLE, EXIT_*, RESUME_STOCK — are assembled as
   absolute immediates and reached via `mov imm,aN; jmp/calls (aN)`, so they need
   **no** relocation. Intra-payload branches move with B, also none.)
3. **Install the selector hook** via the uncached alias of the hook page: at
   `0xa04df2b6` write `dc <rel32>` where `rel32 = (Bc+OFF_STUB) − 0x604df2b6`,
   pad to 9 bytes with `cb` (nop). Writing uncached means no separate I-cache
   flush is needed for the store; the hook executes from the cached alias.
4. Return 0.

This mirrors `em5ii-fw/tools/build_stage1.py`, but at **runtime against a dynamic
B** instead of the static `PATCH_BASE = 0x603f8140`. (Note that static base would
collide with our loader stub at 0x603f8128 — the plugin/B model avoids the tail
entirely.)

## Carrier mode (needs an owner decision)
`CARRIER_MODE` = the picture mode that renders COLOR. Candidates (FINDINGS/README):
**mode 2 / Natural** (exact PEN-F match, but you lose Natural) or **mode 5 /
i-Enhance** (keep Natural, but scene-adaptive processing may fight a fixed look).
Build-time parameter, defaulted but overridable, like `--carrier-mode`.

## Verification plan
- **Install safety (our emulator, extendable now):** run `init()` under
  `emulate/` and assert: no fault; the 9 hook bytes at 0x604df2b6 become a valid
  `dc rel32 + cb…` to `Bc+OFF_STUB`; the 12 gain pointers and the builder's abs
  ref resolve inside `B`; stub immediates patched; `init` returns 0; and the
  installed stub, run for a non-carrier mode, **replays the stock path to
  RESUME_STOCK** (boot/liveview path unharmed), and for the carrier mode calls the
  builder with the 4 documented args. This is the brick-relevant check.
- **Colour correctness (out of this emulator's scope):** needs the image-pipeline
  model — `om-emu` + em5ii-fw's `tools/emu_color_check.mjs` compares the carrier
  mode's output to PEN-F COLOR byte-for-byte. Wire the patched image (or the
  plugin-installed state) into that, separately.

## Risk framing (honest; upstream STAGE2 "Option C")
This is upstream's **high-risk endgame**: it modifies a **live image-pipeline code
path** and adds file access + resident memory + a second hook, **stacked on a
Stage-1 COLOR patch that is itself hardware-unverified**. em5ii-fw's own advice:
do the baked-look "Option B" and **prove Stage 1 on a camera before the SD route**.
Our loader removes the *loader-side* brick risk (emulation-clean, fail-safe), but:
- a bug in the **selector hook / builder args** can crash during image processing
  (not boot — only when the carrier mode is used);
- colour output is unproven until run through `om-emu`.
Mitigation: keep the carrier-mode gate tight, verify install in-emulator, validate
colour in om-emu, and (owner step) prove Stage 1 statically-flashed on hardware
before trusting the SD-delivered form.

> **Superseded by v1 (notes/15, 2026-12-02):** the single-profile design below was
> extended to **multiple profiles + menu relabel from an SD-editable pack**. The
> `cmp CARRIER_MODE` stub became a pack table-walk, a second hook relabels the menu
> (`0x60c012cb`), `look.json`/`--defsym` were dropped for `profiles.json`, and the
> harness grew to `27/27`. The envelope and PEN-F handling are unchanged; the status
> below is the v0 record.

## Status — IMPLEMENTED + install-safety VERIFIED (2026-12-02)
1. **DONE** `plugin/color_plugin.s` — `init` (relocations + hook install) and the
   resident `stub`/`builder`/data reservations in one PIC object (the stub uses
   abs-immediate + register-indirect `jmp` for firmware targets; all B-relative
   data is patched by `init` at load). Assembles with **zero runtime relocations**
   (`color_build.sh` asserts this).
2. **DONE** `plugin/pack_color.py` (+ `look.json`, `color_build.sh`) — pulls the
   PEN-F builder [0x604f7272,0x604f746a) + 12 gain pointers + 40 B gain data from
   the owner's decoded PEN-F 3.1 main (sha256-gated, **never committed**), stores
   gain pointers as *relative* offsets for `init` to relocate, fills the SAT look,
   writes the loader header (E118/fwid 0x11800401/size/CRC-32). Builds a 944 B
   `COLOR_PLUGIN.BIN`, loader self-check PASS.
3. **DONE + VERIFIED** `emulate/color_install_test.py` — runs `init` against the
   real E-M5 II image + the real `COLOR_PLUGIN.BIN`, then asserts, **14/14**:
   - `init` runs with no fault (236 steps);
   - the selector hook at `0x604df2b6` is `jmp <rel32> + 4×nop`, rel32 → `Bc+stub`;
   - the builder's one absolute gain-ptr ref (builder+77) is relocated to
     `Bc+gain_ptrs`; all 12 gain pointers relocated into B; stub SAT immediate →
     `Bc+sat`;
   - **non-carrier mode replays the stock path to RESUME_STOCK** and never calls
     the builder (boot/liveview path unharmed);
   - carrier mode calls the builder exactly once with `a0=COLOR_TABLE`,
     `a1=Bc+sat`, `d1=(12,a2)`, and reaches a normal exit.
   The harness re-decodes the plugin *from patched memory* after `init`, so the
   executed stub reflects init's self-modification (not the link-time placeholder).
4. **TODO (separate, owner):** colour-output correctness via om-emu +
   em5ii-fw `tools/emu_color_check.mjs`; carrier-mode choice (2/Natural vs
   5/i-Enhance); hardware proof of Stage-1 before trusting the SD-delivered form.
