#!/usr/bin/env python3
"""Build a deterministic, single-plugin Moon-compatible release archive."""
import hashlib
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLUGIN = ROOT / "zhiye.koplugin"
meta = (PLUGIN / "_meta.lua").read_text()
match = re.search(r'version\s*=\s*"([0-9]+\.[0-9]+\.[0-9]+)"', meta)
if not match:
    raise SystemExit("_meta.lua must contain a literal semantic version")
version = match.group(1)
if len(sys.argv) > 1 and sys.argv[1].removeprefix("v") != version:
    raise SystemExit("Release tag does not match _meta.lua")
for name in ("main.lua", "moon_source.lua", "_meta.lua"):
    if not (PLUGIN / name).is_file():
        raise SystemExit("Missing " + name)
files = sorted(PLUGIN.rglob("*.lua"))
for path in files:
    if path.is_symlink():
        raise SystemExit("Symlinks are not release files")
    subprocess.run(["luajit", "-e", 'assert(loadfile(os.getenv("ZHIYE_CHECK_FILE")))'],
                   env={**os.environ, "ZHIYE_CHECK_FILE": str(path)}, check=True)
entries = [(str(p.relative_to(ROOT)), p.read_bytes()) for p in files]
entries += [("zhiye.koplugin/README.md", (ROOT / "README.md").read_bytes()),
            ("zhiye.koplugin/LICENSE", (ROOT / "LICENSE").read_bytes())]
out = ROOT / "dist"
out.mkdir(exist_ok=True)
archive = out / ("zhiye.koplugin-v" + version + ".zip")
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
    for name, data in sorted(entries):
        entry = zipfile.ZipInfo(name, (2020, 1, 1, 0, 0, 0))
        entry.compress_type = zipfile.ZIP_DEFLATED
        entry.external_attr = 0o100644 << 16
        z.writestr(entry, data)
checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
archive.with_suffix(archive.suffix + ".sha256").write_text(checksum + "  " + archive.name + "\n")
print(archive.name + " (" + str(len(files)) + " Lua files)")
print(checksum)
