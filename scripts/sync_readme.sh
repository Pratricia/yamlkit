#!/usr/bin/env bash
# GitHub only renders README.md, mooncakes.io and `moon test` read
# README.mbt.md.  Keep one source of truth and generate the other: the only
# difference is the fence marker that turns a block into a doc test.
#
#   bash scripts/sync_readme.sh          # write README.md
#   bash scripts/sync_readme.sh --check  # fail if README.md is stale
set -euo pipefail

cd "$(dirname "$0")/.."

generated="$(mktemp)"
trap 'rm -f "$generated"' EXIT

sed 's/^```mbt check$/```mbt/' README.mbt.md > "$generated"

if [ "${1:-}" = "--check" ]; then
  if ! diff -u README.md "$generated"; then
    echo "README.md is stale: run bash scripts/sync_readme.sh" >&2
    exit 1
  fi
  echo "README.md is in sync"
else
  mv "$generated" README.md
  echo "README.md written from README.mbt.md"
fi
