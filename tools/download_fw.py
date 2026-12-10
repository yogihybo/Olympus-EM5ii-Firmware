"""Download firmware from a saved catalog XML and verify SHA-256.

Usage: python tools/download_fw.py <model_id> [catalog.xml]
  <model_id>    1180 (E-M5 II 4.1) or 1220 (PEN-F 3.1)
  [catalog.xml] defaults to catalog_<model_id>.xml in the CWD; e.g. the
                response.xml saved by om_firmware_catalog.py --out <dir>
"""
import sys, hashlib, urllib.request, xml.etree.ElementTree as ET
from pathlib import Path

EXPECTED = {
    "1180": "c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0",
    "1220": "77398610b379f80238117f31a6d5bbf65d608b49ec563666c64d84367e969f2c",
}

model_id = sys.argv[1]
if model_id not in EXPECTED:
    sys.exit(f"unknown model {model_id!r}; expected one of {sorted(EXPECTED)}")
catalog = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(f"catalog_{model_id}.xml")
root = ET.fromstring(catalog.read_bytes())
info = root.findall("./firmwares/firmware_info")[0]
row = {n.tag: (n.text or "") for n in info}
url, fname, fsize = row["url"], row["file_name"], int(row["file_size"])
print("file:", fname, "size:", fsize)
dest_dir = Path("firmware"); dest_dir.mkdir(exist_ok=True)
dest = dest_dir / fname
if dest.exists() and dest.stat().st_size == fsize:
    print("already exists, skipping download")
else:
    tmp = dest.with_suffix(".part")
    with urllib.request.urlopen(url, timeout=120) as src, tmp.open("wb") as out:
        got = 0
        while True:
            chunk = src.read(4 * 1024 * 1024)
            if not chunk:
                break
            out.write(chunk); got += len(chunk)
            if got % (16 * 1024 * 1024) < 4 * 1024 * 1024:
                print(f"  {got/1e6:.0f} MB / {fsize/1e6:.0f} MB", flush=True)
    assert got == fsize, f"size mismatch: {got} != {fsize}"
    tmp.rename(dest)
    print("downloaded:", got, "bytes")
h = hashlib.sha256()
with dest.open("rb") as f:
    while True:
        b = f.read(8 * 1024 * 1024)
        if not b: break
        h.update(b)
print("sha256:", h.hexdigest())
print("expected:", EXPECTED[model_id])
print("MATCH" if h.hexdigest() == EXPECTED[model_id] else "*** MISMATCH ***")
