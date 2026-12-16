#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: check.sh <base> <head>, or check.sh <revision range> such as origin/main..HEAD" >&2
  exit 2
fi

if [ "$#" -eq 1 ]; then
  revisions=("$1")
elif [ -z "$1" ] || [[ "$1" =~ ^0+$ ]]; then
  revisions=(-1 "$2")
else
  revisions=("$1..$2")
fi

pattern='^\[(DEV|BUGFIX|REFACTO|DOC|TEST|CI|PERF|SECURITY|BREAKING|RELEASE|REVERT|CHORE)\]: [^ ].*[^.]$'
failed=0

while IFS=$'\t' read -r author subject; do
  [ -z "$subject" ] && continue
  [ "$author" = "dependabot[bot]" ] && continue
  subject="$(sed -E 's/ \(#[0-9]+\)$//' <<< "$subject")"
  if ! printf '%s' "$subject" | grep -qE "$pattern"; then
    echo "not [TAG]: message, or ends with a period: $subject" >&2
    failed=1
  elif [ "${#subject}" -gt 72 ]; then
    echo "longer than 72 characters (${#subject}): $subject" >&2
    failed=1
  fi
done < <(git log --no-merges --format='%an%x09%s' "${revisions[@]}")

if [ "$failed" -eq 0 ]; then
  echo "every commit message is [TAG]: message, in 72 characters at most"
fi
exit "$failed"
