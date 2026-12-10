# 33 — Section ranges and empty space in block 0 (E-M5 II 4.1)

Companion to notes/05 (loader), notes/07 (disasm DB), notes/23 (flash ladder, load order) and
notes/31 (plugin roadmap). Question asked: *can code live in the empty space between sections?*
This note maps every section span, every gap, and the tables/code that address them.

> **Answer (2026-12-10, notes/34 §11–12): no.** Boot never copies the gaps, the sec7/8 slot or the tail
> (flash test C1), although the updater writes them to flash; the copy's per-section limits live
> outside block 0, so the table edits sketched below cannot change what loads. Head-region 0xFF runs
> are in use. More space comes from `PLUGIN.BIN` (notes/31).

Everything below was derived on this machine from `em5ii_4.1/00_0100_40300020.decoded.bin`
(notes/32 decode step) plus a freshly built disassembly DB — no camera time involved.

## Disassembly DB (rebuilt here, matches notes/07 exactly)

```
mn10300-elf-objdump -D -b binary -m am33-2 --adjust-vma=0x60021020 \
    em5ii_4.1/00_0100_40300020.decoded.bin > disasm/em5ii.raw.s      # 432 MB, 24 s
FW_BASE=0x60021020 FW_IMG=em5ii_4.1/00_0100_40300020.decoded.bin \
FW_RAW=disasm/em5ii.raw.s FW_DB=disasm/em5ii.db python em10-fw/tools/mkdb.py
# -> 7,406,919 insns  877,522 xrefs        (identical to notes/07)
FW_BASE=0x60021020 FW_DB=disasm/em5ii.db python em10-fw/tools/funcs.py
# -> 74,279 funcs, 4,903 named, 4,027 with file   (identical to notes/07)
```

`em10-fw/` (cmdada/em10-fw, GPL-3.0) and `disasm/` are gitignored working data, never committed.
Spot check reproduces notes/07: `show.py 0x606cd128` → `mov 0x609656e3,a0 ; "HLS_EVENT"` +
`call 0x60069cad,...,0x34 ; acre_Task1`.

## Addressing model (verified on all 8 sections)

```
payload_offset = RAM_addr − 0x60021020 = FLASH_addr − 0x40300020
```

`0x60021020` is the analysis/execution base (notes/07); `0x40300020` is the block's payload
address from the container header (notes/01). Each section's flash start and its RAM start give
the *same* payload offset for all 8 sections — the flash→RAM copy is 1:1 within a section.

## The section map

Descriptor table at `0x60026d24` (payload `0x5D04`): 8 entries × 3 words,
`(ram_start, flash_start, ram_start)` — third word duplicates the first. RAM ends come from the
end table `sub_600420ad` (switch on d0 = 1..8; callers: `sub_6004210f`, `UserSub_FlashReadErr`,
`sub_60042276`).

| sec | load / name (notes/23) | RAM span | size B | flash start | payload span |
|----:|------------------------|----------|-------:|-------------|--------------|
| 1 | 1 — sec0 `.penf` | 0x60130000–0x601d7000 | 684,032 | 0x4040f000 | 0x010efe0–0x01b5fe0 |
| 2 | 2 — sec1 `.text` | 0x60218000–0x603f8800 | 1,968,128 | 0x404f7000 | 0x01f6fe0–0x03d77e0 |
| 3 | 3 — sec2 (most hooks) | 0x60411000–0x6068f800 | 2,615,296 | 0x406f0000 | 0x03effe0–0x066e7e0 |
| 4 | 4 — sec3 `.tier1` | 0x606c6000–0x60a5f800 | 3,774,464 | 0x409a5000 | 0x06a4fe0–0x0a3e7e0 |
| 5 | 5 — sec4 `.tier2` | 0x60aaa000–0x60fe2800 | 5,474,304 | 0x40d89000 | 0x0a88fe0–0x0fc17e0 |
| 6 | 6 — sec5 `.tier2b` | 0x61042000–0x61124000 | 925,696 | 0x41321000 | 0x1020fe0–0x1102fe0 |
| 7 | — | empty (start = end = 0x61132000) | 0 | 0x41411000 | 0x1110fe0 |
| 8 | — | empty (start = end = 0x61136000) | 0 | 0x41415000 | 0x1114fe0 |

Sections 7/8 are zero-size reserved slots whose flash starts sit 16 KiB apart inside the FF tail
region. Load bits live at `0xa1c18af8` (reads `0x7f` after boot, notes/23). The end-table values
match every known tail end: sec0 tail 0x601d6c54+940 = 0x601d7000, sec1 tail 0x603f8128+1752 =
0x603f8800, L1b marker 0x6068f7c0 < 0x6068f800, sec3 tail 0x60a5f3a0+1120 = 0x60a5f800
(notes/05, notes/23).

## Loader plumbing (who reads these tables)

- `sub_60042276` (called once from `c_start`/`sub_60041acf` at 0x60041b04): builds a stack
  argument block, normalizes **end(sec 8) = 0x61136000** and **sec-1 RAM start = 0x60130000** (descriptor e0 word 2 @ `0x60026d2c` — *not* the sec-1 flash start `0x4040f000`; emulator-verified, see notes/34 Phase A)
  through `sub_60080917` (an alias normalizer, *not* a sector calculator — see the mailbox trace
  below), then calls `sub_6008233a` / `sub_60081e59` (0x38 stack). This arms the whole block-0
  span; it is *not* itself the per-section copy.
- `sub_6004210f`: per-section load wait/step. Callers: `sub_60041d86` (inside c_start),
  `sub_60196f22`, and `sub_6019749a` ×5 — these wrap the user-start-sequence sites from
  notes/23 (0x60196f43, 0x60197146, 0x60197d4c, 0x60197d76, 0x60197dfb, 0x60197e0b), which all
  live in section 1: the section-1 image carries the machinery that loads sections 2..6.
- `UserSub_FlashReadErr` + the end table: the error re-read path (notes/05), padding-inclusive ends.
- notes/05's "one contiguous DMA 0x60130000→0x61136000" is **superseded by notes/23 L1b**
  (camera-tested): the inter-section gap is *not* present in RAM after boot while every section
  tail is — the copy is per-section, not one bulk DMA.

## Mailbox trace: where the start/end codes actually live (2026-12-10)

The copy window is programmed into a **hardware mailbox at `0x997000xx`** by `sub_60081e59`
(called only from `sub_6004210f`, `sub_60042276`, and the uncalled debug wrapper
`sub_60082915`). `sub_60080917` is just an alias normalizer: identity below `0x80000000`;
`[0x80000000,0x81000000)` → `0x40000000|(a&0x3FFFFFFF)` (flash alias pair);
`[0x81000000,0xA0000000)` identity; `[0xA0000000,0xC0000000)` → `a−0x40000000` (the uncached
`0xa…` ↔ cached `0x6…` pair used project-wide); identity at/above `0xC0000000`.

`sub_6008233a` resets the mailbox (`0x99700000 &= −4`, `0x99700004 = 0`). Request block layout
(at `a0`; `inc4` = +4): `req[2]` selects a register pair, `req[3]/req[4]` set control bits,
`req[0x10]` applies a bit mask to `0x99700004` (`req[0] << req[2]`, set if 1 / clear if 0),
`req[1]` touches the trigger regs (0 → clear low 5 bits of `0x99700010/14/18/1c`; 1 → set
bit 0 of `0x99700010`+`0x99700014`); bad values set error bits and land in the DbgSup
error printer at `0x60082187`.

| cmd `req[2]` | registers written | used by |
|---|---|---|
| 1 | `0x99700040 ← req[0xc]`, `0x99700044 ← req[8]` | — |
| 2 | `0x99700048 ← req[0xc]`, `0x9970004c ← req[8]` | — |
| 4 | `0x99700050 ← req[0xc]`, `0x99700054 ← req[8]` | — |
| **8** | **`0x99700058 ← req[0xc]`, `0x9970005c ← req[8]`** | both boot callers |

Control: `0x99700010 = (0x99700010 & 0xfffcffff) | (req[4]<<17) | (req[3]<<16)` — both boot
requests carry `req[3]=req[4]=1`, i.e. **bits 16+17 of `0x99700010`** accompany every window
write. `0x99700000` is read/masked (`& −4`) at entry — ownership/lock against the other side
of the mailbox (`OlyEvWtCpu` = wait-for-CPU-event, `0x60069138`). The consumer of the window
registers lives outside block 0 (boot stage / system controller), which is why the per-section
copy itself is nowhere in the image.

**The two window issuers (the start/end codes):**

- `sub_60042276` — once, from `c_start` (0x60041b04): cmd 8 with `0x99700058 = 0x4040f000`
  (**sec-1 flash start**, descriptor word 1) and `0x9970005c = 0x61136000` (**sec-8 RAM end**,
  end table). Arms the full block span.
- `sub_6004210f` — per section: waits `OlyEvWtCpu` for the section index (`extbu d2`);
  index < 7 → cmd 8 with `0x99700058 = *(descriptor+12+8)` (descriptor entry 1, third word =
  `0x60218000`, sec-2 RAM start — read **at runtime from the table**, constant offset as
  assembled) and `0x9970005c = 0x61136000`; index ≥ 7 → `sub_60082352` instead. On completion:
  `sub_6006da6c` (index ≤ 5), then the load bit `0xa1c18af8 |= 1 << (counter−1)` — the bits
  that read `0x7f` after boot (notes/23).

So the window bounds are **data-driven from the descriptor table and end table at boot** — the
cleanest patch points for the empty-space idea are the tables themselves (RAM-resident head
region), not code. What the controller does with `{0x58, 0x5c}` (linear copy? skip-FF? per
section handshake via `OlyEvWtCpu`?) can only be settled on the other side of the mailbox or
on-camera; L1b already bounds the answer: tails load, gaps do not.

## Empty-space inventory (payload offsets, 21,364,672 B total)

| region | RAM addr | bytes | contents |
|--------|----------|------:|----------|
| head | 0x60021020–0x60130000 | 1,109,984 | **in use**: ~50% zeros + 15% FF; holds the descriptor table (0x60026d24), `c_start` (0x60041acf), the section-loader code (0x60196f43…), vectors. Loaded before section 1 by the boot stage. |
| gap 1 | 0x601d7000–0x60218000 | 266,240 | **in use**: 292 non-FF runs / 138,197 B — pointer tables into sec1/sec2 RAM (0x601b27xx, 0x60281axx), u16 tables, one ~24 KiB high-entropy run. Treat as reserved. |
| gap 2 | 0x603f8800–0x60411000 | 100,352 | 100% 0xFF |
| gap 3 | 0x6068f800–0x606c6000 | 223,232 | 100% 0xFF |
| gap 4 | 0x60a5f800–0x60aaa000 | 305,152 | 100% 0xFF |
| gap 5 | 0x60fe2800–0x61042000 | 391,168 | 100% 0xFF |
| gap 6 | 0x61124000–0x61132000 | 57,344 | 100% 0xFF |
| gap 7/8 slots | 0x61132000–0x61136000 | 16,384 | 100% 0xFF |
| tail | 0x61136000–0x61480fe0 | 3,452,896 | 99.88% 0xFF (~4 KiB non-FF at the very end) |

**Pure-FF free space: ≈ 1.07 MB between sections + ≈ 3.3 MB tail ≈ 4.4 MB total**, versus 15.4 MB
of section content. RAM gaps mirror the flash gaps 1:1 (same sizes), and L1b proved the gaps are
not loaded at boot — so today that space exists in flash but never reaches RAM.

## What "extending the start/end sector codes" would take

> **Superseded by notes/34 §11–12:** the copy hardware ignores the written window end (C1) and keeps
> its own per-section limits; the plan below was tested and does not work on this body.

The copy ranges are fully data-driven: descriptor table `(ram_start, flash_start)` pairs +
end-table RAM ends + `sub_60080917` sector conversion. To park plugin code in empty space:

1. Pick a gap or extend a tail: largest single runs are gap 5 (390 KB, RAM 0x60fe2800+),
   gap 4 (304 KB) and the tail (3.3 MB, but no section covers it — sections 7/8 are the only
   entries past sec 6 and both are zero-size, so the tail is the natural "section 7" home).
2. Write the plugin blob into the gap in the *patched image* (repack keeps everything else),
   then extend the owning section's flash_start/ram_start/end (descriptor + end table) so the
   per-section copy covers it — e.g. grow sec 6's end from 0x61124000 into gap 6 + slots 7/8,
   or give sec 7 a real span over the tail.
3. Load-order rule still applies (notes/28): code loaded as part of section *n* is reachable by
   section *n* and later only.
4. The update file's own size/CRC and the updater's write range must cover the extended spans
   (flash_ladder.py / encode pipeline already rebuild the whole block).

Open questions for a later pass: the exact sector-code format produced by `sub_60080917`; which
stage performs the per-section copies (boot monitor vs. payload code); what the head region's
zero half and gap 1's 24 KiB run actually are (possible compressed metadata).

---

## Correction (2026-12-10, emulator-verified)

`sub_60042276` arms `0x99700058` with descriptor **e0 word 2 = `0x60130000`** (the
sec-1 **RAM** start read from `0x60026D2C`), not the sec-1 flash start `0x4040f000`
(= e0 word 1, which no block-0 code path reads). `0x9970005C` gets end(sec 8) =
`0x61136000`. Verified by driving the real code on the om-emu core in
`cc_profiles/verify_bootloader.mjs` (107/107 checks, see notes/34 Phase A results).

Further corrections from the same emulator session (full detail in notes/34,
"Phase A emulator results"):

- **Descriptor third word:** equals word 0 (`ram_start`) in **all 8** entries, not
  7/8 as first tabulated. With `udfu01` resolved below, the stride arithmetic in the
  "Loader plumbing" section stands, but no block-0 reader distinguishes the third word.
- **`udfu01 12,d2` at `0x6004217B`** = `d2 *= 12` (op `0xF9`, nn=1/tt=1, signed byte
  immediate) — the descriptor-scaling wildcard is resolved: `d2` walks the 12-byte
  (3-word) descriptor entries, matching the `(ram, flash, ram)` layout above.
- **Mailbox cmd 1/2/4 (`0x99700040/44`, `48/4c`, `50/54`) have no issuer in block 0.**
  A full sweep of the decoded image finds no writer; those windows belong to the
  monitor side. Block-0 code only uses cmd 8 (per-section load) and the cmd-0 handshake
  registers exercised by the harness.
- **Window registers are write-through, not recomputed:** byte-patching the end8
  immediate changes only `0x9970005C`; patching descriptor e3.w2 (payload `0x5D30`)
  changes only idx3's `0x99700058`. The driver never derives them from other image
  data — the patched bytes are the only thing that reaches the hardware (H2 writer
  side; the boot-time copy itself still contradicts H1 — see notes/34 §0).
