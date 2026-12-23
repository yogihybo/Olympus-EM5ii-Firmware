# 54. The Color Creator wheel: how it is drawn, and grey on a look (2026-12-23)

Why: on a look the wheel's colours mean nothing, and the user wants them gone there. Built as L9d, on the camera since 2026-12-23.
D = read in the disassembly, X = seen on the camera or measured, ? = open.

## The path (D)
The wheel is no widget of panel 129. The graphics chip (DMP, OpenVG) draws it into a display layer of its own, 256 x 256, 32 bits a pixel.

| Step | Where | What |
|---|---|---|
| GUI side: start, draw, end | `0x602e10a5`, `0x602e119a`, `0x602e1298` (`api_play_*_Draw_C3d`) | one caller each: `0x606ee58f`, `0x606eee39`, `0x606edcf6` |
| task `C3D_EXE` | `0x60b07568` | message 1 start, 2 end, 3 Partial Color's wheel, 4 Color Creator's, 6 a picture from memory |
| start, type 2 | `0x60b07c47` | loads the picture sheet, makes a chip image of it, the curve for the dots |
| draw | `0x60b08028`(hue, saturation) | hue x 12 degrees; the wheel, eight dots, the marker |
| one picture | `0x60b0849f`(x, y, group, number) | from the tables at `0x60d8f5b8` (groups) and `0x60d8f4f8` (rectangles) |

`C3D_EXE` is listed in the task table with the `..._CPU1` tasks (`0x60098c22`), not with the GUI's.

## The pictures
One sheet of 512 x 512 x 4 bytes (1 MB), resource 0 of kind `0x8006`, in the resource part of the update (container block 2, `0x43b60800`; entry `0x43b60020`).
Bytes A, B, G, R; not premultiplied (X: only that reading fits the photo); 8 x 8 tiles in Z order; upside down.

| Number | Place in the sheet (x, y, size) | What | Used |
|---|---|---|---|
| `0xb1` | 0, 0, 256 | colour ring, clear centre | hue 0 (compare at `0x60b08087`): slot 0 |
| `0xb2` | 0, 256, 256 | colour ring, tinted centre | hue 1-29: every look |
| `0xb3`, `0xb4` | 256, 184, 32 and 256, 504, 8 | marker, dot | both; white |
| `0xb5`-`0xc7` | the rest | Partial Color's ring and 18 balls | Partial Color |

**Check (X):** `0xb2` untiled and laid over SHOT0121 at (435, 115): mean difference 0.40 of 255 over 239 points of the ring.

## Changing the colours
- The sheet is read from flash into memory each time the wheel opens (`0x60b08359`, `res_read` called at `0x60b08399`) and freed when it closes. The address given to
  `vgCreateImageDataDMP` is kept as it is (`0x610e363b`), so the chip reads that memory: no copy (D). The buffer is the uncached address (`0x610d370e` adds `0x40000000`).
- So: after `res_read`, for type 2 (`0x61b9ca38`) and with a pack loaded, write a grey `0xb1` over `0xb2`. Both are 32 runs of 8 KB, the same distance apart.
  Slot 0 keeps its colours, and Partial Color its own. Heap memory only: no firmware image memory, no flash of the resource part.
- An alternative without a hook, from our `wheel_enter` on the GUI side, needs the buffer's address from `0x61b9ca8c`, which the other processor writes, and may come
  after the first draw.

## Built: L9d (design A, the user's choice: grey ring, clear centre)
- **One new hook**, `0x60b083a6` (6 B, the last instructions of the sheet's loader), to `t_ring`: 36 B among the other stubs. It runs only when a wheel opens.
- **The code is in the second block** (`ext/ring.s`, 146 B), as all new code (the user, 2026-12-23: no more caves). The first block's entry 18, `ext_ring`, jumps there.
- **The other processor:** both blocks' code was written through the uncached alias, so it is in memory for either processor. A variable in `.work` may sit in the first one's
  cache only, so none is used: the second block's address is a word written and read uncached (`ring_at`).
- **When:** Color Creator, a pack loaded with all 29 slots filled. Fewer looks: stock colours, as the empty slots are stock Color Creator. Slots 11-29 at Vivid -4 have
  no look but turn grey too.
- Grey = (2 R + 5 G + B) / 8. 1.62 million instructions each time the wheel opens.

**Tested offline:** `verify_flash_ext.mjs` 65/65, 8 new: the real loader, then the hook on Olympus's own sheet: every pixel as worked out separately, nothing else in memory
written, right with both blocks' `.work` filled with rubbish; stock for Partial Color, no pack, a damaged one, 28 looks, another sheet size, blocks not loaded, no second block.
`preflash.py` ALL PASS; tonecheck, dialcheck, graincheck, lookinfocheck, holdcheck, levertest, taketest, followtest ALL PASS; `verify_om_emu` 138/138.
Update `a4dc1d1a69c9d870...`; the way back is L9c, `e29f6304eb170447...`.

**Only the camera can show (?):** that the other processor runs the block's code; how long the wheel takes to open; the wheel itself (om-emu draws its own, `lab/c3d.mjs`).
**Camera check:** open the wheel on a look (grey, no wait), slot 0 (coloured), back to a look; B&W at Vivid -4; close and open it five times; Partial Color's wheel (coloured);
then the menu, P-MF and a photo.

**On the camera (2026-12-23, L9d, Panasonic 20mm):** starts, and the wheel on 01: Velvia has the grey ring and the clear centre (SHOT0123), also with the grain list open
(SHOT0124); a photo was taken (PC230190). So the other processor does run the second block's code. The user then reported all the rest as good too: opens without a wait, slot 0
and back, B&W at Vivid -4, opening it five times, Partial Color, the menu, P-MF.
