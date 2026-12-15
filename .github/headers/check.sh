#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT"

header=.github/headers/header.txt
lines=$(wc -l < "$header" | tr -d ' ')
missing=0

while IFS= read -r file; do
  if ! head -n "$lines" "$file" | cmp -s - "$header"; then
    echo "missing or altered license header: $file" >&2
    missing=1
  fi
done < <(git ls-files '*.dart' '*.rs')

if [ "$missing" -eq 0 ]; then
  echo "every Dart file carries the license header"
fi
exit "$missing"
