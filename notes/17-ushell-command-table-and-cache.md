# notes/17 — U_SHELL command table + I-cache findings (E-M5 II 4.1)

Reference data for the on-device test plan (notes/16). Resolves Stage 2's "map the
shell" and investigates the Stage-4 I-cache concern. Analysis only; nothing run on
a camera.

## The shell

- Banner: **`USF debugging shell Version 1.10`** at `0x6011d698`.
- Markers: `U_SHELL` (`0x60042b55`, `0x60097fe0`), `u_shell` (`0x601b73cf`),
  `api_shell.c` (`0x603d99ec`), `OlyHfwShellCommand.cpp` (`0x609901d2`).
- Enabled (per the E-M5 III 1.7 precedent) by a `CP??????.CSV` setting `F971=1` —
  **unverified on this body; that is notes/16 Stage 1, the gate.**

## Top-level command table — `0x601b6368`

Array of 8-byte records `{char *name, void (*handler)(...)}`. The handler takes
`a0 = arg/context`, `d0 = arg` (see `buff` below). Full roster as decoded:

| name | handler | name | handler | name | handler |
| --- | --- | --- | --- | --- | --- |
| shell | `0x60b6c6be` | dbg | `0x6021906e` | sync | `0x6048dd38` |
| echo | `0x60196d0a` | ui | `0x60186353` | usr | `0x60194fa6` |
| help | `0x60196d43` | mec | `0x6013623d` | damage | `0x60218dc2` |
| lens | `0x60154d00` | fcs | `0x6041f9e5` | spc | `0x60b0b80f` |
| aud | `0x60b15d59` | dbgall | `0x60194d58` | **mcon** | `0x602a54b8` |
| cam | `0x6024d5ec` | sdet | `0x605aa7f2` | wifi | `0x60ad0d11` |
| bas | `0x60aabf6a` | osd | `0x60aadce6` | qr | `0x60ad082d` |
| pwr | `0x60077aca` | mdet | `0x604ead7c` | olis | `0x604ff732` |
| bc | `0x6017d056` | face | `0x60526ed7` | mvr | `0x60539eae` |
| take | `0x60222627` | play | `0x60b2f6e5` | pos | `0x60ace1d1` |
| stbd | `0x602b39be` | mddyna | `0x60b80d5e` | avm | `0x60486d35` |
| per | `0x60082ce2` | disp | `0x602f522e` | | |
| tm | `0x60095017` | tpc | `0x60aed7a3` | | |
| res | `0x602a22b9` | **sdk** | `0x606c687f` | | |
| app | `0x602c98b8` | efct | `0x60b4237b` | | |
| usb | `0x60b10e62` | **buff** | `0x6053078f` | | |
| **prm** | `0x600755dd` | api | `0x602c990b` | | |
| **flash** | `0x600740bb` | c3d | `0x60b0656f` | | |
| rec | `0x60515bdc` | | | | |
| **file** | `0x60588bc5` | | | | |
| sc | `0x60176b14` | | | | |
| exp | `0x605addfe` | | | | |

(The table continues past `avm`; the ~45 entries above cover every command named in
our prior notes. `isp` from the earlier summary is not a top-level command — it is a
subcommand of one of these groups.)

### Most useful for the test plan
- **`buff`** `0x6053078f` — a **subcommand group**: it dispatches `d2`-indexed over
  a sub-table at **`0x606126a0`** (8-byte entries, up to 15), calling
  `*(subtable + 8*idx + 4)` with `a0 = ctx`. This is the likely home of buffer/memory
  **read/dump** — read its subcommand names from `0x606126a0` on-device (or dump that
  table the same way this file dumped the top-level one) and use it for Stage-2/3
  memory verification.
- **`prm`** `0x600755dd` — parameter get/set (the `F971`-style params; useful to read
  state, and relevant to how the shell itself is enabled).
- **`sdk`** `0x606c687f` — `sdk macro rec/play`, replays `0x02xxxxxx` key events; use
  it to script menu navigation in Stage 3 (per-slot carrier dump) and Stage 4
  (open the picture-mode menu to see the relabel).
- **`file`** `0x60588bc5` — card file I/O.

### Do NOT run
- **`flash`** `0x600740bb` — flash-ROM operations. Not known read-only; writing flash
  is the brick path. Never invoke during Stages 1–4. (The FlashROM device strings at
  `0x600a10cd`+ confirm this group touches the real flash part.)

Each group has its own subcommand table (like `buff`'s at `0x606126a0`); dump a
group's table the same way before using it, so every invocation is understood.

## I-cache invalidation — **open question** (matters only for post-boot injection)

**Why it matters (notes/16 Stage 4).** Writing the hook `jmp` bytes into code at
`0x604df2b6` / `0x60c012cb` updates DRAM (we write via the uncached alias), but if
those lines are already in the **I-cache**, the CPU keeps executing the stale
instructions until the line is invalidated.

**When it does NOT matter.** At **boot-time loader install** (the eventual flashed
path), the selector and the string getter have not executed yet, so they are not yet
cached; their first execution refills from DRAM, which already holds our `jmp`. So
the flashed loader sidesteps this entirely. The problem is specific to **post-boot
shell injection** (Stages 4), where those sites have already run (menu opened, shots
taken) and are cached.

**What the disasm shows.** No clean handle was found:
- No memory-mapped cache-control register access (no refs to the MN103E-style CHCTR
  window `0xc0000070..0xc0000090`; the `0xc0001000` purge window is unused).
- No cache-named routine or `Cache/CHCTR/Invalidate` symbol (only a filesystem
  "dospath cache" string and a `noncache` mode string, unrelated to the CPU cache).
- No decoded cache/sync mnemonic. AM33-2 extended ops that binutils cannot decode
  show as `udf00` (11045×) / `udf01` (2113×); a cache instruction could be hiding
  there but that is not tractable to pin by inspection.

This is consistent with firmware that **reboots after a flash update** instead of
invalidating the I-cache at runtime — i.e. it may have no runtime I-cache-invalidate
routine at all.

**How to resolve (next, in order of cheapness):**
1. **Empirical, on-device, reversible.** In Stage 4, install a hook via the shell and
   just test it. If the relabel/color change appears, I-cache staleness is not a
   problem in practice (small/quickly-evicted cache) and nothing more is needed. If
   the stale behavior persists, it is real. Stage 4 is power-cycle-reversible, so this
   costs nothing but a reboot.
2. If stale: trace the **`flash`/updater** post-write path and the boot code for the
   cache-enable/invalidate sequence (that is where any cache op lives), and reproduce
   just the invalidate for our two lines; or drive it from the shell.
3. If no routine exists: force eviction (execute enough aliasing code to push the two
   lines out) or accept boot-time install only (flash the loader, Stage 5) for the
   real feature, using shell injection only for the parts that tolerate it.

## Cross-reference
- Test plan + stages: notes/16.
- The two hook sites and their stock bytes: notes/12, notes/14.
