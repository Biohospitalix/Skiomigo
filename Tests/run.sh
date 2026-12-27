#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tempdir=$(mktemp -d)
trap 'rm -f "$tempdir/engine" "$tempdir/recovery"; rmdir "$tempdir"' EXIT
swiftc Shared/Models.swift Shared/SkiEngine.swift Shared/Idle.swift Tests/main.swift -o "$tempdir/engine"
"$tempdir/engine"
swiftc Shared/Models.swift Shared/SkiEngine.swift Shared/Idle.swift Shared/SessionStore.swift Skiomigo/DayReplay.swift Tests/Recovery/main.swift -o "$tempdir/recovery"
"$tempdir/recovery"
python3 -B Tests/webcams.py
