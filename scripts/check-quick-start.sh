#!/usr/bin/env bash
# Run from the repository root after building BasicParseYAML.
set -euo pipefail

work=$(mktemp -d ./quick-start.XXXXXX)
trap 'rm -rf "$work"' EXIT
suffix=
if [[ ${RUNNER_OS:-} == Windows || ${OS:-} == Windows_NT ]]; then suffix=.exe; fi
example=./examples/BasicParseYAML/BasicParseYAML$suffix

for guide in docs/index.md README.md; do
  awk '/^## Quick start/{section=1} section && /^```pascal/{code=1; next}
       code && /^```/{exit} code {print}' "$guide" > "$work/FirstConfig.pas"
  fpc -Fu./src "-FU$work" "-FE$work" "$work/FirstConfig.pas"
  [[ $("$work/FirstConfig$suffix" | tr -d '\r') == 8080 ]]
done

for input in 'other: 42' 'server: 42'; do
  echo "$input" > "$work/input.yaml"
  status=0
  "$example" "$work/input.yaml" > "$work/output.yaml" 2> "$work/error.txt" || status=$?
  [[ $status == 1 && ! -s "$work/output.yaml" ]]
  grep -Fq 'Expected a mapping at "server".' "$work/error.txt"
done

echo 'server: {url: custom, release: local, message: welcome}' > "$work/input.yaml"
"$example" "$work/input.yaml" > "$work/first.yaml"
for value in custom local welcome; do grep -Fq "$value" "$work/first.yaml"; done
"$example" "$work/first.yaml" > "$work/second.yaml"
cmp "$work/first.yaml" "$work/second.yaml"
