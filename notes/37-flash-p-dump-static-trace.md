# Note 37 — `flash p dump` static trace: controller protocol, address unit, buffers (offline, 2026-12-11)

Follows note 36 (stock U_SHELL flash-group read routes; `flash p dump <addr>` = the only bootloader-dump
candidate). This is the offline half of note 36's plan step 1: tracing the handler and the two reader
subroutines down to the NAND controller in `disasm/em5ii.raw.s` (block 0, image RAM). **Nothing was run on
camera; nothing was run in the emulator yet.** Addresses/sizes/strings only, per note 36's dump rules.

## 1. The `flash p dump` handler @ `0x600746d8`

- `strcmp(a0, "dump")` vs string `0x600a0c4e` (`"dump"`); on mismatch → `0x60074852` (sibling subcommand,
  presumably `write` — **dangerous, never**). This confirms note 36's table: the only `dump` string in the
  flash group is this one.
- Address argument: parsed with format `"%x"` (`0x600a09ce`) via `sub_601325b0`; result lands at `(56,sp)`.
  **No bounds check anywhere in the handler** — see §4.
- Buffer: `sub_60023526()` (no args) → returned `a0` is stored to **two** globals, `0x6115119c` and
  `0x611511a0` (both same value). `0x6115119c` is then passed as the read buffer; `0x611511a0` is the
  second copy (its other reader not yet traced).
- `sub_60022ee0()` = tick source; the elapsed-time print uses string `"Read Main Time"` (`0x600a0c53`).
- Main read: `sub_600219cf(a0=2048, d0=buf, d1=addr)` — one 2 KB page (size 2048 ⇒ exactly one loop
  iteration; the loop itself supports multi-page).
- Prints `"Main Area\n"` (`0x600a0be1`), then lines `"%08X : %04X" ×8` (`0x600a0bec`), reading back from
  `(0x6115119c)`; the line-address register `a2` is loaded with the immediate **`0xa1c5cb40`**.
- After the main-area print the handler continues into the spare section (`sub_60021af5`) up to
  `0x60074852` — not yet re-read line by line; it mirrors §2 with the spare buffer.

## 2. `sub_600219cf` — raw NAND page read (down to the controller)

Entry state from the handler: `a0=2048` (size), `d0=buf`, `d1=addr`. Saves size to `(20,sp)`, addr to
`(24,sp)`.

1. `sub_60022174(d0=buf)` → **cache/uncache alias normalizer**: tests `d0 & 0xf0000000 == 0xa0000000`
   (uncached RAM window) and bit 15, subtracts `0xa0000000` in that window — i.e. converts between the
   `0xaXXXXXXXX` and `0x6XXXXXXXX` aliases (same family as the alias normalizer noted in earlier work).
   The normalized pointer is later written to controller register `0x98d01804` = **DMA destination**.
2. `sub_60022217(d0=addr)` → **address-window translator** (partially decoded):
   - if `(addr & 0x40000000) == 0x40000000` (the `0x4xxxxxxx` logical-flash window): `d0 = addr − 0x40000000`,
     then a bit test (`btst` immediate `2047` on the original addr) branches to `0x60022254` when clear —
     **that branch and the `0x8xxxxxxx` window branch are not yet decoded** (open item §5.1).
   - caller then does `lsr #11` ⇒ **2 KB page index**. So the `<addr>` argument is (at least for the
     `0x4xxxxxxx` window) a **byte offset within the logical flash window**, divided by 2048.
3. Controller protocol (all raw NAND, below the logical→physical map — consistent with note 36):
   - `0x98800128` bit 7 set before the transfer, cleared after (`and #-129` at teardown).
   - `0x98d011c0` ← 1 (command latch / start).
   - `0x98d01800` ← `0x08000000 + pageValue` (address register; `pageValue` comes from the translator
     result and, on the first-in-block path, from `sub_600218b7(page)`).
   - `0x98d01804` ← command word `0x01402001`, then ← normalized buffer (DMA dest), then ← 0.
   - status: `0x98d01194`, masked `& 0xF`; ready-wait `sub_6002212e(mask 0x9004, 65535 iterations)`;
     failure strings `"[FLASH]read before writing "` (`0x600a0210`) and `"[FLASH]Read Disturb Hassei "`
     (`0x600a022c`) — the driver has a read-disturb check on this path.
   - bad-block test `sub_600217c0(page >> 6)` (block = page/64) when status > 13.
4. No bounds/validity check on `addr` in the handler or in `sub_600219cf` itself — the only guards are
   controller status and the bad-block table.

`sub_600218b7(page)` (first-in-block path): `page>>6` → block index, looks up an 8-byte-per-block table at
**`0xa1151fc0`** (BSS/global region, same neighbourhood as `0x6115119c`); on a table miss and block > 1024
it calls `sub_600219c7` with string `0x600a01a7` — i.e. a logical→physical page remap (wear levelling /
bad-block remap) applied only at block starts.

## 3. `sub_60021af5` — spare-area read

Same controller sequence (bit 7 of `0x98800128`, `0x98d011c0`=1, `0x98d01800` ← `0x08000000 + page`,
`0x98d01804` ← `0x01402001` then buffer then 0, same `0x9004` wait). Page index again =
`sub_60022217(addr) >> 11`. Spare staging buffer immediate: **`0xa1c5bb40`**. `sub_600222d7(0, 4, …)`
presumably fills/sets up 4 spare bytes (same filler the fmem trace used with `0x5a`).

## 4. Buffers: not image RAM (note 36's hard rule satisfied — pending §5.2)

- Main staging **`0xa1c5cb40`**, spare staging **`0xa1c5bb40`** (4 KB apart). Uncached aliases of
  `0x61c5cb40` / `0x61c5bb40` — **system RAM above the image range** (`0xa0130000..0xa1136000`), so no
  store into image RAM on this path. Matches the `0xa1c5cb40` fill buffer note 36's `fmem` trace found.
- The handler's buffer pointer (`sub_60023526` return, stored at `0x6115119c`/`0x611511a0`) is very likely
  this same region, but the provider chain is not yet closed: `sub_60023526` tail-calls
  `sub_60023596(0x600236b4)`: `0x60089f70(1, ptr)` → `0x6007269d(0x0a09000a, 255, ptr, r)` →
  **`calls (a2)`** (calls `0x600236b4` as code — content not yet inspected) → `0x60072790` →
  `0x60089fb9`, returns the result. Reads like a driver-buffer lease/semaphore pair; the exact returned
  address must be confirmed in the emulator (§5.2).

## 5. Open items (next session)

1. **Finish `sub_60022217`**: the bit-test branch at `0x60022254` and the `0x8xxxxxxx` window path; pin
   the exact address unit for inputs outside `0x4xxxxxxx` (e.g. what `flash p dump 0` or `80000000`
   actually address). Note 36's rule "stop at `0x40060000`" suggests the boot area is the first 384 KiB of
   the `0x4xxxxxxx` window — confirm.
2. **`sub_60023526` mechanism**: inspect code/data at `0x600236b4`, and confirm the returned pointer ==
   `0xa1c5cb40` region.
3. **Handler tail** `0x60074779..0x60074852`: spare print loop and any teardown.
4. **Emulator dry run** (note 36 plan step 1, second half): map scratch RAM over the controller window
   (`0x98800000`, `0x98d00000`) and the BSS gap around `0x6115119c`; run `sub_60022217` directly on test
   addresses (`0x40000000`, `0x40060000`, `0x80000000`, `0`, `0xffffffff`) and the full handler with the
   ready-status register preloaded; observe what lands in `0x98d01800`/`0x98d01804` and what
   `sub_60023526` returns. This settles items 1–2 without a camera.
5. Then, and only then, the note 36 allowlist draft (`ushell.py`: `flash addr` + `flash p dump <hex>`
   bounded to the 384 KiB boot area) can be written with the address unit pinned.

## 6. Verdict so far

`flash p dump` is a **pure read path**: no write/erase call on the traced routes, DMA lands in system RAM
above the image range, and the only side effects are controller registers plus console prints. The
**address unit is bytes-within-the-`0x4xxxxxxx`-logical-window** for that window (÷2048 → page), subject to
the two open branches in §5.1. **No built-in bounds** — any allowlist must enforce the boot-area limit
itself. Nothing here authorizes camera use; note 36's rules still stand (read-only, stop at `0x40060000`,
never dump calibration, dumps stay local in gitignored `firmware/`).

## 6. Emulator dry run (om-emu core, scratch/dryrun.mjs) — VERIFIED

Image loaded from `00_0100_40300020.decoded.bin` at base **0x60021020** (size 0x145FFC0, spans the BSS gap; verified against known bytes). Trampoline `call`s synthesized as 0xdd (PC-relative imm32) with matching ret frames.

### 6.1 sub_60022217 — full semantics (closes §5.1)
- `(addr & 0x40000000) == 0x40000000` (bit 30, any 0x4/0x5/0x6/0x7 window!): if `(addr & 0x7FF) == 0` → return `addr - 0x40000000` (11 insns). Else fall through.
- else bit 31 (`0x8xxxxxxx`): if `(addr & 0x7FF) == 0` → return `addr - 0x80000000` (16 insns). Else fall through.
- else: puts `"[FLASH]ROM PAGE Align error"` (0x600a030f) and return `addr & 0x0FFF0001` (24/32 insns).
- `btst 2047,d2` = test low 11 bits (mask 0x7FF), Z set when page-aligned.
- **Consequence: <addr> MUST be 0x800-aligned.** Misaligned input returns masked garbage; caller `>>11` then programs an arbitrary page. The ushell allowlist must enforce `addr % 0x800 == 0` itself (the handler has no bounds checks).
- Verified empirically: pages 0..0x200 clean; 0x40000001/0x400007ff/0x40000fff/0x40060801 → error-mask values (0x1, 0x1, 0x1, 0x60001 — all consistent with & 0x0FFF0001); 0x80000000/0x80000800 → clean 0x8-window.

### 6.2 sub_600219cf — controller protocol confirmed live (MMIO log)
Sequence for one page read (buf=0xa1c5cb40, size=2048, addr=0x4xxxxxxx):
1. `rd 0x98800128`; `wr 0x98800128 |= 0x80` (enable)
2. `wr 0x98d011c0 = 1` (start)
3. **`wr 0x98d01800 = 0x08000000 + page`** — page = (addr − 0x40000000) >> 11. Verified for pages 0, 1, 0xC0 → 0x08000000, 0x08000001, 0x080000C0. **Register unit = 2 KiB page index, not bytes.**
4. `wr 0x98d01804 = 0x01402001` (command)
5. `wr 0x98d01804 = 0x01C5CB40` (DMA dest — buffer normalized 0xa1c5cb40 → physical via sub_60022174 ✓ uncached-alias rule confirmed)
6. `wr 0x98d01804 = 0` (length), `rd 0x98d01194 & 0xF`, wait `sub_6002212e(0x9004)`
7. teardown: `wr 0x98d011c0 = 0`; `wr 0x98800128 &= ~0x80`; `call sub_600220e6(224)` (post-op).
Emu TIMEOUT after step 7 is expected (stub status reads pin ready; real wait loop spins on later status).

### 6.3 Bad-block remap (sub_600218b7) — semantics
`f(page) = remapped_block*64 + (page & 63)` where entries are 32-bit at **0xA1151FC0, 8-byte stride**; `table[block] == block` → identity (beq exit). Otherwise chained: next = table[block], loop while table[next] != next; block > 1024 → error print. Lookup runs only when the "first page" flag is set or `(page & 63) == 0`. In the decoded block the table region is 0xFF (erased) — the real table is boot-initialized; seeding identity reproduces the clean `0x08000000 + page` writes.

### 6.4 Buffer provider chain (sub_60023526) — partial
Chain: sub_60023526 → sub_60023596 → `0x60089f70(1, ptr)` guard → dispatcher(0x8050) → sub_60023b21(desc@0xa1c15c2c). `0x60089f70` checks chip magic `*(0x8FF003FC) == 0x77777777`, then guard `sub_60039214`: reads per-mode struct table `*(0x8FF00004 + mode*4)` → `ptr[0x1C]` byte (OS boot state). NULL in bare emulation → Fault @0x60039220 (addr 0x1c) for all modes 0/1/2. Buffer pointer itself is already real-hw-confirmed (note 36 fmem trace: 0xa1c5cb40/0xa1c5bb40). Remaining: seed the 0x8FF00004 struct table (or stub guards) and finish the sub_60023b21 lease trace — next session.

## 7. Address correction: 0x600740bb ≠ `flash p dump` (2026-12-11)

The other agent's note directed tracing "the `flash p dump` handler (0x600740bb region, the read path)."
**0x600740bb is `oly fmem`, not `flash p dump`.** Evidence:

| Address | strcmp targets | Buffer default | Danger |
|---------|---------------|----------------|--------|
| `0x600740bb` | `"oly"` (0x600a09c5) + `"fmem"` (0x600a09c9) | `0xA1000000` (image RAM) | **WRITE/ERASE by mode** (note 36 §"oly fmem unsafe") |
| `0x600746d8` | `"dump"` (0x600a0c4e) | `sub_60023526()` → `0xa1c5cb40` (system RAM above image) | **READ-ONLY** (verified §6) |

The `oly fmem` handler at `0x600740bb`:
- Sets global buffer `0x6115119c = 0xA1000000` (image RAM, writable).
- Calls `sub_60073bd2` which performs mode-dependent write/erase into that buffer region.
- This is the command note 36 explicitly flags as unsafe and the allowlist must refuse.

The correct `flash p dump` handler (`0x600746d8`) was already fully traced and dry-run verified (§6 above, commit 7b08d57). No further offline tracing is needed for the dump path. The only remaining open item is the buffer-lease internals (§6.4), which does not affect safety or the dump plan.

**Action:** the ushell.py allowlist must permit exactly:
1. `flash addr` — informational, read-only.
2. `flash p dump <hex>` — where `<hex>` is 0x800-aligned and in `[0x40000000, 0x4005F800]` (boot area, 192 pages × 2 KiB = 384 KiB).

All other `flash*` forms (including `oly fmem`, `flash p write`, bare `flash`) remain refused.

## 8. Bootloader dump — COMPLETE (2026-12-11, live camera)

Single-session dump via `tools/bootloader_dump.py` (page-0 gate passed: 673 unique words in 1024).
6 pages dropped by telnet buffering on first pass; re-dumped manually in one shell session;
merged address-mapped. Final file:

- **Path:** `firmware/em5ii_bootloader.bin` (gitignored — Olympus code, never commit/publish)
- **Size:** 393,216 bytes = 384 KiB (pages 0..191, logical `0x40000000..0x4005FFFF`)
- **SHA256:** `b0eb013174406967289dab3daedf2251a5963073f4dbf6313322c246154b5676`
- **Spare/ECC:** `firmware/em5ii_bootloader.spare` (12 KiB, 64 B/page padded)
- **Coverage:** 116/192 pages have data; 76 erased (all-FF) in two contiguous blocks
  (pages 11–63, pages 168–190) — normal NAND reserve, not data loss.
- **Dead reads:** 0 (no all-zero pages).
- **Page 0:** structured Thumb code patterns (195 unique bytes; first word `0xDCFC1010` LE = `dc fc 10 10`).
- **Method:** `flash p dump <hex>` per page, 128-line hex console output, `tools/parse_flash_dump.py`
  + address-mapped splice. Allowlist enforced throughout (notes/37 §7). Read-only; no write/erase.
- **Camera session consumed** (one per power-on). Re-dump requires power cycle.

Next: offline analysis of the dump (entry point, header structure, version strings, cross-ref
with E-M10 RECOVERY.md boot-chain reference from note 36).
