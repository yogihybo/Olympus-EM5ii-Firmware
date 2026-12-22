# 50. The bootloader's stages, their load addresses, and how it picks the updater (2026-12-22)

Static reading of our own dump (`firmware/em5ii_bootloader.byteswap.bin`, gitignored; taken 2026-12-11, notes 37-39 on
`archive/plugin-structure`). Nothing was run on the camera or in the emulator. No bootloader byte is ever changed by this project.

## Load addresses

| Stage | File range | Runs at | Evidence |
|---|---|---|---|
| 1 | `0x00000-0x00cff` | `0x47001000` | the reset vector jumps to `0x47001010` = file `0x10` |
| 2 | `0x01000-0x052ff` | `0x60000200` | stage 1 copies flash `0x1000` to `0x60000200` (call at file `0x17a`, copier at file `0x403`) |
| 3 | `0x20000-0x53aff` | `0x60030000` | stage 2 copies flash `0x40020000`, 256 KB, to `0xa0030000`; also the word before `BOOT` in the footer |

Check: calls that land right after a return or jump (a function start).

| From -> to | At these addresses | At the old single base |
|---|---|---|
| 1 -> 2 | 6 / 6 | |
| 2 -> 3 | 25 / 26 | 1 / 23 |
| 3 -> 2 | 121 / 123 | |
| 3 -> 3 | 4041 / 4127 | same (a stage's own calls are relative) |

A blind search for stage 3's base, with stage 2 fixed, also gives `0x60030000` (next best 60 / 123). The old `.asm` used `0x60010000 + file offset`:
right for stage 3, wrong for stages 1 and 2. Corrected listings, gitignored: `firmware/em5ii_boot_stage{1,2,3}_*.asm`.

## Corrections to notes 38 and 39

- **The "recovery gate" is a debug logger.** The code (true address `0x600013f1`) prints API calls: the top byte of its argument picks one of 66 module
  names (`aud`, `demo`, `img`, `pc`, `rec`...), and it keeps a 16 KB ring buffer. Stage 3 calls it from many places. `0xa1b30618` / `619` are its
  on/off variables in RAM that stage 1 clears (`0xa1b2a240..0xa1b32abc`), not key registers.
- **The call to "sd_mount" there** really goes to `0x60032497`, not `0x60043297`.
- **"firmup-top is called unconditionally":** `0x60045d18` is an empty function (`retf`). The updater is the task that starts at `0x60045d1b`.

## The real choice: stage 2, `0x60001600`

Before any main firmware is loaded:

1. `0x60001705` reads input pin 16 (`0x9b8002fc`, bit 4). High: main firmware.
2. Pin low: `0x6000107a` reads and clears bit 9 of `0x98e00000`. Set: main firmware.
3. Otherwise: the updater.

| Choice | What is loaded |
|---|---|
| Main firmware | flash `0x40300000`, `0xf000` B, to `0xa0021000`; `0x600019b0` jumps to `0x60021020` |
| Updater | flash `0x40020000` (stage 3: its own OS, FAT driver, `DCOLYMP`, `firmup`) to `0xa0030000` |

So the updater is chosen by hardware state and comes from the bootloader's own partition. No main firmware is loaded or checked on that path.

**It fits the camera.** L6 (2026-12-05, notes/23) left the screen blank; battery out, then OK + power with the stock file restored it.

## Still open

- Pin 16 being the OK button is inferred from that procedure, not traced.
- What sets bit 9 of `0x98e00000`.
- Whether stage 3 needs anything from other partitions (parameters) before it reads the card.
- Next: run stage 2 in om-emu with the pin low and high and watch which flash address it reads, then stage 3 up to the card.

Until those are done, SD recovery from a main firmware that doesn't start at all is **likely, not proven**. It can't help if the bootloader's own
partition is damaged; our updates never write there (notes/11).
