"""Download official firmware from OM's catalog and verify SHA-256 — one command.

Usage:
  python tools/download_fw.py <model_id> [catalog.xml]
    <model_id>     1180 (E-M5 II 4.1) or 1220 (PEN-F 3.1)
    [catalog.xml]  optional: inspect a saved catalog response offline instead
                   of querying the network (e.g. response.xml from
                   om_firmware_catalog.py --out <dir>)

With no catalog file, this queries OM's public firmware catalog, downloads the
offered stock update into firmware/, and checks it against the known-good
SHA-256 (prints MATCH / *** MISMATCH ***). If the file is already in firmware/
with the catalog's size, the download is skipped and only the hash is checked.

Uses placeholder identifiers; never connects to a camera and installs nothing.
Only Python 3.10+ is needed.
"""
import sys
import hashlib
import urllib.request
import urllib.parse
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path

ENDPOINT = "https://fw01.om-digitalsolutions.net/ww_inform/fcache.do"

# model_id -> (official file name, known-good SHA-256)
EXPECTED = {
    "1180": ("OLY_E_118_4100_0000_0000.BIN",
             "c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0"),
    "1220": ("OLY_E_122_3101_0000_0000.BIN",
             "77398610b379f80238117f31a6d5bbf65d608b49ec563666c64d84367e969f2c"),
}


def demand_xml(model_id):
    """Build the firmware_demand body (placeholder identifiers only)."""
    root = ET.Element("firmware_demand")
    for name, value in [
        ("revision", "0001"), ("mac_address", "00-00-00-00-00-00"),
        ("time", datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")),
        ("language", "ENU"), ("application", "FWUT"), ("type", "0000"),
        ("version", "00005000"), ("os", "WIN"), ("country_code", "0001"),
    ]:
        ET.SubElement(root, name).text = value
    hardwares = ET.SubElement(root, "hardwares")
    ET.SubElement(hardwares, "firmup_mode").text = "0"
    info = ET.SubElement(hardwares, "hardware_info")
    for name, value in [("hard_code", "OLYE" + model_id + "00000000"),
                        ("firmware_version", "00000000"),
                        ("serial_no", "000000000")]:
        ET.SubElement(info, name).text = value
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


def fetch_catalog(model_id):
    req = urllib.request.Request(
        ENDPOINT, data=demand_xml(model_id),
        headers={"User-Agent": "Olympus", "Content-Type": "text/xml; Charset=UTF-8"})
    print("querying catalog:", ENDPOINT)
    with urllib.request.urlopen(req, timeout=40) as result:
        response = result.read(2_000_001)
    if len(response) > 2_000_000:
        sys.exit("unexpectedly large catalog response")
    return response


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in EXPECTED:
        sys.exit("usage: python tools/download_fw.py <model_id> [catalog.xml]\n"
                 f"  model_id one of {sorted(EXPECTED)}")
    model_id = sys.argv[1]
    exp_name, exp_hash = EXPECTED[model_id]

    if len(sys.argv) > 2:
        response = Path(sys.argv[2]).read_bytes()
    else:
        response = fetch_catalog(model_id)

    root = ET.fromstring(response)
    rows = [{n.tag: (n.text or "") for n in info}
            for info in root.findall("./firmwares/firmware_info")]
    row = next((r for r in rows if r.get("file_name") == exp_name), None)
    if row is None:
        offered = ", ".join(sorted(r.get("file_name", "") for r in rows)) or "none"
        sys.exit(f"catalog did not offer {exp_name} (offered: {offered})")

    url, fname, fsize = row["url"], row["file_name"], int(row["file_size"])
    host = urllib.parse.urlsplit(url).netloc
    scheme = urllib.parse.urlsplit(url).scheme
    if scheme != "https" or not host.endswith(".om-digitalsolutions.net"):
        sys.exit(f"refusing download from unexpected URL host: {scheme}://{host}")
    print("file:", fname, "size:", fsize)

    dest_dir = Path("firmware")
    dest_dir.mkdir(exist_ok=True)
    dest = dest_dir / fname
    if dest.exists() and dest.stat().st_size == fsize:
        print("already present in firmware/, skipping download")
    else:
        tmp = dest.with_suffix(".part")
        with urllib.request.urlopen(url, timeout=120) as src, tmp.open("wb") as out:
            got = 0
            while chunk := src.read(4 * 1024 * 1024):
                out.write(chunk)
                got += len(chunk)
                if got % (16 * 1024 * 1024) < 4 * 1024 * 1024:
                    print(f"  {got / 1e6:.0f} MB / {fsize / 1e6:.0f} MB", flush=True)
        if got != fsize:
            tmp.unlink(missing_ok=True)
            sys.exit(f"size mismatch: {got} != {fsize}")
        tmp.rename(dest)
        print("downloaded:", got, "bytes")

    h = hashlib.sha256()
    with dest.open("rb") as f:
        while b := f.read(8 * 1024 * 1024):
            h.update(b)
    ok = h.hexdigest() == exp_hash
    print("sha256:  ", h.hexdigest())
    print("expected:", exp_hash)
    print("MATCH" if ok else "*** MISMATCH ***")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
