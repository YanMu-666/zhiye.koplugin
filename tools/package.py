#!/usr/bin/env python3
"""Build a deterministic, single-plugin Moon-compatible release archive."""
import datetime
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
# Moon 0.8.10 caches _meta.lua by mtime + size. A fixed timestamp across
# releases makes same-length version bumps invisible until KOReader restarts.
# Use the source commit time, not wall-clock build time, to retain reproducibility.
epoch_text = os.environ.get("SOURCE_DATE_EPOCH")
if epoch_text is None:
    result = subprocess.run(["git", "-C", str(ROOT), "show", "-s", "--format=%ct", "HEAD"],
                            capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit("Set SOURCE_DATE_EPOCH when building outside a Git checkout")
    epoch_text = result.stdout.strip()
try:
    stamp = datetime.datetime.fromtimestamp(int(epoch_text), datetime.timezone.utc)
except (ValueError, OverflowError, OSError):
    raise SystemExit("Invalid SOURCE_DATE_EPOCH")
if not 1980 <= stamp.year <= 2107:
    raise SystemExit("Source timestamp must be within ZIP's 1980-2107 range")
zip_time = (stamp.year, stamp.month, stamp.day, stamp.hour, stamp.minute, stamp.second // 2 * 2)

out = ROOT / "dist"
out.mkdir(exist_ok=True)
archive = out / ("zhiye.koplugin-v" + version + ".zip")
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
    for name, data in sorted(entries):
        entry = zipfile.ZipInfo(name, zip_time)
        entry.compress_type = zipfile.ZIP_DEFLATED
        entry.external_attr = 0o100644 << 16
        z.writestr(entry, data)
checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
archive.with_suffix(archive.suffix + ".sha256").write_text(checksum + "  " + archive.name + "\n")
print(archive.name + " (" + str(len(files)) + " Lua files)")
print(checksum)
