# 34 — Empty-space load test plan (start/end window codes → gap RAM)

Date: 2026-12-10 · Status: **C1 flashed and read back; route closed (§11–12); C2 parked (§10); final review §13** · Follows notes/33 (sector-code trace)

> **Outcome (2026-12-10): the empty-space route is closed.** Flash test C1 (L6i1 + markers, §11): the
> control marker in a section tail loaded; all seven markers in gaps, the sec7/8 slot and the tail did
> not, although the updater writes the whole container to flash, gaps included (mode-0 emulator trace,
> §12). The boot copy follows per-section limits held outside block 0, and nothing in block 0 (no copy
> loop, no length table, §12) controls them, so em10-fw's `load-padding` has no counterpart here. The
> 0xFF runs in the boot-loaded head are addressed by the firmware (in use, §12). C2a–C2c are parked
> (§10: a boot-critical change with brick risk and, after C1, no plausible gain). Final review (§13):
> what C1 proved vs. what it only parked — H2 is parked-not-disproven but mechanistically near-dead —
> is recorded there; the verdict is unchanged. **Next steps:** more
> code space comes from `PLUGIN.BIN` (notes/31). The camera runs **L6i1-V0** (L6i1 + inert markers)
> until the next feature flash. C3 (and the §9 `gap_check.py` follow-up) no longer applies.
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
4. om-emu: image maps + install-safety suite green on V0–V3 (**67/67, DONE — §8**).
   **Limitation:** the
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

---

## Phase A emulator results (2026-12-10, `cc_profiles/verify_bootloader.mjs`, 107/107 PASS)

The real bootloader code paths were driven on the om-emu MN1030 core against the decoded
block-0 image (K_ROM), with only four kernel children stubbed (wait `0x60069138`,
`0x6006da6c`, and the teardown trio `0x60092ce3`/`0x60081dbf`/`0x6008235a` — masks/frames
exactly as the call sites encode them). Everything else runs as real image code:
end-switch `0x600420ad`, alias normalizer `0x60080917`, prep `0x6008233a`, driver
`0x60081e59`, teardown chain `0x60082352 -> 0x60081d80`.

Proven:

1. **Static patch surface (items 1-2):** end8 immediate = `0x61136000` at payload
   `0x210E9`; `0x61136000` occurs exactly 3x (`e7.w0`, `e7.w2`, the immediate); all 8
   marker locations are 0xFF (32 B each) in the stock image.
2. **Protocol shape per index:** ARM arms `{58: e0.w2, 5c: end8}`; each STEP idx writes
   `{58: e[idx].w2, 5c: end8}`, trigger `0x99700004 = 8`, ctrl bits 16/17 of
   `0x99700010`, load bit `1<<idx` into `0xA1C18AF8`, counter `0xA1C18AF0` cleared.
   Wait is hit once per stage; sec-post (`0x6006da6c`) hit for idx<=5 only.
3. **Teardown (idx>=7):** `0x60082352 -> 0x60081d80` clears `0x99700000/04/10/14/18/1c`
   and leaves `58/5c` untouched (observed).
4. **Busy guard:** `0xA1C18AF9 != 0` -> STEP returns in 5 steps, zero mailbox/word writes.
5. **Writer-side H2 (the point of the exercise):** byte-patching the end8 immediate
   (v1) changes ONLY `0x9970005c` in everything that reaches the window registers;
   patching descriptor e3.w2 (v2, payload `0x5D30`) changes ONLY idx3's `0x99700058`.
   The patched image bytes are the only change — the driver never recomputes them.
6. **Corrections:** the arm value to `0x99700058` is **e0.w2 = `0x60130000`** (sec-1
   RAM start), not `0x4040f000` (sec-1 flash start = e0.w1, never read on this path) —
   notes/33 corrected. The descriptor's third word equals word 0 in **all 8** entries
   (was "7/8"). `udfu01 12,d2` at `0x6004217B` = `d2 *= 12` (op 0xF9 nn=1/tt=1, signed
   byte immediate) — the descriptor-scaling wildcard from notes/33 is resolved.
   No cmd 1/2/4 issuer exists in block 0 (those mailbox windows are monitor-side).

Phase A items 1–4 are DONE (§7 build, §8 install safety); the ladder images
were subsequently **rebuilt on L6i1** (§9) — flash the §9 set, not the
stock-based §7 one; item 5 — the camera ladder — is the only remaining step
(hardware).

## 7. Phase A item 3 — DONE (2026-12-10)

`encode/build_variants.py` builds V0–V3 from `firmware/OLY_E_118_4100_0000_0000.BIN`
(block-0 payload verified == `00_0100_40300020.decoded.bin`), runs `repack.py`
(--block 0, main+full), and span-verifies each patched payload. Pre-patch asserts all
pass: P1 anchor `0x210E9 == 00 60 13 61`, 3× end8 imm, P2 anchor `e3.w2 == 0x606C6000`,
all 8 marker slots 0xFF. Markers: tag `GPM`+('0'+i)+`0000`, ramp `(0xC0+i+j)&0xFF`.

Span verification (changed regions must equal exactly {markers} ∪ {P1} [∪ {P2}]):

| Variant | recipe | regions | changed | verdict |
|---------|--------|---------|---------|---------|
| V0 | markers only (C1) | 8 | 256 B | PASS |
| V1 | P1 only (C2a) | 1 | 2 B (0x210EA–EC) | PASS |
| V2 | P1 + markers (C2b) | 9 | 258 B | PASS |
| V3 | V2 + P2 `e3.w2 +0x1000` (C2c) | 10 | 259 B | PASS |

P1 shifts only 2 bytes (60→80, 13→14); P2 shifts 1 byte (60→70) — consistent with the
endian-immediate analysis. Outputs in `build/empty-space-STOCK-do-not-flash/`
(renamed 2026-12-10 from `build/empty-space/`; git-ignored): patched payloads,
`-main.BIN` / `-full.BIN` updates, per-variant repack logs, `REPORT.md`.

**V3 is a CONDITIONAL probe**: it moves section 4's copy destination +0x1000, which
overwrites the first 4 KiB of section 5's RAM window. Do not flash without explicit
risk approval; relevant only if C2b is negative-but-H2-plausible.

## 8. Phase A item 4 — DONE (2026-12-10): install-safety suite, 67/67 PASS

`encode/verify_variants.py` runs two layers over Vbase (stock block-0 repack,
accepted-as-baseline), V0–V3, plus two negative controls on V2:

1. **Structural** (repack.py, no emulator): OE parse, single block 0, kind
   `0x0100`, address `0x40300000` (usr partition only — bootloader/calibration/
   settings/OSD never touched, notes/20 §2), body ID `0x1180`, additive
   `sum32 == 0` over the **unscrambled view**, round-trip identical, payload
   slot @32 `== encode(patched file)`.
2. **Real-ISA om-emu**: the camera's own validator `sub_60b5eea6` dry-check
   mode 2 (via `cc_profiles/verify_updater.mjs`, extended with an optional
   expect-payload arg) ACCEPTS every variant: `ret 0x0000`, no fault, ~132.2M
   steps, logs `DeSecramble` → `USR Gets`, and the **in-place unscrambled
   buffer payload matches the built patched file bit-for-bit**.

Negative controls: 1-bit payload flip → **`0x3211`** (checksum reject); header
byte flip → **`0x3202`** (header/trailer reject) — both refused before any
flash write, proving the checksums genuinely cover the patched bytes.

Format finding: the OE container stores the block payload **scrambled**
(`repack.encode` = DECODE_ORDER byte permutation + INVERT substitution); the
validator's DeSecramble converts in place, and `sum32` covers header +
unscrambled payload + trailer. First-run failures were two wrong assumptions
here (raw-slot identity, raw sum32) — corrected, not waived.

Report: `build/empty-space-STOCK-do-not-flash/REPORT-item4.md`. With §7+§8 green, Phase A is
complete; the load question (H1/H2 behavior on real silicon) is answered only
by the C0–C2c camera ladder (item 5).

## 9. L6i1-based rebuild of the ladder images (2026-12-10, supersedes §7 for flashing)

**Why:** the §7 set was built from **stock** — flashing it would roll back the
running L6i1 build (looks, screenshots, distance bar) and stack the marker/end8
changes on top of that rollback. Review (other agent): each ladder flash must
differ from the firmware already running by exactly one change — so V0–V3 were
rebuilt **on top of L6i1** (`cc_profiles/build/hud_dof/hud_dof_L6h.bin`).

**L6i1 regeneration (its `build/` artifacts had been removed in scratch
cleanup):** rebuilt from committed sources through the full chain —
`cc_stub.s` assemble → `build_and_patch.py` (groups `core,tone,ui,pool,nrreq,
jobwl,comb,autopool,fwver,pbname`) → `make_shot_ram_test.py` →
`build_hud_dof.py` — and verified byte-for-byte against all three SHA pins:
`L6G_SHA` e2e38107…, shot pin 21608f0d…, L6i1 pin 9d662312…. The pinned
references were restored to `cc_profiles/build/ram_tested/` (git-ignored) so
`flash_ladder.py` runs again.

**Collision found and fixed:** L6i1's gated pool hook (hook 18 v2, claim
`0x6068F790..0x6068F800`) writes 32 B at payload `0x66E770..0x66E78F` —
covering the first 16 B of the M0 slot (`0x66E780`). **M0 moves to payload
`0x66E790` (RAM `0x6068F7B0`)**: ≥368 B contiguous 0xFF there, same sec3-tail
run (keeps the ctrl "must load" property), inside the hook's reserved claim.
The other 7 marker slots and the P1/P2 anchors are untouched in L6i1
(verified 0xFF / exact-match at build time).

**New artifacts — `build/empty-space-l6i1/` (git-ignored):**
`L6i1-base-*` (unmodified L6i1 repack) and `L6i1-V{0..3}-*`. Both suites green:
span verification PASS (8/1/9/10 regions, 256/2/258/259 B — same signature as
§7), install-safety **67/67** (structural + real `sub_60b5eea6` dry-check on
om-emu + 0x3211/0x3202 negative controls). C-step mapping unchanged:
C1=`L6i1-V0`, C2a=`L6i1-V1`, C2b=`L6i1-V2`, C2c=`L6i1-V3` (conditional, do not
flash without risk approval). The stock-based §7 set remains in
`build/empty-space-STOCK-do-not-flash/` for reference only — **do not flash it
on a camera running L6i1** (the directory rename + `DO-NOT-FLASH.txt` inside
it are the guard; `build/empty-space-l6i1/FLASH-THIS-SET.txt` marks the set
to actually use).

**Scripts generalized:** `build_variants.py --base/--image/--prefix/--m0`,
`verify_variants.py --prefix/--baseline`.

**C3 follow-up (before putting code in whatever region C2b shows loads):** run
`gap_check.py` (kept uncommitted on the reviewing agent's side) aimed at that
one region — before/after-use check that nothing at runtime writes into it.

**Independent cross-check (2026-12-10, second checkout).** The L6i1 set was rebuilt from
`cc_profiles/build/hud_dof/hud_dof_L6h.bin` (= the L6i1 pin `9d662312…`) with
`python -I encode/build_variants.py --base cc_profiles/build/hud_dof/hud_dof_L6h.bin --image
firmware/OLY_E_118_4100_0000_0000.BIN --prefix L6i1- --m0 0x66E790 --out build/empty-space-l6i1`
(`--m0` must be given: the default is still the old, colliding `0x66E780`; `--image` too, since a
non-stock base matches no official container). Checks:

- the four patched payloads equal a second construction written from this note's spec (not from
  `build_variants.py`): markers M0 (at `0x66E790`)–M7, P1, P2;
- each `-main.BIN` from `repack.py` equals `flash_ladder.container_for()` of the same payload (the
  encoder that produced the flashed L6i1 file), and the unmodified base gives exactly that flashed
  file (`b99806f7af2ab290…`);
- the M0 collision is real: L6i1's pool-gate hook occupies `0x6068F790–0x6068F7AE`, and
  `0x6068F7B0` starts a 0xFF run in the loaded sec3 tail;
- `verify_variants.py --prefix L6i1- --baseline cc_profiles/build/hud_dof/hud_dof_L6h.bin`: 67/67.

Main-only update files (`DCOLYMP/E1184100.BIN` when flashed), SHA-256:

| step | file | SHA-256 |
|---|---|---|
| C1 | `L6i1-V0-main.BIN` | `a68fc5b4c3030a93b1765f07ae273b21518bc2da6600b192ea80bc93ab379f34` |
| C2a | `L6i1-V1-main.BIN` | `f031cae650c5d0a3379ac75c46a6d96681d5424b90ab522475ca95f612f54f8d` |
| C2b | `L6i1-V2-main.BIN` | `8af6e62114664b670fef0d4c07b9fc36a1483e8ab358dcd4f7dc2b2dd7f7025c` |
| C2c | `L6i1-V3-main.BIN` (conditional) | `56e834aaaa356fa4b3ef9215dd2f1a955f952533df0e6df0181c71071b3985b0` |

## 10. Recovery caveat for C2a / C2b / C2c (2026-12-10)

The ladder rails above count on the "L2-proven restore" (flash stock or the previous step from
`DCOLYMP`). That restore only exists **if the main firmware boots**: the SD update is a µITRON task
inside block 0 (task 95, `sub_60b5e53d`, in load 5; notes/09), not a bootloader feature, and no
bootloader-level recovery is established (notes/09, "Bootloader recovery"). L2 and the L6 recovery
both ran on cameras whose main firmware still came up.

- **C1 (markers only)** changes no boot data: the same class of flash as L1b, which booted. Safe on
  the usual rails.
- **C2a/C2b (`end(8)`)** change the bound of the boot copy window for **every** section load. If the
  window consumer (outside block 0) rejected or misused a larger end, section loading could fail and
  take the updater with it: **potentially unrecoverable by SD card**. In its favour: L1b shows the
  stock window `[sec start, 0x61136000)` already spans the gaps without their being copied, so the
  consumer applies its own per-section limits and a larger `end(8)` may change nothing. **C2c**
  (descriptor move) carries the same risk plus overwriting section 5's first 4 KiB.
- **Decision rule:** C2a is a separate go/no-go after C1, with the residual risk stated and accepted by
  the owner; look for any reader or sanity check of the window end first. A RAM test cannot reduce this
  risk: `end(8)` is read only while sections load at boot (afterwards only by the flash-read-error
  retry path), and markers memloaded into RAM prove nothing about what boot copies.

C1 readback: `python -I cc_profiles/marker_check.py` (one U_SHELL session, dumps the 32 B at each of
M0–M7 to the card as `U1`–`U8`), then `python -I cc_profiles/marker_check.py --read <card or copy>`.
Expected for C1: M0 present (the loaded control), M1–M7 absent (H0); any of M1–M7 present → stop
(decision matrix, §4).

## 11. C1 result (2026-12-10): H0 reconfirmed with the full probe set

Flashed `L6i1-V0-main.BIN` (`a68fc5b4…`, L6i1 + markers M0–M7) over L6i1: normal boot (Body 4.1
CC, distance bar, photo). Readback (`marker_check.py`, one U_SHELL session, `firmware/c1_20261210/`):

| M | region | readback |
|---|---|---|
| M0 | sec3 tail `0x6068F7B0` (control) | **present**, all 32 B correct |
| M1 | gap 2 `0x603F9800` | absent, 32 × 0xFF |
| M2 | gap 4 `0x60A60800` | absent, 32 × 0xFF |
| M3 | gap 5 `0x61023800` | absent, 32 × 0xFF |
| M4 | gap 6 `0x61124000` | absent, 32 × 0xFF |
| M5 | sec7/8 slot `0x61132000` | absent, 32 × 0xFF |
| M6 | tail start `0x61136000` | absent, 32 × 0xFF |
| M7 | tail +24 KiB `0x6113C000` | absent, 32 × 0xFF |

So the flash → repack → boot → readback pipeline works (M0), and with the stock window
`[section start, 0x61136000)` nothing outside the sections loads: not the gaps, not the sec7/8 slot,
not even M4–M6, which lie inside the window. The window consumer applies its own per-section limits
(H0 / H3-flavoured); H1 (contiguous window copy) is ruled out on all probed regions. The absent
locations read clean 0xFF here (L1b's 1 KiB showed a few decayed bits).

The camera now runs L6i1-V0 (L6i1 + inert markers). C2a/C2b remain a separate go/no-go under §10.

## 12. Conclusion: no load-padding equivalent; head-region 0xFF is in use (2026-12-10)

**load-padding (em10-fw) does not transfer.** On the E-M10, block 0's `c_start` copies the sections in
software from a table with an end field, so extending that field loads the padding. On the E-M5 II:

- the boot steps only write `{section start, end(8)}` to the copy hardware (emulator, §Phase A);
  no copy loop exists in block 0;
- C1 (§11): data inside that window but outside the sections does not load, so the written end does
  not bound the copy;
- an image-wide search for every section's RAM end, size and flash end (as 32-bit values at any byte
  offset) finds the RAM ends only as the `sub_600420ad` immediates (used by the boot steps for
  `end(8)` only, and by the flash-read-error retry path), and no size or flash-end table at all
  (three size matches are unaligned bytes inside unrelated code). The per-section limits therefore
  live with the copy hardware / bootloader, outside the update file.
- **The gaps are written to flash** (settled 2026-12-10, `cc_profiles/verify_updater_write.mjs`, no
  camera): the update task's `TYPE_FIRMUP_USR` state (`0x60b5ea78`) runs the validator in **mode 0**
  (the harness's mode 2 is the dry check); run that way on `L6i1-V0-main.BIN`, it reaches
  `[firmup]TYPE_FIRMUP_WRITE_USR` and issues one write request `0x60b5fa98(source = container start,
  flash 0x80300000, length 21,364,736 = 32-B header + block + 32-B trailer)`; the bytes it would write
  from offset 32 equal the C1 payload exactly. So the C1 markers were in flash (M4 at logical
  `0x41403000`, M5 `0x41411000` = sec7's flash start, M6 `0x41415000` = sec8's) and **boot did not copy
  them**: C1 reading (a). Residue: the request was not run into the NAND layer (`0x6011dad3`), a generic
  block writer shared by every component.
- Side fact for later: gap flash holds whatever an update file puts there, but it never reaches RAM
  and is not CPU-addressable (NAND behind a logical-to-physical map, notes/11), so it cannot serve as
  readable data storage either.

**Head-region 0xFF runs are not free.** The head (`0x60021020–0x60130000`) is loaded by the boot stage
and has six 0xFF runs ≥ 4 KiB (≈ 155 KB: `0x60027ac1`, `0x6005b8c0` (fenykl's 18,240 B), `0x60060010`,
`0x6011de35`, `0x60120010`, `0x6012806a`). A scan of the stock image finds hundreds of values pointing
into them, many 4-aligned, including exact boundaries (`0x60120000` from `0x60054d58`, `0x6002f020`
from `0x60021134`, `0x60130000` from the section table). They are addressed by the firmware (runtime
buffers / tables whose flash image happens to be 0xFF); code placed there would be overwritten or
misread. Not pursued.

**Status:** C2a–C2c parked (§10: risk without a plausible gain after C1). The empty-space route is
closed; more code space comes from `PLUGIN.BIN` (notes/31). The camera runs L6i1-V0 (L6i1 + inert
markers); the next feature flash returns it to the normal line.

## 13. Final review (2026-12-10): what C1 proved, what it only parked, and why the route stays closed

Re-reading §11–12 against §0 to separate *proven* from *presumed*, so the closure is airtight in the
record rather than one caveat short.

**Proven by C1 (tight):**

- **H1 dead.** M4–M6 sat *inside* the stock window `[0x4040f000, 0x61136000)` and did not load, so the
  window regs `{0x99700058, 0x9970005c}` do not drive a contiguous flash→RAM copy.
- **The mailbox end (`0x9970005c`) is not a copy bound.** Extending a field that provably does not bound
  the copy cannot load anything new — this is what parks C2a/C2b, and the reasoning is sound.

**Not formally refuted by C1 — the one honest gap:**

- **H2** ("per-section copy is driven by block-0's descriptor/end tables; patching an entry changes what
  loads") predicts C1's exact result too: the stock tables say sections end at section boundaries, so
  gaps wouldn't load *even under H2*. C1 ran with stock tables, so it cannot separate H2 from H3. The
  decisive test was C2b/C2c; they are **parked, not disproven** (§10 risk: a mis-consumed `end(8)` could
  break section loading, and SD restore needs main firmware to boot — no bootloader recovery is
  established).

**Why H2 is nevertheless mechanistically near-dead (three independent arguments):**

1. **No size/end data table exists.** §12's image-wide 32-bit search found the RAM ends only as code
   immediates in `sub_600420ad` and *no* size or flash-end table at all. A controller outside block 0
   cannot derive copy **sizes** from data that is not in the image; the descriptor carries starts only.
   For H2 to hold the controller would need a size source that §12 could not find anywhere.
2. **Fixed 7-section world.** The controller orchestrates the index sequence itself (`OlyEvWtCpu` hands
   the index to the CPU), the boot code tears down at index ≥ 7 (`sub_60082352` clears the mailbox), and
   the load bits freeze at `0x7f`. "Give sec 7 a real span" has no consumer — the CPU-side loop would not
   even request it, and V3's descriptor move (§7) only relocates a destination, it does not extend reach.
3. **The copier and its map live in the bootloader partition**, which update files never touch (notes/20
   §2 — usr partition only), and there is no bootloader dump in the repo. So there is no zero-risk static
   path to settle H2/H3 either; only the parked on-camera C2b/C2c could, at §10 risk.

**The reframe that dissolves the frustration.** The empty space (~4.4 MB: ~1.07 MB between sections +
~3.3 MB tail) is real flash that gets written and is then **inert forever** — NAND behind the L2P map
means it is not CPU-addressable, not executable, and not even readable at runtime (§12 killed the
inert-data-storage bonus too). Its only possible consumer was the boot copier, and that copier's map is
outside our reach. The plugin route (notes/35) loads its own code from the card at runtime and needs none
of it — the empty space was never the plugin's bottleneck.

**Verdict.** Route stays closed. C2b remains the single untested stone; staying parked is correct, since
the upside even on a positive (≤ 72 KiB into the tail) does not justify the unrecoverable-boot risk. No
further empty-space work; code space comes from `PLUGIN.BIN`.
