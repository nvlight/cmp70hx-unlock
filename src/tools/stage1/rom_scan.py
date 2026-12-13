#!/usr/bin/env python3
"""Read-only local VBIOS ROM census for Stage 1.

Computes CRC32 of the first 4 KiB (the value logged by the E0 loader as
VROM CRC32) and scans printable ASCII strings for board/version markers.
Does not modify any ROM.
"""
import glob
import json
import os
import re
import zlib

ROOT = r"C:\Users\Administrator\Desktop\cmp70hx\bioses"
OUT = r"C:\Users\Administrator\Desktop\cmp70hx\exp-e0\out\stage1\rom-scan.json"

needles = [
    b"94.04.5d.00.07",
    b"CMP 70HX",
    b"CMP 70",
    b"GA104",
    b"248A",
    b"248a",
    b"NVIDIA",
    b"3070 Ti",
    b"3070",
    b"GA104-",
]

rows = []
for path in sorted(glob.glob(os.path.join(ROOT, "*.rom"))):
    with open(path, "rb") as f:
        data = f.read()
    first4k = data[:4096]
    row = {
        "name": os.path.basename(path),
        "size": len(data),
        "crc32_first4k": f"0x{zlib.crc32(first4k) & 0xFFFFFFFF:08X}",
        "crc32_whole": f"0x{zlib.crc32(data) & 0xFFFFFFFF:08X}",
        "strings": {},
    }
    for needle in needles:
        positions = [m.start() for m in re.finditer(re.escape(needle), data)]
        if positions:
            row["strings"][needle.decode("ascii", "replace")] = positions[:8]
    # Pull ASCII runs around the first NVIDIA signature for human context.
    runs = []
    for m in re.finditer(rb"[\x20-\x7e]{6,}", data):
        s = m.group(0)
        if b"NVIDIA" in s or b"GA104" in s or b"CMP" in s or b"94.04" in s:
            runs.append({"off": "0x%X" % m.start(), "text": s.decode("ascii", "replace")[:160]})
        if len(runs) >= 40:
            break
    row["marker_strings"] = runs
    rows.append(row)

with open(OUT, "w", encoding="utf-8") as f:
    json.dump({"root": ROOT, "needles": [n.decode() for n in needles], "roms": rows}, f,
              indent=2, ensure_ascii=False)

for row in rows:
    print(f"{row['name']}: size={row['size']} crc32_first4k={row['crc32_first4k']} "
          f"crc32_whole={row['crc32_whole']} strings={sorted(row['strings'])}")
print(f"WROTE {OUT}")
