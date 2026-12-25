#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_site.py — put the browser builder together in build/site/: web/ plus the recipe em5ii_patch.py uses, with its version.

  python tools/make_site.py [PROJECT]    PROJECT: another checkout to take the version and recipe from, such as the released one.
Then open it through a local server: python -m http.server -d build/site 8780
"""
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT))
import em5ii_patch as P  # noqa: E402

out = ROOT / "build" / "site"
out.mkdir(parents=True, exist_ok=True)
for n in ("index.html", "style.css", "page.mjs", "builder.mjs"):
    shutil.copyfile(ROOT / "web" / n, out / n)
r = json.loads(P.RECIPE.read_text())
r.pop("notes", None)
(out / "recipe.json").write_text(json.dumps({"version": P.VERSION, **r}, separators=(",", ":")))
(out / ".nojekyll").write_text("")
print(f"{out}: version {P.VERSION}, build {r['step']}")
