#!/usr/bin/env bash
set -euo pipefail

title="$1"
pattern='^\[(DEV|BUGFIX|REFACTO|DOC|TEST|CI|PERF|SECURITY|BREAKING|RELEASE|REVERT|CHORE)\]: [^ ].*[^.]$'

if ! printf '%s' "$title" | grep -qE "$pattern"; then
  echo "the title is not [TAG]: message, or ends with a period: $title" >&2
  exit 1
fi
if [ "${#title}" -gt 72 ]; then
  echo "the title is ${#title} characters long, over the limit of 72: $title" >&2
  exit 1
fi
echo "the title is [TAG]: message, in ${#title} characters"
