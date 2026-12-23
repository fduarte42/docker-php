#!/bin/bash
# Assembles the GitHub Pages site: site/ plus tags.txt, the list of every published tag. The page's tag
# picker only offers what is in tags.txt, so it cannot drift from what CI builds.
# Preview: ./build-site.sh && python3 -m http.server -d _site 8000
set -euo pipefail
cd "$(dirname "$0")"
OUT=${1:-_site}

. ./versions.sh
mkdir -p "$OUT"
cp -R site/. "$OUT/"
./build-all.sh -L $(known_versions) > "$OUT/tags.txt"
[ -s "$OUT/tags.txt" ] || { echo "build-site: empty tag list" >&2; exit 1; }
echo "$OUT: $(wc -l < "$OUT/tags.txt" | tr -d ' ') tags" >&2
