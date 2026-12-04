#!/usr/bin/env bash
# Cetak UDID simulator iPhone yang tersedia dengan runtime iOS terbaru.
set -euo pipefail
xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
best = None
for runtime, devs in devices.items():
    if "iOS" not in runtime:
        continue
    ver = tuple(int(x) for x in runtime.split("iOS-")[-1].split("-") if x.isdigit())
    for d in devs:
        if d.get("isAvailable", True) and d["name"].startswith("iPhone"):
            if best is None or ver > best[0]:
                best = (ver, d["udid"], d["name"], runtime)
if best is None:
    sys.exit("Tidak ada simulator iPhone yang tersedia")
sys.stderr.write("Simulator: %s (%s)\n" % (best[2], best[3]))
print(best[1])
'
