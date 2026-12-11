# Changelog

## 0.1.2 — 2026-12-11

- The executable package moved from `cmd/main` to `cmd/yamlkit`, so
  `moon install` puts a binary named `yamlkit` on the PATH instead of `main`.
- Install docs mention the native C toolchain requirement and the Wasm
  alternative (`moonrun .../yamlkit.wasm`) for machines without one.
- CI installs the package from the checkout and runs the installed binary, so
  the documented install path is tested.

## 0.1.1 — 2026-12-11

- `get` exits `1` when a path matches nothing, so "not found" is no longer
  confused with a usage error (`2`).
- `unset` documented: an emptied mapping stays `{}`.
- CLI tests: `run` is exercised with real argument arrays, asserting exit
  codes and the files `lint --fix`, `fmt -w`, `set -i` and `unset -i` write.
- `scripts/smoke.sh` extends to the same ground against a real binary.
- Docs: `docs/design.md`, and `README.md` is generated from `README.mbt.md`.

## 0.1.0 — 2026-12-11

First release.

- `lint`: 15 rules, text/JSON/SARIF output, `--fix` for the safe ones
- `fmt`: indent, layout, quoting and key order, comments preserved, idempotent
- `get`, `set`, `unset`: paths with keys, indexes, quoted keys and `*`
- `merge`, `diff` (text and JSON)
- `check`: practical JSON Schema subset
- `gen`: MoonBit structs from a sample document
- `info`, `rules`, `version`
- Library API and a 53-test suite, CI on Linux, macOS and Windows
