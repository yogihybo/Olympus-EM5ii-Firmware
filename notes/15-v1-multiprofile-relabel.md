# notes/15 — v1: multi-profile COLOR + menu relabel, from an SD-editable pack

**Goal (option A).** Ship several named COLOR profiles the owner selects from the
native picture-mode menu, with the profile data living in an **SD-editable pack**
so profiles can be added/tuned **without reassembling the firmware** ("no host
build"). Built entirely inside the verified fail-safe SD-loader envelope (notes/10,
notes/12) — two main-block code hooks + data in buffer B, **no OSD flash, no
settings write**. Verified in emulation (`27/27`), **not** flashed.

This is the "build now on what's verified" path the owner chose: Custom as the
lead profile (the only picture-mode slot that costs no stock look) plus a couple of
expendable stock modes (e.g. Muted) as further named profiles. Each profile
hijacks one picture-mode slot.

## What v1 adds over the single-profile plugin (notes/12)

| | notes/12 (v0) | v1 (this) |
| --- | --- | --- |
| profiles | one, baked `CARRIER_MODE` + `sat` | many, in an appended pack |
| select by | one picture mode | one picture mode **per profile** |
| menu name | stock label ("Custom"…) | **profile name** ("Sunset"…) |
| change a look | rebuild `.s` (`--defsym`, `look.json`) | edit `profiles.json`, re-pack |
| resident hooks | 1 (selector `0x604df2b6`) | 2 (+ string getter `0x60c012cb`) |

## The two hooks (both main-block, both from buffer B)

1. **Selector hook — `0x604df2b6` → `color_stub`.** Same install mechanics and
   stock-replay as v0. Instead of a single `cmp CARRIER_MODE,d1`, `color_stub`
   **walks the profile pack** matching the picture-mode word (request bytes 8..10)
   against each record's `carrier`. On a hit it calls the PEN-F builder with that
   record's saturation block (`a1 = &rec.sat`); on no hit it replays the two
   displaced instructions and resumes stock at `RESUME_STOCK`.
2. **String-getter hook — `0x60c012cb` → `relabel_stub`** (the getter found in
   notes/14: `a0 = *(table + 792 + 4*id)`, bound `id<379`, leaf `retf [],0`).
   `relabel_stub` faithfully **reimplements** the getter (we overwrite its entry,
   so there is no resume point) and overrides **only** the mapped `label_id`s,
   returning `&rec.name` (custom UTF-16LE) for those. Every other id returns the
   exact stock pointer; `id>=379` still returns 0. Because the getter is universal,
   a relabeled mode name changes everywhere it shows (menu, SCP, info, playback).

`init` additionally patches **two** pack-base immediates (`Bc + pack`), one per
stub, so both walk the pack at its runtime cached address. Everything in the pack
is position-independent (fixed-stride records, no absolute pointers), so the pack
itself needs no relocation.

## The profile pack (`plugin/profile_pack.py`, appended by `pack_color.py`)

`PLUGIN.BIN = [32B loader header][plugin code][PEN-F builder/gain][profile pack]`.
The pack is appended at the `pack` symbol (end of code); the single existing
loader file-read delivers it into B with everything else. Layout (LE, offsets from
the pack base):

```
+0  magic "PCPK"      +4 ver=1  +5 rsv  +6 n_prof(u16)   +8 records[n_prof]
record (64 B): +0 carrier(u32)  +4 label_id(u16)  +6 flags(u16)
               +8 sat(16: 12 signed -5..5 + pad)  +24 name(40: UTF-16LE, NUL-term)
```

`carrier` = the picture-mode value the selector matches; `label_id` = the UI string
id the relabel matches (known ids in notes/14). Edit `plugin/profiles.json`, run
`plugin/color_build.sh` (or just `pack_color.py`) → new `COLOR_PLUGIN.BIN`. **The
plugin machine code is not reassembled.** The PEN-F builder bytes are still injected
locally from the owner's PEN-F and never committed; the pack (names + saturation,
the owner's own choices) is ordinary committed data.

## v1 profiles (`plugin/profiles.json`)

| name | slot (label id) | carrier | note |
| --- | --- | ---: | --- |
| Sunset | Custom (95) | 11 | lead profile — Custom costs no stock look |
| Faded | Muted (183) | 7 | mildest stock look to give up |

The **`carrier` values are unverified placeholders.** The selector matches the
request's picture-mode word; the real per-slot value must be pinned on hardware
(select the slot, shoot, read the request word via the `U_SHELL` buff/isp dump —
notes/11). **A wrong `carrier` is cosmetic-only**: the look simply never triggers;
it cannot brick. `label_id`s are known and verified against the English string
table (notes/14). Add profiles by appending rows (Muted/e-Portrait/i-Enhance/… all
low-id, covered by the one relabel hook).

## Install-safety (emulation) — `emulate/color_install_test.py`, `27/27`

Runs `init` against the real image + real `COLOR_PLUGIN.BIN`, re-decodes from
patched memory, then asserts: both hooks' bytes (`jmp` + nop pad) and targets;
builder/gain relocation into B; both pack-base immediates = `Bc+pack`; non-carrier
→ `RESUME_STOCK`, no builder; **each** carrier → builder with *its own* sat block;
each mapped id → *its own* name pointer; an unmapped id → stock pointer; `id>=379`
→ 0. Covers the brick-relevant behaviour (hook bytes, relocation, pack dispatch,
getter faithfulness). Does **not** cover COLOR output correctness (needs om-emu).

## Still open (unchanged from notes/12, now per-profile)

1. **Pin the real `carrier` value for each slot on hardware** (cosmetic-safe to get
   wrong; blocks only the look from triggering).
2. **COLOR output correctness** per profile via the image-pipeline model (om-emu).
3. **Hardware proof** — owner step; requires `--i-understand-brick-risk`; never
   performed here.

## Deferred (notes/13)

In-camera editing of a profile (Tier-2 PEN-F-style editor) stays out of scope: it
needs an OSD UI subsystem the E-M5 II lacks and is brick-adjacent (persistence/OSD
delivery). v1 delivers profile **selection** (the owner's actual requirement)
without any of that.
