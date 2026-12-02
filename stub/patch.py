#!/usr/bin/env python3
"""patch.py - splice the assembled HLS loader stub into the E-M5 II decoded
block-00 image and install the 7-byte hook.

This DOES NOT flash anything and DOES NOT modify the input in place.  It writes
a new *.patched.bin.  Turning that patched decoded block back into a flashable
firmware update file, and flashing it, are SEPARATE and DANGEROUS steps that
are intentionally NOT performed here (a bad flash can brick the camera).

Usage:
    python stub/patch.py \
        --image  em5ii_4.1/00_0100_40300020.decoded.bin \
        --blob   stub/build/hls_loader.bin \
        --out    stub/build/00_0100_40300020.patched.bin
"""
import argparse, sys

BASE       = 0x60021020          # VMA of image byte 0 (objdump --adjust-vma)
BLOB_BASE  = 0x603f8128          # where the stub blob is linked / written (sec1 tail)
HOOK_SITE  = 0x606cd4a8          # the displaced `call Wait_Event` (7 bytes)
RESUME     = 0x606cd4af          # original next instruction

# exact original 7 bytes at HOOK_SITE: call 0x602d4211,[d2,d3,a2,a3],0x54
ORIG_HOOK  = bytes([0xdd, 0x69, 0x6d, 0xc0, 0xff, 0xf0, 0x54])
# sec1 free-tail window (notes/02): 0x603f8128 .. 0x603f8800
TAIL_END   = 0x603f8800


def off(vma: int) -> int:
    return vma - BASE


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--image", required=True)
    ap.add_argument("--blob", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--force", action="store_true",
                    help="proceed even if safety checks fail (NOT recommended)")
    a = ap.parse_args()

    img = bytearray(open(a.image, "rb").read())
    blob = open(a.blob, "rb").read()
    print(f"image {a.image}: {len(img):,} bytes (VMA {BASE:#x}..{BASE+len(img):#x})")
    print(f"blob  {a.blob}: {len(blob)} bytes -> {BLOB_BASE:#x}")

    ok = True

    # 1) hook site must currently hold the exact original call
    cur = bytes(img[off(HOOK_SITE):off(HOOK_SITE) + 7])
    if cur != ORIG_HOOK:
        ok = False
        print(f"  !! hook site {HOOK_SITE:#x} = {cur.hex()} , expected {ORIG_HOOK.hex()}")
    else:
        print(f"  ok hook site {HOOK_SITE:#x} holds the expected call")

    # 2) blob target window must fit and be free padding (0xFF or 0x00)
    if BLOB_BASE + len(blob) > TAIL_END:
        ok = False
        print(f"  !! blob overruns sec1 tail: needs {BLOB_BASE+len(blob):#x} > {TAIL_END:#x}")
    region = bytes(img[off(BLOB_BASE):off(BLOB_BASE) + len(blob)])
    if set(region) - {0x00, 0xFF}:
        ok = False
        print(f"  !! blob target window is NOT free padding (found non-00/FF bytes)")
    else:
        print(f"  ok blob window {BLOB_BASE:#x}..{BLOB_BASE+len(blob):#x} is free padding")

    if not ok and not a.force:
        print("ABORT: safety checks failed (use --force only if you know why).")
        return 2

    # --- apply: write the blob ---
    img[off(BLOB_BASE):off(BLOB_BASE) + len(blob)] = blob

    # --- apply: hook = jmp stub (DC d32) + 2x nop(0xCB) ---
    d32 = (BLOB_BASE - HOOK_SITE) & 0xFFFFFFFF
    hook = bytes([0xDC]) + d32.to_bytes(4, "little") + bytes([0xCB, 0xCB])
    assert len(hook) == 7
    img[off(HOOK_SITE):off(HOOK_SITE) + 7] = hook
    print(f"  hook -> jmp {BLOB_BASE:#x}: {hook.hex()}  (disp {d32:#010x})")

    open(a.out, "wb").write(img)
    print(f"wrote {a.out}  ({len(img):,} bytes)")
    print("NOTE: this is a patched *decoded block*, not a flashable update. Do not")
    print("      flash it without re-encoding and an independent review.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
