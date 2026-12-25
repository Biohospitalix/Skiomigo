#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tempdir=$(mktemp -d)
trap 'rm -f "$tempdir/draw"; rmdir "$tempdir"' EXIT
swiftc Tools/build_icon.swift -o "$tempdir/draw"
for app in Skiomigo SkiomigoWatch; do
  assets="$app/Assets.xcassets"
  mkdir -p "$assets/SkiomigoMark.imageset"
  "$tempdir/draw" "$assets/SkiomigoMark.imageset/mark.png" --mark
  echo '{"images":[{"filename":"mark.png","idiom":"universal"}],"info":{"author":"xcode","version":1},"properties":{"template-rendering-intent":"template"}}' > "$assets/SkiomigoMark.imageset/Contents.json"
done
"$tempdir/draw" Skiomigo/Assets.xcassets/ArvesIcon.appiconset/icon.png
"$tempdir/draw" SkiomigoWatch/Assets.xcassets/AppIcon.appiconset/icon.png --watch
cp Skiomigo/Assets.xcassets/SkiomigoMark.imageset/mark.png docs/mark.png
