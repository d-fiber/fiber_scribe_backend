#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: check.sh <revision range>, for example origin/main..HEAD" >&2
  exit 2
fi

pattern='^\[(DEV|BUGFIX|REFACTO|DOC|TEST|CI|PERF|SECURITY|BREAKING|RELEASE|REVERT|CHORE)\]: [^ ].*[^.]$'
failed=0

while IFS= read -r subject; do
  [ -z "$subject" ] && continue
  if ! printf '%s' "$subject" | grep -qE "$pattern"; then
    echo "not [TAG]: message, or ends with a period: $subject" >&2
    failed=1
  elif [ "${#subject}" -gt 72 ]; then
    echo "longer than 72 characters (${#subject}): $subject" >&2
    failed=1
  fi
done < <(git log --no-merges --format=%s "$1")

if [ "$failed" -eq 0 ]; then
  echo "every commit message is [TAG]: message, under 72 characters"
fi
exit "$failed"
