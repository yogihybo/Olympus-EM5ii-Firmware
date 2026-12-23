# 54. How the Color Creator wheel is drawn (2026-12-23, read-only trace)

Why: on a look the wheel's colours mean nothing, and the user wants them gone there. Nothing here is built or flashed.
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
- **Costs one new hook** in the boot-loaded image, at that call; it runs only when a wheel opens. All else goes in the second block. The step after L9c is then no longer "blocks only".
- An alternative without a hook, from our `wheel_enter` on the GUI side, needs the buffer's address from `0x61b9ca8c`, which the other processor writes, and may come after the first draw.

**Open (?)**
- Our block has not run on `C3D_EXE`'s processor before: whether that one sees the block's code as loaded needs a check first.
- The time for 65,536 pixels in uncached memory when the wheel opens. Not measured.
- A pack with fewer than 29 looks: the empty slots are stock colours but use `0xb2` too, so they would be grey. Simplest: leave the wheel coloured unless all 29 are filled.
- om-emu can't show it: its wheel is a stand-in of its own (`lab/c3d.mjs`), without this task. The first real sight is on the camera; the pixel code can be tested on its own.
