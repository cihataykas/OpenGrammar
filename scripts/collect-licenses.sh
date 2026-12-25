#!/bin/bash
# Prints the licenses of all packages the app is built from. They have to travel with it.
set -euo pipefail
cd "$(dirname "$0")/../build/DerivedData/SourcePackages/checkouts"

echo "OpenGrammar is built with the following open-source software."
find . -maxdepth 5 -type f \
  \( -iname 'LICENSE' -o -iname 'LICENSE.*' -o -iname 'NOTICE' -o -iname 'NOTICE.*' \
  -o -iname 'ACKNOWLEDGMENTS.md' \) \
  -not -path '*/.*/*' -not -ipath '*/test*' -not -ipath '*/doc*' -not -ipath '*/example*' |
  sort | while read -r file; do
  printf '\n\n%s\n%s\n\n' "=== ${file#./} ===" ""
  cat "$file"
done
