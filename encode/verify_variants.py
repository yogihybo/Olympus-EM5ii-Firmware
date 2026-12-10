#!/usr/bin/env python3
"""notes/34 Phase A item 4 — install-safety suite for the empty-space variants.

Two layers, both against the real camera artifacts:

1. Structural (encode/repack.py, independent of the emulator): OE container
   parses, single block 0, kind 0x0100, address 0x40300000 (usr partition
   only — bootloader/calibration/OSD untouched, notes/20 §2), body ID 0x1180,
   additive sum32 == 0 over the unscrambled view, round-trip identical,
   payload slot (offset 32) equals encode(built patched file).

2. Real-ISA om-emu: the camera's own SD-updater container validator
   sub_60b5eea6 in dry-check mode 2 (cc_profiles/verify_updater.mjs) must
   ACCEPT (ret 0x0000, DeSecramble -> USR Gets logs, no fault) and the
   in-place unscrambled payload must match the patched file bit-for-bit.

Negative controls on V2 prove the checksums actually cover the patched bytes:
1-bit payload flip -> 0x3211 (checksum reject); header-byte flip -> 0x3202
(header/trailer reject). Both refused before any flash write (notes/20 §2).

Also builds/verifies a Vbase container (stock block-0, no patches) as the
"unmodified repack is accepted" baseline.

Usage:  python encode/verify_variants.py [--out build/empty-space]
"""
import argparse, json, subprocess, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import repack

ROOT = Path(__file__).resolve().parents[1]
NODE = "node"
VALIDATOR = ROOT / "cc_profiles" / "verify_updater.mjs"
PAYLOAD_SIZE = 0x145FFC0

CHECKS = []


def chk(name, ok, detail=""):
    CHECKS.append((name, bool(ok)))
    print(f"  [{'PASS' if ok else 'FAIL'}] {name}" + (f"  {detail}" if detail else ""))
    return bool(ok)


def structural(tag, container, patched):
    ok = True
    try:
        blocks = repack.parse(container)
    except Exception as e:
        chk(f"{tag}: container parses (OE magic, header/trailer)", False, str(e))
        return False
    chk(f"{tag}: container parses (OE magic, header/trailer)", True)
    chk(f"{tag}: single block, index 0", len(blocks) == 1 and blocks[0].index == 0,
        f"{len(blocks)} blocks")
    b = blocks[0]
    ok &= chk(f"{tag}: kind == 0x0100 (main/usr)", b.kind == 0x0100, f"{b.kind:#06x}")
    ok &= chk(f"{tag}: address == 0x40300000 (usr partition only)",
              b.address == 0x40300000, f"{b.address:#010x}")
    ok &= chk(f"{tag}: body ID 0x1180 (E-M5 II)", container[2:4] == b"\x11\x80",
              container[2:4].hex())
    # The container stores the payload in scrambled (encode()) form; the
    # camera's sum32 covers header + UNSCRAMBLED payload + trailer
    # (notes/20 §2 check 3), so the structural sum is over the decoded view.
    n = len(patched)
    slot = container[32:32 + n]
    plain = container[:32] + repack.decode(slot) + container[32 + n:]
    s = repack.sum32(plain)
    ok &= chk(f"{tag}: additive sum32 (unscrambled view) == 0", s == 0,
              f"{s & 0xffffffff:#010x}")
    ok &= chk(f"{tag}: round-trip reconstruct identical", repack.reconstruct(blocks) == container)
    enc = repack.encode(patched)
    off = container.find(enc[:4096])
    ok &= chk(f"{tag}: payload slot @32 == encode(built patched file)",
              off == 32 and slot == enc, f"found @ {off}")
    ok &= chk(f"{tag}: payload size == {PAYLOAD_SIZE:#x}",
              len(b.payload) == PAYLOAD_SIZE, f"{len(b.payload):,}")
    return ok


def run_validator(container: Path, expect: Path | None):
    cmd = [NODE, str(VALIDATOR), str(container)]
    if expect:
        cmd.append(str(expect))
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"validator crashed on {container.name}:\n{r.stdout}\n{r.stderr}")
    return json.loads(r.stdout.strip().splitlines()[-1])


def emulator(tag, container, expect=None, want_ret="0x0000"):
    j = run_validator(container, expect)
    ok = chk(f"{tag}: validator ret == {want_ret}", j["ret"] == want_ret, j["ret"])
    if want_ret == "0x0000":
        ok &= chk(f"{tag}: completed without fault", j["done"] and not j["fault"],
                  f"steps {j['steps']:,}" + (f" fault {j['fault']}" if j["fault"] else ""))
        logs = " ".join(j["logs"])
        ok &= chk(f"{tag}: logs DeSecramble + USR Gets",
                  "DeSecramble" in logs and "USR Gets" in logs)
        if expect is not None:
            ok &= chk(f"{tag}: in-place unscrambled payload bit-for-bit",
                      j.get("bufMatch") is True)
    return ok


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None, type=Path)
    ap.add_argument("--prefix", default="V", help="variant filename prefix (default V)")
    ap.add_argument("--baseline", default=None, type=Path,
                    help="baseline decoded block-0 payload (default: stock decoded)")
    a = ap.parse_args()
    out = a.out or ROOT / "build" / "empty-space"
    pfx, bl = a.prefix, a.baseline or ROOT / "em5ii_4.1" / "00_0100_40300020.decoded.bin"

    # baseline: repack the baseline payload unchanged -> {pfx}base-main.BIN
    vbase = out / f"{pfx}base-main.BIN"
    if not vbase.exists():
        img = ROOT / "firmware" / "OLY_E_118_4100_0000_0000.BIN"
        r = subprocess.run([sys.executable, str(ROOT / "encode" / "repack.py"),
                            "--image", str(img), "--patched", str(bl), "--block", "0",
                            "--out-main", str(vbase), "--i-understand-brick-risk"],
                           capture_output=True, text=True)
        if r.returncode != 0:
            raise SystemExit(f"baseline repack failed:\n{r.stdout}\n{r.stderr}")
        (out / f"{pfx}base-repack.log").write_text(r.stdout + r.stderr)

    cases = [(pfx + "base", vbase, bl)]
    for v in ("V0", "V1", "V2", "V3"):
        cases.append((pfx + v, out / f"{pfx}{v}-main.BIN", out / f"{pfx}{v}-block0-patched.bin"))

    for tag, cont, patched_f in cases:
        print(f"\n== {tag}")
        container = cont.read_bytes()
        patched = patched_f.read_bytes()
        structural(tag, container, patched)
        emulator(tag, cont, expect=patched_f)

    # negative controls on V2 — checksums must reject corrupted variants
    print(f"\n== neg-checksum ({pfx}V2, 1-bit payload flip @ +0x10000)")
    v2 = bytearray((out / f"{pfx}V2-main.BIN").read_bytes())
    v2[32 + 0x10000] ^= 0x01
    nf = out / "neg-checksum.BIN"; nf.write_bytes(bytes(v2))
    emulator("neg-checksum", nf, want_ret="0x3211")

    print(f"\n== neg-header ({pfx}V2, header byte 8 flip -> trailer mismatch)")
    v2h = bytearray((out / f"{pfx}V2-main.BIN").read_bytes())
    v2h[8] ^= 0x01
    hf = out / "neg-header.BIN"; hf.write_bytes(bytes(v2h))
    emulator("neg-header", hf, want_ret="0x3202")

    npass = sum(1 for _, ok in CHECKS if ok)
    print(f"\n== install-safety suite: {npass}/{len(CHECKS)} PASS")
    lines = ["# notes/34 item 4 — install-safety suite report", "",
             f"**{npass}/{len(CHECKS)} checks PASS.** Containers: {pfx}base (baseline repack), "
             f"{pfx}V0–{pfx}V3; negative controls on {pfx}V2 (payload flip -> 0x3211, header flip -> "
             "0x3202). Validator: real `sub_60b5eea6` dry-check mode 2 on om-emu "
             "(`cc_profiles/verify_updater.mjs`).", "",
             "| check | result |", "|---|---|"]
    lines += [f"| {n} | {'PASS' if ok else '**FAIL**'} |" for n, ok in CHECKS]
    lines += ["", "> Limitation (notes/34 §2 item 4): the 0x997 mailbox is boot-stage "
              "hardware om-emu does not model — the *load* question stays with the "
              "camera ladder (C0–C2c). This suite covers image integrity and "
              "install safety only.", ""]
    (out / "REPORT-item4.md").write_text("\n".join(lines))
    print(f"report: {out / 'REPORT-item4.md'}")
    return 0 if npass == len(CHECKS) else 1


if __name__ == "__main__":
    sys.exit(main())
