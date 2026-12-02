# notes/16 — On-device test plan for the multi-profile COLOR plugin (v1)

**Thesis.** The *feature* (COLOR dispatch + menu relabel, notes/15) can be proven
on the real camera **entirely in volatile RAM, with no firmware flash**, by driving
the plugin through the stock `U_SHELL` debug shell (enabled by a plain
`CP??????.CSV`, no patch). A power cycle reverts everything. **Flashing the loader
is a separate, optional, last step** whose only job is to deliver the plugin
automatically at boot — and even that can be skipped in favour of re-injecting via
the shell each session ("no-flash mode").

Nothing in this plan has been performed. Flashing is never done here: it is the
owner's decision, requires `--i-understand-brick-risk`, and a true brick has no
known recovery (notes/09, notes/11).

## Why RAM testing is possible (and safe)

The plugin is independent of the loader. The loader only copies `PLUGIN.BIN` into
buffer **B** and calls `init(d0 = B_uncached, a0 = api_table)`. In RAM testing we
do the same two things by hand through the shell:

1. write the plugin+pack bytes into *any* RAM buffer we own, and
2. call `init` with that buffer's uncached base in `d0`.

`init` then installs the two hooks into live code RAM and patches the pack-base
immediates. All of this lives in DRAM; **cutting power erases it**. We never touch
the firmware image, so there is no persistent state to corrupt.

Buffer-B facts (reuse the verified numbers; notes/10, notes/12):
- B is 16 KiB. Uncached alias `0xA1800000`, cached `0x61800000`
  (`canon(a) = (a & 0x1FFFFFFF) | 0x60000000`).
- `init` writes code/data via the **uncached** alias and computes cached runtime
  addresses (`Bc + off`) for the hooks — exactly what we need when injecting into a
  RAM region whose uncached base we pass as `d0`.

## Prerequisites

- Wi-Fi reachable E-M5 II on fw 4.1; a host with a telnet client on the camera's
  AP network (port 23).
- The official OM/Olympus updater + a known-good `OLY_E_118_4100_0000_0000.BIN`
  staged, in case a *stock* recovery is ever needed (this does not recover a brick;
  it is hygiene).
- The built `plugin/build/COLOR_PLUGIN.BIN` (code + pack) and its `nm` symbol map
  (`color.elf`) — we need `init`, `color_stub`, `relabel_stub`, `pack`,
  `color_packbase_imm`, `relabel_packbase_imm`, `builder`, `gain_ptrs` offsets.

---

## Stage 1 — Bring up the stock shell (non-destructive). **GATE**

**Goal.** Get a live `U_SHELL` prompt with no firmware modification.

**Procedure.**
1. Create the parameter-override CSV that sets `F971 = 1` (Wi-Fi + shell) on the
   card. Exact filename pattern (`CP` + 6 chars + `.CSV`) and column layout to be
   confirmed from the loader/param analysis and the E-M5 III 1.7 reference, which is
   where this is proven.
2. Boot with the card, bring up Wi-Fi, connect to port 23.
3. Run `help` and capture the command list.

**Go/no-go.** The shell is **proven on E-M5 III 1.7 but UNVERIFIED on the E-M5 II /
4.1.** If it does not come up, stop: the non-destructive path does not exist for
this body and the whole approach (including any flash) must be reconsidered. Do not
escalate to flashing to "make it work."

**Reversibility.** Total — remove the CSV / power cycle.

**Record.** The exact CSV that works; the full `help` output.

---

## Stage 2 — Map the shell + verify our addresses (read-only)

**Goal.** Confirm the static analysis the plugin depends on, against live memory.

**Procedure.** Using the shell's memory-read command (name TBD from Stage 1; the
roster includes `prm/flash/file/mcon/buff/isp/ui/sdk`), dump and compare:

| what | address | expect |
| --- | --- | --- |
| selector hook site | `0x604df2b6` | `mov (56,a2),d0` + `btst 0x64202e,d0` (9 B) |
| string getter | `0x60c012cb` | the leaf `a0=*(table+792+4*id)`, `retf [],0` (notes/14) |
| COLOR_TABLE | `0x60620f14` | the per-hue table the builder consumes |

**Go/no-go.** Any mismatch means our offsets are wrong for this exact image —
fix the analysis before injecting anything.

**Reversibility.** Read-only.

**Record.** Hex of each site vs. the disasm.

---

## Stage 3 — Pin the real `carrier` value per slot (read-only)

**Goal.** Replace the placeholder `carrier` values in `profiles.json` with the true
per-picture-mode values (notes/15 flags these as the one real data gap).

**Procedure.**
1. Put a read watch / dump on the request structure the selector reads (the word at
   request bytes 8..10, which `color_stub` reconstructs as
   `byte8<<24 | byte9<<16 | half10`).
2. For each candidate slot (Custom, Muted, e-Portrait, i-Enhance, Vivid, Natural),
   select it in the menu, trigger the develop path, and read that word.
3. If live watching is awkward, use `sdk macro rec/play` to script the mode changes
   and dump between them.

**Go/no-go.** None — this is data collection. A wrong value is cosmetic-only (the
look never triggers; it cannot brick), but this is where we get it right.

**Reversibility.** Read-only.

**Record.** slot → carrier word. Update `plugin/profiles.json`, re-pack (no
reassembly), re-run `emulate/color_install_test.py` (still 27/27 with real values).

---

## Stage 4 — RAM-only live test of the plugin (reversible). **The real proof**

**Goal.** Observe the actual feature on the camera, fully revertible by power-cycle.
Install **one hook at a time**, lowest-consequence first.

**Prep (host/repo side, before touching the camera):**
- Build **relabel-only** and **color-only** variants (init installs just one hook)
  so each can be validated in isolation.
- Settle the **I-cache coherency** method (see Unknowns) — required or the CPU keeps
  executing the *old* cached instructions at the hook sites and the test is
  meaningless.

**Procedure.**
1. Allocate/choose a RAM buffer; note its uncached base `Bt` (pass as `d0`).
2. Shell-write `COLOR_PLUGIN.BIN` (code+pack) into `Bt`.
3. **Relabel first.** Call `init` (relabel-only build). Invalidate I-cache. Open the
   picture-mode menu → does the Custom slot read **"Sunset"**? Does every *other*
   label still read correctly (no corruption; the stub replicates the stock getter
   for unmapped ids)? Worst case is garbled text or a menu hang → power-cycle.
4. **Color second.** Fresh buffer, call `init` (color-only build), invalidate
   I-cache. In a carrier mode: take a shot → does the look apply? In a non-carrier
   mode: is the result bit-identical to stock (the `RESUME_STOCK` replay)? Does
   liveview stay alive? This touches the develop path, so it is the higher-stakes
   hook — but still RAM-only and reverted by power.
5. **Both.** Finally the real `COLOR_PLUGIN.BIN` with both hooks.

**Go/no-go.** A hang, a wrong non-carrier result, or a liveview/boot stall is a
stop-and-fix. Because it is RAM-only, a stall is recovered by power-cycle, not a
brick.

**Reversibility.** Total — power cycle. This is the whole point of doing it here.

**Record.** Per step: menu screenshot, a carrier vs. non-carrier shot, stability
notes.

---

## Stage 5 — Flash the loader (optional, owner-only). **BRICK RISK**

Needed **only** to make the plugin load automatically at boot. The loader is
designed fail-safe (notes/05, notes/08, notes/10) and the install-safety is proven
in emulation, but **flashing is the irreducible brick-risk step** and a brick has no
known recovery. Performed solely at the owner's decision, with
`--i-understand-brick-risk`, only after Stages 1–4 pass. A spare/junk body is the
only thing that de-risks this; without one, weigh whether "no-flash mode" (Stage 4
re-injection each session) is sufficient for personal use.

Image production is bytes-on-disk only and still gated (notes/09).

---

## The two hard unknowns (resolve before trusting Stage 4)

1. **Shell-enable on *this* body (Stage 1 gate).** Proven on E-M5 III 1.7, unproven
   on E-M5 II 4.1. Everything downstream hinges on it.
2. **I-cache coherency.** After writing the `jmp` bytes into already-cached code at
   `0x604df2b6` / `0x60c012cb`, the CPU runs the stale cached instructions until the
   I-cache is invalidated. The real loader runs early enough to avoid this;
   post-boot RAM injection does **not**. Find the firmware's I-cache
   invalidate/sync routine (or a shell cache command) and exercise it right after
   each `init`. (Distinct from the develop-pipeline cache the stub already handles
   via `EXIT_CACHE_TAG` / `EXIT_CLEAR_DIRTY`.)

## Repo-side prep we can do now (no device)

- **DONE — single-hook build variants.** `VARIANT=color|relabel|both|all bash
  plugin/color_build.sh` (the `.ifndef NO_COLOR_HOOK` / `NO_RELABEL_HOOK` guards in
  `init`) produce `COLOR_COLOR.BIN` / `COLOR_RELABEL.BIN` / `COLOR_PLUGIN.BIN`, each
  with its own ELF. `COLOR_VARIANT=color|relabel|both python emulate/color_install_test.py`
  verifies each installs only its hook and **leaves the other site untouched**
  (both 27/27, color 21/21, relabel 13/13). Stage 4 installs the relabel-only build
  first, then color-only, then both.
- **DONE — `U_SHELL` command table mapped** (notes/17): top-level table at
  `0x601b6368` with every command's handler (`buff`/`prm`/`sdk`/`file` useful;
  **`flash` do-not-run**). Each group has its own subcommand table (e.g. `buff`'s at
  `0x606126a0`) to dump before use.
- **INVESTIGATED — I-cache invalidation** (notes/17): no CHCTR/cache routine or
  mnemonic found; AM33-2 appears to reboot-on-flash rather than invalidate at
  runtime. Boot-time loader install sidesteps the staleness; **only post-boot shell
  injection needs it**. Resolve empirically in Stage 4 first (reversible), then trace
  the flash/updater path only if staleness actually bites.
- Draft the Stage-2/3 shell command sequences and the Stage-4 RAM-injection script
  (write bytes → set `d0=Bt` → call `init` → [invalidate I-cache if needed] → observe).

## One-line summary

Prove the feature in RAM through the stock shell (Stages 1–4, all reversible); flash
only if and when the owner wants persistence (Stage 5). The pivot is Stage 1 — no
on-device work past it is worthwhile until the shell is confirmed on this body.
