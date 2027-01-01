#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tempdir=$(mktemp -d)
trap 'rm -f "$tempdir/engine" "$tempdir/recovery"; rmdir "$tempdir"' EXIT
swiftc -O Shared/OutingTrack.swift Shared/OutingReplay.swift Shared/Models.swift Shared/SkiEngine.swift Shared/Idle.swift Tests/main.swift -o "$tempdir/engine"
"$tempdir/engine"
swiftc -O Shared/OutingTrack.swift Shared/OutingReplay.swift Shared/Models.swift Shared/SkiEngine.swift Shared/Idle.swift Shared/AlpsmigoCore.swift Shared/SessionStore.swift Skiomigo/DayReplay.swift Skiomigo/PisteStore.swift Skiomigo/Exploration.swift Skiomigo/SkiGame.swift Skiomigo/SkiControls.swift Skiomigo/SkiLesson.swift Skiomigo/SkiPose.swift Skiomigo/SkiSynth.swift Skiomigo/SkiCatalogue.swift Skiomigo/SkiTerrain.swift Skiomigo/Groomer.swift Skiomigo/SkiRelive.swift Tests/Recovery/main.swift -o "$tempdir/recovery"
"$tempdir/recovery"
python3 -B Tests/webcams.py
