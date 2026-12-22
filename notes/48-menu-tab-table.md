# 48 — Main-menu tab table (for a new Caduceus tab)

Measured 2026-12-21 from `em5ii_4.1/00_0100_40300020.decoded.bin` (base 0x60021020),
`disasm/em5ii.db`, Ghidra 12.2 decompiles. **No live probe done** (om-emu MCP
unavailable this session). All addresses E118.

## Master descriptor `0x60f6fb4c` (6 tabs)

```c
struct { u16 flags; u16 tab_count;   // 0, 6
         u32 names;      // +4  0x60f6fa5c, 12 B x 6
         u32 bottom;    // +8  0x60f6faec, 12 B x 8 (layout unresolved)
         u32 items;      // +0xc 0x60f6f9b4, 28 B x 6
         u32 help; }     // +0x10 0x60f6faa4, 12 B x 6
```

- Names entries `{u32 sid, u32 aux=0x60f6ec58, u32 flag}`: sids
  737 (Setup), 738 (Shooting), 740 (Playback), 741 (Custom Menu),
  1019 (Accessory Port), 742 (My Menu). Flag alternates 0,1,0,1,0,1
  (not a visibility flag).
- Item descriptors `{u16 tab_id, u16 count, u32 items_a, u32 items_b,
  u32 sub, u32 extra, u32 x6}` (28 B). Tab 4 (Accessory Port):
  count 3, items_a `0x60f6f8c0`, items_b 0, sub/extra 0.
  Tab 3 (Custom Menu): count 15, items_a `0x60f6f8d4`, items_b `0x60f6f938`,
  sub `0x60f6f988`, extra `0x60f6f998`. Tab 5 (My Menu): count 6,
  items_a `0x60f6f8e0`, sub `0x60f6f9a0`.
- Builder `0x60c8d53a` stores the descriptor at object `+0x2228` only when
  `*(short*)(param_2+1) == *(short*)0x60f6fb4c` (type 0). All renderers reach
  the descriptor via `*(int*)(param_1 + 0x2228)`.
- The descriptor is referenced **only** by the builder (single `add` imm at
  `0x60c8d569`). Subtables are reachable only through its pointers.
- "Open main menu" is `0x60c8d60b` -> `ShowPanelEx(211,1)` (notes/41).

## Renderers

- **Title/help** `0x60c8d682`: names lookup (stride 12, match u16), help via
  `*(int*)(help + 0x30)`, header icon via hardcoded 6-entry table
  `0x60f6fdc0` (4 B: `{match, icon}`, bound `< 6`), sub-icon via
  16-entry table `0x60f6fdd8` (6 B: `{match, state, icon}`, bound `< 0x10`).
- **Icon strip** `0x60c8d828`: count from model vtable+8. Three paths:
  count 6 -> 6 slots at +0x1398/+0x13b6; count 5 -> 5 at +0x138e/+0x13ac;
  else (4) -> 4 at +0x1386/+0x13a4. Icon-state table `0x60f6fd14`
  (8 B: `{tab_id, focus, sel, dim}`, 6 entries, bound `< 6` in each path).
  The three first-array bases (+0x1386/+0x138e/+0x1398) are overlapping
  views of one region; second arrays sit +0x1e higher. A 7-slot write
  would need 14 B per array and collides with row state at +0x13c2/+0x13d0.
- **Row populator** `0x60c8da8a`: early-returns for tabs 3 and 4; otherwise
  generic descriptor lookup (stride 0x1c, bounded by descriptor +2 = count).
- **Companion renderer** `0x60c8dd85` (tabs 3 and 4 only): fully generic over
  the item descriptor (7 rows/page, `func_0x60c76225` per row), row-icon
  table `0x60f6fd44` (6 B x 14, bound `< 0x0e`). Second companion
  `0x60c8df97`, `0x60c8e172` also use the +0xc table.

## Blockers for a true 7th tab

1. Icon strip has no 7-slot path (count 7 falls into the 4-slot branch and
   overflows the 4-entry arrays). Needs a cave patch + live check of the
   +0x1386..+0x13d0 buffer extents.
2. Icon-state table `0x60f6fd14`, header-icon table `0x60f6fdc0`, and
   sub-icon table `0x60f6fdd8` are hardcoded addresses with bounds 6/6/16;
   the following bytes are occupied (0x60f6fd44 row-icon table, handler
   table at 0x60f6fd98). A 7th entry cannot be appended in place.
3. Name/help/item tables are contiguous (item table ends exactly at names
   start). A 7th entry cannot be appended in place either.
4. Tab 4 (Accessory Port) is said to be hidden on E-M5 II; the filter
   (if any) lives in the tab model at viewer `+0x137c` (vtable+0x1c getter,
   +8 count), whose constructor was not located. Unverified live.

## Viable paths

- **A — RAM-relocated descriptor (full 7th tab).** Hook the builder to
  build a RAM copy of the master descriptor with count=7 and relocated
  subtables (names/help/items/bottom copied from ROM, 7th entry appended
  from cave data). Then patch the three hardcoded icon tables to read RAM
  copies and add a 7-slot icon-strip path in a cave. Largest work; needs
  live strip-buffer verification first.
- **B — repurpose tab 4.** Only if tab 4 is truly hidden on E-M5 II and the
  model filter can be defeated. Then change tab 4's name sid, item
  descriptor (items_a -> our rows), help, icon-state and header-icon
  entries — no count/bound changes, companion renderer already generic.
  Loses Accessory Port (already hidden, per user).

## Next step (no firmware change)

Live probe in om-emu: arm `break:0x60c8d828` + `break:0x60c8d682`, open the
menu, read the vtable+8 count and whether tab 4 appears; inspect the model's
tab list to locate the tab-4 filter. Then choose A or B.
