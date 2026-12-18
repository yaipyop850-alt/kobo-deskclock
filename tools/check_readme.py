#!/usr/bin/env python3
"""Release check: README's "latest version" block must match release.txt and CHANGELOG.
Run before pushing a release:  python3 tools/check_readme.py
"""
import re, sys, pathlib

root = pathlib.Path(__file__).resolve().parent.parent
ver = re.search(r"^version=(.+)$", (root / "release.txt").read_text(encoding="utf-8"), re.M).group(1).strip()
readme = (root / "README.md").read_text(encoding="utf-8")
log = (root / "docs" / "CHANGELOG.md").read_text(encoding="utf-8")
store = (root / "deskclock.koplugin" / "dc_store.lua").read_text(encoding="utf-8")

errors = []
m = re.search(r"<!-- latest:start -->(.*?)<!-- latest:end -->", readme, re.S)
if not m:
    errors.append("README.md has no <!-- latest:start --> ... <!-- latest:end --> block")
else:
    block = m.group(1)
    h = re.search(r"## 최신 버전: v(\S+)", block)
    if not h or h.group(1) != ver:
        errors.append(f"README latest version is {h.group(1) if h else None}, release.txt says {ver}")
    first = re.search(r"^\| v(\S+) \|", block.split("| --- |")[-1], re.M)
    if not first or first.group(1) != ver:
        errors.append(f"README first row of 최근 변경 is v{first.group(1) if first else None}, expected v{ver}")
if f"| v{ver} |" not in log:
    errors.append(f"docs/CHANGELOG.md has no row for v{ver}")
vs = re.search(r'VERSION = "([^"]+)"', store)
if not vs or vs.group(1) != ver:
    errors.append(f"dc_store.lua VERSION is {vs.group(1) if vs else None}, release.txt says {ver}")
import json
vj = json.loads((root / "version.json").read_text(encoding="utf-8")) if (root / "version.json").exists() else {}
vd = re.search(r'VERSION_DATE = "([^"]+)"', store)
if vj.get("v") != ver:
    errors.append(f"version.json v is {vj.get('v')}, release.txt says {ver}")
if not vd or vj.get("d") != vd.group(1):
    errors.append(f"version.json d is {vj.get('d')}, dc_store.lua VERSION_DATE is {vd.group(1) if vd else None}")

if errors:
    print("FAIL"); [print(" -", e) for e in errors]; sys.exit(1)
print(f"OK: v{ver} consistent in release.txt, dc_store.lua, CHANGELOG, README")
