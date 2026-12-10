# 34 — Empty-space load test plan (start/end window codes → gap RAM)

Date: 2026-12-10 · Status: **plan — nothing flashed** · Follows notes/33 (sector-code trace)
Scope: test whether the boot copy's start/end bounds are consumed from the block-0 tables
and whether extending them pulls gap/tail content into RAM. **No plugin work** (deferred).

## 0. Hypotheses

| ID | Statement | Prior |
|----|-----------|-------|
| H0 | per-section copy; gaps never loaded (notes/23 L1b) | current truth |
| H1 | window regs `{0x99700058, 0x9970005c}` drive a **contiguous** flash→RAM copy over `[0x4040f000, end8)` | contradicted by L1b (G2 marker absent) — but L1b only probed gap2 |
| H2 | per-section copy is driven by the **block-0 descriptor/end tables** (patching an entry changes what loads) | notes/33: `sub_6004210f` reads `*(desc+20)` at runtime; `sub_60042276`/`sub_6004210f` read `end(8)` |
| H3 | the monitor/boot-stage has its **own** table; block-0 tables are decorative for the copy | plausible; would kill the idea via tables |

The mailbox consumer is outside block 0, so H1/H2/H3 cannot be settled statically.
One probe build + one readback pass settles which holds.

## 1. Patch surface (exact, verified against decoded block 0)

- **P1 — `end(8)` immediate** in the end-table switch of `sub_600420ad`:
  instruction `cc 00 60 13 61` at RAM `0x60042107` → **payload `0x210E9`, 4 bytes
  `00 60 13 61` → `00 80 14 61`** (end8: `0x61136000` → `0x61148000`, +72 KiB into tail).
  `0x61136000` appears **exactly 3× in the whole image**: descriptor e7 words 0 and 2
  (payload `0x5D58`, `0x5D60`) and this immediate. Patch surface is clean; build script
  must assert the 3 occurrences and patch per variant.
- **P2 — descriptor table** (payload `0x5D04`, 8×(ram, flash, ram)): third-word semantics
  unknown (Phase A item). Variants only if C2b is negative-but-H2-plausible.
- **Markers M0–M7** — 32 B each, tag `GPMn####` + `(0xC0+i)` ramp; all land on verified
  0xFF (M0 on section-3 tail padding, the same tail L1b proved loads):

| M | region | RAM | payload | flash | CG read | current |
|---|--------|-----|---------|-------|---------|---------|
| M0 | sec3 tail pad (ctrl, **must load**) | 0x6068F7A0 | 0x66E780 | 0x4096E7A0 | 0xA068F7A0 | FF (112 B run) |
| M1 | gap2 mid | 0x603F9800 | 0x3D87E0 | 0x406D8800 | 0xA03F9800 | FF |
| M2 | gap4 mid | 0x60A60800 | 0xA3F7E0 | 0x40D3F800 | 0xA0A60800 | FF |
| M3 | gap5 mid | 0x61023800 | 0x10027E0 | 0x41302800 | 0xA1023800 | FF |
| M4 | gap6 start | 0x61124000 | 0x1102FE0 | 0x41403000 | 0xA1124000 | FF |
| M5 | gap7/8 start | 0x61132000 | 0x1110FE0 | 0x41411000 | 0xA1132000 | FF |
| M6 | tail start | 0x61136000 | 0x1114FE0 | 0x41415000 | 0xA1136000 | FF |
| M7 | tail +24 KiB | 0x6113C000 | 0x111AFE0 | 0x4141B000 | 0xA113C000 | FF |

All payload offsets < 0x145FFC0 (block size) → inside the update image's write range.
Readback via debug-shell `CG` at the uncached aliases above (`CG` convention: notes/23).

## 2. Phase A — static + emulator (no camera)

1. Verify patch bytes at build time: assert payload `0x210E9 == 00 60 13 61`; assert the
   3 occurrences of `0x61136000`; assert every marker location is 0xFF pre-patch.
2. Descriptor-format questions (grep raw.s / re-disasm):
   - meaning of the **third word** of each entry (== ram_start in 7/8 entries — size? end? flag?);
   - any other readers of descriptor words besides `sub_6004210f` (`*(desc+20)`);
   - **who issues mailbox cmd 1/2/4** (`0x99700040/44`, `48/4c`, `50/54`) — block 0 shows
     no callers; if none, they belong to the monitor side (relevant to H2/H3);
   - what `sub_60082352` does (index ≥ 7 path in `sub_6004210f`) — may be the section-8
     loader proper or an error/retry path.
3. Build variants with `encode/repack.py`; **changed-span report must equal exactly**
   {markers} ∪ {P1} per variant (repack recomputes container checksums automatically).
   Variants: `V0` stock+markers (C1), `V1` P1 only (C2a), `V2` P1+markers (C2b),
   `V3` P2 variant (C2c, only if Phase A suggests a descriptor mechanism).
4. om-emu: image maps + install-safety suite (27/27) green on V0–V3. **Limitation:** the
   0x997 mailbox is boot-stage hardware the emulator does not model — the load question is
   answered by camera readback only; emulator covers image integrity/install safety.

## 3. Camera ladder (flash_ladder.py, every flash step gated `--i-understand-brick-risk`)

Rails for **every** step: exactly one `E118*.BIN` in DCOLYMP; stock backup on card with the
L2-proven restore step rehearsed; boot check = LED + menu + one JPEG; readback after boot;
probe builds are **data-only** — no hooks, no jumps into loaded space (notes/28 rules,
notes/23 L6 lesson).

- **C0 — zero-flash baseline (stock camera, U_SHELL/CADUCEUS).** `CG` all 8 marker
  aliases (expect FF/decay bits) + read `0x99700058`, `0x9970005c`, `0x99700010`,
  load state `0xA1C18AF0/F8/F9` if accessible. Purpose: baseline + confirm whether the
  window registers are even readable post-boot (informs all later steps). No flash risk.
- **C1 — V0: markers only, stock tables.** Expect: boot OK (L1b precedent — gap markers
  already booted fine), **all markers absent** including M4–M6 (they sit inside the stock
  window `[0x4040f000, 0x61136000)` yet per-section copy skips them). This validates flash
  offsets and the repack→flash→readback pipeline. *If any gap marker appears → H1-like
  contiguous copy exists; stop, re-analyze, the rest of the ladder is moot.*
- **C2a — V1: P1 only (end8 → 0x61148000), no markers.** Isolates table-patch boot risk
  alone. Expect boot OK. *If boot fails → end8 is boot-critical or monitor-validated →
  restore stock, this route is closed (H3-flavored), document and stop.*
- **C2b — V2: P1 + markers (the decisive step).** Readback all 8 + matrix below.
- **C2c — V3 descriptor variant (optional).** Only if C2b is negative and Phase A found a
  concrete descriptor mechanism worth testing (e.g., give section 8 / section 6 a real
  span). One step, same rails.
- **C3 — functional (deferred, post-decision).** Only on a positive result: inert stub in
  the loaded region (write-a-constant-to-scratch), then — separately, per notes/28 — the
  hook stub respecting load order. Plugin integration remains out of scope here.

## 4. Decision matrix (C2b readback)

| Result | Verdict | Next |
|--------|---------|------|
| M0 loads, M1–M7 absent | H0 reconfirmed end-to-end with the right probes | route closed via tables → tail-padding (notes/05/28) or PLUGIN.BIN |
| M0 + M6/M7 load | end8 consumed as copy boundary; per-section copy | C2c: find which descriptor/span change extends per-section reach; usable space = tail first |
| M0 + M4/M5/M6/M7 load, M1–M3 absent | boundary/section-6+ special | map the rule; gap6+7/8 (72 KiB) + tail usable |
| all M1–M7 load | contiguous window copy (H1) — **contradicts L1b** | recheck L1b G2 offset; if it stands, whole 1.09 MiB gaps + tail usable |
| boot failure at C2a | tables boot-critical | restore, close route, document |
| C1 shows any marker | H1 already true pre-patch | stop and re-analyze before flashing V1/V2 |

## 5. Out of scope / known unknowns

- What the monitor does with the window pair beyond bounds (linear copy? FF-skip? per-section
  handshake) — C2b constrains it; the monitor side is not in block 0 and may stay opaque.
- `sub_60082352` behavior (index ≥ 7) — Phase A item 2.
- Whether the end-table switch value is used anywhere besides the two window issuers and
  `UserSub_FlashReadErr` — grep pass in Phase A.

## 6. Artifacts when executed

- `patch/emptyprobe_*.json` (repack specs), ladder steps appended to notes/23's table or a
  new notes/34 §7 results table, raw `CG` dumps kept under `notes/data/`.
