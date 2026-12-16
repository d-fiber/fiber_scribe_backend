#!/usr/bin/env bash
set -euo pipefail

report="$1"
minimum="$2"

read -r hit found < <(awk -F'[:,]' '/^LH:/ { hit += $2 } /^LF:/ { found += $2 } END { print hit + 0, found + 0 }' "$report")
if [[ "$found" -eq 0 ]]; then
  echo "The coverage report $report has no line." >&2
  exit 1
fi

percent="$(awk -v hit="$hit" -v found="$found" 'BEGIN { printf "%.2f", hit * 100 / found }')"
echo "Coverage: $percent% ($hit of $found lines)."
echo "### Coverage: $percent% ($hit of $found lines)" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"

if awk -v percent="$percent" -v minimum="$minimum" 'BEGIN { exit !(percent < minimum) }'; then
  echo "Coverage $percent% is below the minimum of $minimum%." >&2
  exit 1
fi
