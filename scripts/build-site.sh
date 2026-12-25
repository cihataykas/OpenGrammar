#!/bin/bash
# Puts the website into build/site: the pages, the license and the disk image of the newest release.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="build/site"
rm -rf "$OUT"
mkdir -p "$OUT"
cp -R site/. "$OUT"
rm -f "$OUT/.DS_Store"
cp LICENSE "$OUT/license.txt"
gh release download --pattern 'OpenGrammar.dmg*' --dir "$OUT"
(cd "$OUT" && shasum -a 256 -c OpenGrammar.dmg.sha256)
