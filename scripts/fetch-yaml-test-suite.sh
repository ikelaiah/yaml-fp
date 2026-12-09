#!/usr/bin/env bash
# Fetches the pinned yaml-test-suite data into tests/conformance/yaml-test-suite.
set -euo pipefail

tag=data-2022-01-17
commit=6e6c296ae9c9d2d5c4134b4b64d01b29ac19ff6f
dest=tests/conformance/yaml-test-suite

if [[ -d "$dest" ]]; then
  echo "$dest already exists; delete it to fetch again"
  exit 0
fi
git clone --quiet --depth 1 --branch "$tag" https://github.com/yaml/yaml-test-suite.git "$dest"
actual=$(git -C "$dest" rev-parse HEAD)
if [[ "$actual" != "$commit" ]]; then
  echo "error: $tag is at $actual, expected $commit" >&2
  rm -rf "$dest"
  exit 1
fi
echo "yaml-test-suite $tag ($commit)"
