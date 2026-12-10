#!/usr/bin/env bash
set -euo pipefail

report=${1:?usage: check-heap-report.sh REPORT [allow-missing]}
if [[ ! -f "$report" ]] || ! grep -q 'unfreed memory blocks' "$report"; then
  if [[ ${2:-} == allow-missing ]]; then
    echo "::warning::$report has no heaptrc summary"
    exit 0
  fi
  echo "::error::$report has no heaptrc summary" >&2
  exit 1
fi

cat "$report"
if grep -qE '^[1-9][0-9]* unfreed memory blocks' "$report" ||
   ! grep -qE '^0 unfreed memory blocks' "$report"; then
  echo "::error::$report reports unfreed memory blocks" >&2
  exit 1
fi
