# notes/14 — Relabel the picture-mode menu from the safe loader (no OSD flash)

**Goal.** Make the native picture-mode menu show our *profile names* ("Sunset",
"Portrait-soft", …) instead of "Vivid / Natural / …", so the carrier-mode profile
scheme (notes/12 + the SD profile table) reads as a named in-camera picker — WITHOUT
flashing the OSD component. Done by hooking a main-block string getter, same safety
class as the COLOR plugin.

## The getter — FOUND and CONFIRMED: `0x60c012cb`

The E-M5 II UI string system is object-oriented (no single clean `osd_string_get`
like the E-P7), but the leaf id→pointer accessor is a tiny, hookable function:

```
0x60c012cb: mov   d0,d1        # d0 = string id (in)
0x60c012cc: exthu d1
0x60c012cd: cmp   379,d1
0x60c012d1: bcc   0x60c012dd   # id >= 379 -> return 0
0x60c012d3: exthu d0
0x60c012d4: asl2  d0           # d0 = id*4
0x60c012d5: add   792,a0       # a0 = table_base + 792   (a0 = string table, in)
0x60c012d9: mov   (d0,a0),a0   # a0 = *(table_base + 792 + 4*id)   (wchar*, out)
0x60c012db: bra   0x60c012df
0x60c012dd: mov   0,a0
0x60c012df: retf  [],0         # leaf: no saved regs, no frame -> trivial to replace
```

Signature: `a0 = string_table, d0 = id  ->  a0 = UTF-16LE wchar*` (0 if id>=379).
708 callers. **Confirmed on the label path:** func `0x60c01447` resolves a run of
UI strings through it, and it returns the right text for **310→"Vivid", 311→"Natural",
314→"Portrait", 145→"i-Enhance"** (verified against the English string table).

## Carrier roster — picture-mode label string ids (English = OSD resource 8)

All standard (clean, no-art-effect) picture-mode labels are **low-id**, so the one
getter `0x60c012cb` relabels every one of them — no second high-id getter needed.

| Mode | string id | served by 0x60c012cb (id<379)? | note |
| --- | ---: | --- | --- |
| Custom | 95 | yes | user's own custom slot (repurposing removes it) |
| e-Portrait | 114 | yes | skin-smoothing portrait |
| i-Enhance | 145 | yes | |
| Monotone | 176 | yes | **monochrome** — odd as a colour carrier; keep for a mono profile |
| Muted | 183 | yes | most expendable colour look |
| Portrait | 242 (also 314) | yes | |
| Vivid | 310 | yes | |
| Natural | 311 | yes | |
| Color Creator | 1270 | **no** (id>=379 -> high-id table) | second hook if ever needed |

**~6 expendable colour carriers** (Muted, Vivid, Natural, i-Enhance, Portrait,
e-Portrait) with zero ART complexity, all covered by this one relabel hook. The 15
ART slots (ART1..ART15) are a second tier — more slots, but each carries effect
job-flags to suppress (notes: ART is not a separate engine; effects are job-flag
bits on the shared develop pipeline), so prefer the standard modes first.

So all standard carriers are served by this one getter. Only Color Creator (1270)
and the duplicate high-id copies use the full 2699-string table via a *different*
accessor; relabeling those would need a second hook. v1 uses the low-id carriers,
which cover every standard picture mode.

## Relabel-hook design (second resident hook, from buffer B)

Alongside the COLOR selector hook, the plugin installs a hook at `0x60c012cb`:

1. Store custom names as UTF-16LE in B (e.g. `"Sunset\0"`, `"Kodachrome\0"`, …), one
   per repurposed carrier id, plus an id→offset map.
2. `init` writes `jmp (d32,pc)` at `0xa0c012cb` (uncached) to `Bc + relabel_stub`
   (same install mechanics as the color hook; the whole 23-byte leaf is replicated,
   so no resume-point bookkeeping).
3. `relabel_stub`: if `d0` is a mapped carrier id -> `a0 = Bc + custom_name_off`,
   `retf`. Else replicate the original (`if (id&0xffff) >= 379: a0 = 0; else
   a0 = *(a0+792+4*(id&0xffff))`), `retf`. Non-target ids pass through unchanged.

Because the getter is universal, a relabeled mode name changes **everywhere** it
shows (menu, Super Control Panel, info, playback) — consistent, and exactly right
when the mode *is* the profile.

## Safety / envelope

Main-block code hook + data in B. **No OSD component flash**, no settings write —
same fail-safe SD-loader envelope as the verified COLOR plugin (notes/10, notes/12).
It is a second hook; install-safety emulation (emulate/) extends to cover it:
assert the jmp bytes, and that `relabel_stub` returns custom pointers for carrier ids
and replicates the original for a sample of non-target ids (incl. the id>=379 branch).

## Combined result (the feature)

SD profile table (notes/12 + profiles-from-SD) bound to carrier picture modes, those
modes **relabeled to the profile names** via this hook = a named, in-camera profile
picker through the native menu, entirely inside the safe loader. No editor, no OSD
flash, no brick-tier exposure.

## Next steps
1. Pin ids for any further carriers we want (Muted/Monotone/e-Portrait) and whether
   they are <379 (this getter) or need the high-id accessor (find it the same way).
2. Build `relabel_stub` + init install into the plugin; extend the install-safety
   harness. 3. Decide the carrier set + profile names with the owner.

**DONE in v1 (notes/15):** step 2 is built — `relabel_stub` + the `0x60c012cb` hook
ship in `plugin/color_plugin.s`, driven by the SD profile pack, verified `27/27` in
`emulate/color_install_test.py`. The relabel maps each profile's `label_id` to its
custom name and replicates the stock getter for every other id (incl. the `id>=379`
→ 0 bound). All low-id carriers in the roster above are covered by this one hook.
