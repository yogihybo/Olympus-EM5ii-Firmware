#!/usr/bin/env python3
"""Build the empty-space camera-test variants V0..V3 (notes/34 Phase A item 3).

Variants (patched decoded block-0 payload -> repack.py -> update images):
  V0 = stock + markers            (C1: marker visibility probe)
  V1 = P1 only                    (C2a: end8 extension, no markers)
  V2 = P1 + markers               (C2b: decisive)
  V3 = V2 + P2 (descriptor e3.w2 +0x1000)   (C2c: CONDITIONAL - do not flash
       without explicit risk approval; shifts section 4's copy destination,
       overwriting the first 4 KiB of section 5's RAM window)

Patches:
  P1  payload 0x210E9: 00 60 13 61 -> 00 80 14 61   (end8 0x61136000 -> 0x61148000)
  P2  payload 0x5D30: desc e3.w2 0x606c6000 -> 0x606c7000 (+0x1000)

Markers M0..M7: 32 B each at the payload offsets below; bytes[0:8] = ASCII
"GPM" + ('0'+i) + "0000" (tag `GPMn####`), bytes[8:32] = ramp (0xC0+i+j)&0xFF.

Verification: every changed region of the patched payload must fall inside
exactly one expected region ({markers} u {P1} [u {P2}]) and every expected
region must contain at least one change. Repack's own output is captured to
build/empty-space/<variant>-repack.log.

Usage:  python encode/build_variants.py [--repo ROOT] [--out build/empty-space]
"""
import argparse, re, struct, subprocess, sys, zipfile
from pathlib import Path

MARKERS = {  # name: payload offset (notes/34 table)
    "M0": 0x0066E780, "M1": 0x003D87E0, "M2": 0x00A3F7E0, "M3": 0x010027E0,
    "M4": 0x01102FE0, "M5": 0x01110FE0, "M6": 0x01114FE0, "M7": 0x0111AFE0,
}
P1_OFF, P1_OLD, P1_NEW = 0x210E9, b"\x00\x60\x13\x61", b"\x00\x80\x14\x61"
P2_OFF, P2_OLD = 0x5D30, struct.pack("<I", 0x606C6000)
P2_NEW = struct.pack("<I", 0x606C7000)


def marker_bytes(i: int) -> bytes:
    tag = b"GPM" + bytes([0x30 + i]) + b"0000"          # "GPMn####"
    ramp = bytes([(0xC0 + i + j) & 0xFF for j in range(24)])
    return tag + ramp


# stable order for ramp indices: M0..M7 by number
MARKER_ORDER = [k for k in sorted(MARKERS, key=lambda n: int(n[1:]))]


def changed_regions(a: bytes, b: bytes):
    """Return merged [start, end) regions where a and b differ."""
    regs, s = [], None
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y:
            if s is None: s = i
        elif s is not None:
            regs.append((s, i)); s = None
    if s is not None: regs.append((s, len(a)))
    return regs


def find_image(repo: Path, decoded: bytes) -> Path:
    """Pick the OLY image whose block-0 payload equals the decoded file."""
    sys.path.insert(0, str(repo / "encode"))
    from repack import parse
    cands = sorted(p for p in repo.glob("firmware/OLY_*.BIN"))
    good = []
    for p in cands:
        try:
            blocks = parse(p.read_bytes())
            if any(b.index == 0 and b.payload == decoded for b in blocks):
                good.append(p)
        except Exception:
            pass
    if len(good) == 1:
        return good[0]
    cands = good or cands
    if not cands:
        cands = [p for p in repo.rglob("*")
                 if p.is_file() and ".decoded." not in p.name.lower()
                 and "om-emu" not in p.parts and p.suffix.lower() == ".bin"
                 and p.stat().st_size > 0x1000000]
    if len(cands) != 1:
        raise SystemExit(f"expected exactly one firmware image, got: {cands}")
    return cands[0]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default=".", type=Path)
    ap.add_argument("--out", default=None, type=Path)
    ap.add_argument("--base", default=None, type=Path,
                    help="base decoded block-0 payload (default: stock decoded file)")
    ap.add_argument("--image", default=None, type=Path,
                    help="OLY container (default: auto-pick by block-0 payload match)")
    ap.add_argument("--prefix", default="V", help="output name prefix (default V)")
    ap.add_argument("--m0", type=lambda x: int(x, 0), default=0x66E780,
                    help="M0 marker payload offset (default 0x66E780; move off the "
                         "pool-hook claim on patched bases, e.g. 0x66E790 on L6i1)")
    a = ap.parse_args()
    repo = a.repo.resolve()
    out = a.out or repo / "build" / "empty-space"
    out.mkdir(parents=True, exist_ok=True)
    MARKERS["M0"] = a.m0

    decoded = a.base or repo / "em5ii_4.1" / "00_0100_40300020.decoded.bin"
    base = decoded.read_bytes()
    img = a.image or find_image(repo, base)
    print(f"image   : {img.relative_to(repo) if img.is_relative_to(repo) else img} "
          f"({img.stat().st_size:,} B)")
    print(f"payload : {decoded.name} ({len(base):,} B)")

    # ---- pre-patch assertions (notes/34 Phase A item 1) ----
    assert base[P1_OFF:P1_OFF+4] == P1_OLD, f"P1 anchor wrong at {P1_OFF:#x}"
    n = base.count(P1_OLD)
    assert n == 3, f"expected 3 occurrences of end8 imm, found {n}"
    assert base[P2_OFF:P2_OFF+4] == P2_OLD, f"P2 anchor wrong at {P2_OFF:#x}"
    for name, off in MARKERS.items():
        assert base[off:off+32] == b"\xff"*32, f"marker {name} at {off:#x} not all 0xFF"
    print("assertions: P1/P2 anchors OK, end8 imm x3 OK, all 8 marker slots 0xFF")

    def build(variant: str, p1: bool, markers: bool, p2: bool):
        p = bytearray(base)
        exp = []
        if markers:
            for name in MARKER_ORDER:
                off = MARKERS[name]
                p[off:off+32] = marker_bytes(int(name[1:]))
                exp.append((off, off+32, name))
        if p1:
            p[P1_OFF:P1_OFF+4] = P1_NEW
            exp.append((P1_OFF, P1_OFF+4, "P1"))
        if p2:
            p[P2_OFF:P2_OFF+4] = P2_NEW
            exp.append((P2_OFF, P2_OFF+4, "P2"))
        patched = bytes(p)
        pf = out / f"{a.prefix}{variant}-block0-patched.bin"
        pf.write_bytes(patched)

        log = out / f"{a.prefix}{variant}-repack.log"
        r = subprocess.run([sys.executable, str(repo / "encode" / "repack.py"),
                            "--image", str(img), "--patched", str(pf), "--block", "0",
                            "--out-main", str(out / f"{a.prefix}{variant}-main.BIN"),
                            "--out-full", str(out / f"{a.prefix}{variant}-full.BIN"),
                            "--i-understand-brick-risk"],
                           capture_output=True, text=True)
        log.write_text(r.stdout + r.stderr)
        if r.returncode != 0:
            raise SystemExit(f"repack failed for {variant}; see {log.name}\n{r.stdout}\n{r.stderr}")

        # ---- span verification: actual vs expected {markers} u {P1} [u P2] ----
        acts = changed_regions(base, patched)
        ok = True
        lines = []
        for (s, e, name) in exp:
            hit = [x for x in acts if x[0] >= s and x[1] <= e]
            covered = sum(y - x for x, y in hit)
            lines.append(f"  {name:3s} [{s:#010x},{e:#010x})  spans={len(hit)}  "
                         f"changed={covered} B  {'OK' if hit else 'MISSING'}")
            ok = ok and bool(hit)
        stray = [x for x in acts if not any(s <= x[0] and x[1] <= e for s, e, _ in exp)]
        for x in stray:
            lines.append(f"  STRAY [{x[0]:#010x},{x[1]:#010x})  {x[1]-x[0]} B  *** UNEXPECTED")
        ok = ok and not stray
        total = sum(y - x for x, y in acts)
        sizes = {f: (out / f).stat().st_size for f in
                 (f"{a.prefix}{variant}-main.BIN", f"{a.prefix}{variant}-full.BIN") if (out / f).exists()}
        return {"variant": variant, "ok": ok, "spans": len(acts), "changed": total,
                "lines": lines, "sizes": sizes, "p1": p1, "markers": markers, "p2": p2}

    results = [build("V0", False, True,  False),
               build("V1", True,  False, False),
               build("V2", True,  True,  False),
               build("V3", True,  True,  True)]

    # ---- report ----
    rep = ["# Empty-space variant build report", "",
           f"Image: `{img}`  Payload: `{decoded}`", "",
           "Patches: P1 `0x210E9: 00601361 -> 00801461` (end8 0x61136000 -> 0x61148000); "
           "P2 `0x5D30: desc e3.w2 606c6000 -> 606c7000` (+0x1000).", "",
           "Markers: 32 B, tag `GPM`+('0'+i)+`0000`, ramp `(0xC0+i+j)&0xFF`, j=0..23.", "",
           "> **V3 is a CONDITIONAL probe (C2c).** It shifts section 4's RAM copy "
           "destination by +0x1000, overwriting the first 4 KiB of section 5's window. "
           "Do NOT flash without explicit risk approval; only relevant if C2b (V2) is "
           "negative-but-H2-plausible.", ""]
    allok = True
    for r in results:
        sz = ", ".join(f"{Path(k).name} {v:,} B" for k, v in r["sizes"].items())
        rep += [f"## {a.prefix}{r['variant']}  (P1={r['p1']}, markers={r['markers']}, P2={r['p2']})  "
                f"{'PASS' if r['ok'] else 'FAIL'}", "",
                f"changed regions: {r['spans']}, total {r['changed']:,} B; outputs: {sz}", "",
                "```", *r["lines"], "```", ""]
        allok = allok and r["ok"]
    rep += [f"## Verdict: {'ALL VARIANTS SPAN-CLEAN' if allok else 'SPAN VERIFICATION FAILED'}", ""]
    (out / "REPORT.md").write_text("\n".join(rep))
    print("\n".join(f"{r['variant']}: {'PASS' if r['ok'] else 'FAIL'} "
                   f"({r['spans']} regions, {r['changed']:,} B)" for r in results))
    print(f"report: {out / 'REPORT.md'}")
    return 0 if allok else 1


if __name__ == "__main__":
    sys.exit(main())
