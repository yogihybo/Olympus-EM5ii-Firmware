# 06 — Review: cmdada/em10-fw (2026-12-02)

Repo: https://github.com/cmdada/em10-fw (GPL-3.0). E-M10 Mark I, v1.4, sig 0x1130,
base 0x7D991020. **Same TruePic VII generation as our E-M5 II** (three Panasonic MN103S
cores, disassembled `am33-2`, three-core µITRON 4.0, UART/USF/Wi-Fi shells, named symbols).
Verdict: **the single most useful external resource for this port** — it treats the E-M5 II
as a first-class *donor* and ships the toolchain that breaks our disassembly wall.

## Why it matters most

### 1. It already targets the E-M5 II image directly
`tools/donor.sh NAME BIN` unpacks any OM-D firmware, finds its base, runs objdump, and builds
a per-image `fw.db`. `focus.md` lists E-M5 II (v4.1) as a donor and **confirms our base
`0x60021020`** (via `tools/findbase.py`; matches the mirror's entry-points). Named **E-M5 II**
addresses it already published:
- `api_rec_Exec_Lens_Mf_Drive` @**0x602E8E3B** (REC-API cmd 0x28, per-frame lens-step)
- `startFocusBktTimer` @**0x60852C6B** (focus-bracket 500 ms timer)
- Focus bracketing is a *full* feature on the E-M5 II (4 layers); good donor map in `focus.md`.

### 2. It is the toolchain answer (breaks the disasm wall)
The generic pipeline, parameterised by env vars, runs on **our already-decoded E-M5 II block**:
```
mn10300-elf-objdump -D -b binary -m am33-2 --adjust-vma=0x60021020 \
    em5ii_4.1/00_0100_40300020.decoded.bin > raw.s
FW_BASE=0x60021020 FW_IMG=<block> FW_DB=em5ii.db FW_RAW=raw.s python3 tools/mkdb.py
FW_BASE=0x60021020 FW_DB=em5ii.db python3 tools/funcs.py
```
Then `FW_DB=em5ii.db tools/show.py 0x60be2dd7 -fn` prints a whole function with **hex
immediates, string refs, callee names AND callers** (xref table). That is exactly the
capability notes/02–05 kept deferring. mkdb builds ~67.6k functions with xrefs+strings.
- The **only** new dependency is `mn10300-elf` **binutils 2.45** objdump (Windows: MSYS2 or
  WSL). We already have the decoded block, so we can skip the wine/unpack step and feed objdump
  directly. `tools/setup.sh` / `tools/donor.sh` show the exact invocation.
- Bonus: `tools/ghidra.sh` + `.mcp.json` provide a **Ghidra MN103 module + Ghidra MCP server**
  (txt231's GhidraMn10300) for decompilation; `tools/olympus_cpu_isa_13250-040e.pdf` is the
  real MN103/AM33 ISA manual.

### 3. A second SD-code loader reference — and it loads AT STARTUP
`notes/plugins.md` + `plugins/loader/`. Unlike EP7 (half-press), **em10 loads plugins at
startup** from `C:\PLUGINS\`, with a Setup>Homebrew page. Closer to the "on start" model.
Key design facts that transfer:
- **File I/O runs in the file task's own loop.** `sub_7DEA8CA1` routes file calls; in
  **FILEFGND (task 18, CPU0)** they run directly, from other CPU0 tasks they become a message
  to FILEFGND. Since adabit15 every card access runs *inside* FILEFGND from a hook at the top
  of its message loop; GUI/capture hooks only set flags. (EP7's equivalent was the FILECLBK
  task-16 RPC — same "don't do card I/O from the wrong task" rule.)
- **Cache aliasing confirmed again:** loader data linked at the **uncached** view
  (0xA0A7xxxx on em10); text/rodata run **cached**; cache controller invalidated only at boot.
  Same write-uncached / execute-cached rule as EP7's ±0x40000000.
- Versioned plugin API struct (`plugins/sdk/em10.h`, API 6): check `api->version` before new
  fields. Nine working plugins (partcol, rawmono, filmsim, hwcol, hwkey, focusbkt, immich…).

## CORRECTION it forces to notes/02 (free space)

> notes/02 called the section **tail padding** (~5.8 KB total) "where hook/loader/stub go."
> em10-fw shows that is **wrong by default**: `c_start` copies block 00 section-by-section from
> a descriptor table **and skips the padding between sections** — so bytes written into the
> `0xFF` padding are in the flash image but **NOT in RAM at run time** (they cost em10 three
> non-booting builds). The padding is usable only after a **`load-padding`** patch that extends
> the section descriptor to copy it (em10 `tools/patch.py load-padding`; their loader lives in
> padding 0x7DC9D803–0x7DD00000 and only booted once load-padding was added, adabit18).

For the E-M5 II loader stub, therefore, choose one:
- (a) a **load-padding-style** descriptor edit to make a tail RAM-resident (our section table is
  at 0x60026d24, mask @0xa1c18af8 — verify the skip-padding behaviour first), or
- (b) hook into **dead-but-loaded** code (EP7's approach: dead sdk/debug-shell handlers).
Also re-confirmed: MN103 **faults on unaligned 32-bit loads** — `.balign` every word table.

> **Final (2026-12-10, notes/34 §11–12):** `load-padding` has no counterpart on the E-M5 II. Block 0
> only hands `{section start, end(8)}` to copy hardware with its own per-section limits; no copy loop or
> length table exists in block 0, and flash test C1 showed gaps, slot and tail never load (although the
> updater writes them).
>
> **Correction (2026-12-04, notes/23 L1b, camera):** section *tails* are loaded, but the *gaps
> between* sections are NOT — a flashed marker in the sec1→sec2 gap never reached RAM.
>
> **RESOLVED on the E-M5 II build (2026-12-02): neither (a) nor (b) is needed — the tail
> padding is already RAM-resident.** em10-fw's "skip-padding" is an E-M10 property, NOT shared.
> E-M5 II `c_start` = `sub_60041acf`; between its "m_5"/"m_7" boot markers it calls
> `sub_60042276` **once**, which issues a **single whole-region flash DMA** of RAM
> `0x60130000 → 0x61136000` (start = `*(0x60026d2c)` = sec0 dst; end = `sub_600420ad(8)` =
> sec7 end 0x61136000). One contiguous destination span ⇒ every interior byte, tail padding
> included, is loaded. The section descriptor table (`{dst, flash_src, dst}` triples @0x60026d24,
> no size field) and the hardcoded padding-inclusive end table (`sub_600420ad`) are consumed
> **only** by the per-section **error re-read** path (`sub_6004210f` ← `UserSub_FlashReadErr`),
> not the normal boot copy. **Decision: put the stub in tail padding directly** (notes/05);
> no `load-padding` patch, no dead-code hunt. em10 needed load-padding because its c_start
> copied per-section by size; ours does not. (Flash sources are non-contiguous — flash span
> 0xe8000 > RAM span 0xa7000 for sec0 — but the RAM destination is contiguous, which is what
> governs stub residency; patch a tail via `flash_src + (ram_addr − dst_start)`.)

## Caveats
- **License: GPL-3.0** (our em5ii-fw/caduceus refs are Apache-2.0). Fine to *use* the tools and
  read the notes for a personal port; do **not** copy GPL source into our project files or
  redistribute mixed. Keep em10-fw/ gitignored (done).
- E-M10 I addresses (0x7D99_1020 base) **do not transfer** — "shapes transfer, offsets do not."
  Use em10 for method/structure and the E-M5 II *donor* db for our actual addresses.
- Toolchain still needs a build env (objdump build, and wine only if unpacking from scratch —
  we can skip it).

## Recommended next action
Stand up `mn10300-elf` objdump (MSYS2/WSL), build an **E-M5 II `fw.db`** from our decoded block
via em10-fw's mkdb/funcs, then use `show.py` to finally pin: the HLS_EVENT trigger-tracker +
tid slot (notes/04), the clean fopen/fread/fseek/ftell/fclose set and scheap class-2 alloc
(notes/05), and to settle the load-padding vs dead-code stub decision above.
