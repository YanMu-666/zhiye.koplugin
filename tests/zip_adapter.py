"""Offline substitute for KOReader's native archiver, reading the real ZIP."""
import sys
import os
import time
import zipfile
from pathlib import Path, PurePosixPath

with zipfile.ZipFile(sys.argv[2]) as archive:
    if sys.argv[1] == 'list':
        for item in archive.infolist():
            path = PurePosixPath(item.filename)
            assert not path.is_absolute() and '..' not in path.parts
            assert path.parts[0] == 'zhiye.koplugin'
            assert item.filename.endswith('.lua') or path.name in ('README.md', 'LICENSE')
            assert (item.external_attr >> 16) & 0o170000 != 0o120000
            print(item.filename)
    elif sys.argv[1] == 'extract':
        output = Path(sys.argv[4])
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(archive.read(sys.argv[3]))
        stamp = time.mktime((*archive.getinfo(sys.argv[3]).date_time, 0, 0, -1))
        os.utime(output, (stamp, stamp))
    else:
        raise ValueError('unknown operation')
