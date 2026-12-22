# 47 — Inline icon tokens `@Axxx@`: mapping (2026-12-21)

## Rule (static, E143 spec `om-emu/docs/om1-text-spec.md` §"Inside strings")

`@XXXX@` is 4 hex digits. Parser (E143 `0x510bee28`) takes six characters,
each a hex digit (either case) or `@` (stored as value 64); code =
`(n1<<12 | n2<<8 | n3<<4 | n4) & 0xFFFF`. The icon op indexes the **icons
record** (resource type 0, slot 1) with `code - 0xA000` and dereferences
the entry. So `@A067@` → code `0xA067` → icon-table index `0x67` (103).

**Not** font page 4: the `0x410`–`0x44f` glyphs in dir `0x23`/id 135 are a
separate font range; `@Axxx@` never consults the font. Direct
`0x400 + xxx` mapping was ruled out earlier (empty slots `0x461`/`0x467`/
`0x47d`, token range wider than the 56 icon slots).

## Live probe (E118, om-emu, this session)

- `om_start` E118 → `menu`: `icons[]` in step results carries the raw code
  only, e.g. `Back@A025@` → `["A025"]`, `Set@A026@` → `["A026"]`,
  `@A01A@`, `@A01E@/@A01F@/@A0A9@`, menu 2: `@A091@`, `@A08D@`, `@A014@`.
  No resolved glyph code is exposed by `icons[]`.
- Breakpoints at the E143 parser address (`0x510bee28` notation and
  `0x610bee28` runtime) armed but **never fired** (`stops: 0` in the
  stop summary). E118 disassembly at `0x610bee28` is mid-function
  (`sub_610bec9b`), not the `@`-parser — the E143 address does not port
  despite `om_port` identity. No `0xA095` immediate exists anywhere in
  the E118 disassembly db, so E118's upper bound (if any) is not the
  E143 `>0xA095 → 0` check; it is presumably table-length-derived.
- `om_debug` (`state`/`breakpoints`/`hits`) now works natively; the
  earlier "no active session" was just the server restart.

## Live verification after fix (2026-12-21, om-emu E118)

Both issues fixed. Clean E118 session, `break:0x60bb1e70` +
`break:0x60bb1ee9`, `menu` → stopped in the hex helper:
`pc 0x60bb1e70`, `d0 0x41` (`'A'`), `d1 0x40` (`'@'`), `d2 0` —
first digit of `Back@A025@`. Paused inspection works:
`om_debug regs` and `om_mem 0x615e8650` answered immediately.
Resume → `d0 0x30` (`'0'`, 2nd digit), accumulator read
`0xA000` (first digit `<<12`). Three more resumes reached
`0x60bb1ee9`; accumulator `0xA025` — the full 16-bit code
assembled live. `break:` is still idempotent (no `unbreak:`
token), but `om_debug break` with `pcs:[...]` (or `[]`) replaces
the armed set and works. Session stopped cleanly (14 steps,
6 stops, no errors).

## Live breakpoint confirmation (2026-12-21, om-emu E118)

Breakpoints now fire. `break:0x60bb1b90` stopped at the iterator
entry on `menu` (regs `pc 0x60bb1b90`, `d1` = current char, e.g.
`0x41`/`0x53`/`0x68`/`0x6e`, `a2/a3 0x619b83e8`); 4 stops logged.
Bulk `om_debug step` ignores breakpoints and advanced freely;
accumulator `0x615e8650` read as `0000` with index word `0004`
(end of a completed 4-digit parse). Clean restart arming only
`0x60bb1e70` + `0x60bb1ee9` stopped at the hex helper during
`menu` (`0x50b90e50` encoding). After that hit, `om_debug`
`state`/`regs`, `om_status`, and `om_start` all timed out
(60 s) — the worker appears wedged once paused at the helper;
inspecting a paused helper hit still needs a server-side fix.
`break:` is idempotent (no toggle/unbreak token exists).

## E118 parser located (2026-12-21, disasm/em5ii.db)

Iterator function `0x60bb1b48`–`0x60bb1d17`; the `@`-handling at
`0x60bb1b90`: if flag `0x6198a574` is 0 and current char `d1` is 64
(`'@'`), enter token mode; read chars until `@` or NUL, each through
hex helper `0x60bb1e70` (ranges `48–57`→`−48`, `65–70`→`−55`,
`97–102`→`−87`). Helper accumulates into `0x615e8650` with shift
`(3 − d2) << 2` (first char `<<12`, then `<<8`, `<<4`, `<<0`), index
`0x615e8652`; guard `cmp 3,d2; ble` allows exactly 4 digits. After the
loop, a closing `@` is required (`0x60bb1bf2`); otherwise the token
degrades to a space (`mov 32,d3`). The accumulated 16-bit code is
then returned by `0x60bb1ee9` and flows into the draw path — no
`code − 0xA000` subtraction and no `0xA095` bound appear in this
code; the downstream table lookup is by the full code. Consistent
with the E143 static rule above, but E118's bound (if any) is not
`0xA095` — confirmed absent from the whole E118 disassembly db.
