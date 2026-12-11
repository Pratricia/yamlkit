# Changelog

## 0.1.4 — 2026-12-11

- `lint`, `fmt`, `check` and `info` accept directories: each is walked for
  `*.yaml` / `*.yml`, skipping `.git`, `_build`, `.mooncakes` and
  `node_modules`, in sorted order. A directory with no YAML is a usage error
  rather than a silent pass — so `yamlkit lint config/ .github/` works the way
  the CI examples have always claimed.
- 73 tests, including directory expansion.

## 0.1.3 — 2026-12-11

- **Multi-document files are no longer truncated.** `set`, `unset` and `get`
  used to act on the first document only and write back just that one; they
  now parse the whole stream, change one document and write the rest back
  untouched. `--document N` selects a document (0-based); an out-of-range
  index is a usage error.
- `diff` compares streams by position (`[1].kind`); `check` validates every
  document and names it; `merge` refuses a stream with a clear message.
- **Comments survive rewrites.** `moonyaml` drops a comment that sits above the
  first key of a nested block; `comment.mbt` reattaches standalone comments to
  the node they belong to, so `fmt` and the editing commands keep them, and
  `--sort` moves a comment with its key. A `#` inside a block scalar is left
  alone. Known gaps: comments inside multi-line flow collections, and a comment
  after the last node when editing.
- **Key sorting is lexicographic.** MoonBit's `String::compare` orders by
  length first, so `fmt --sort` produced `kind, spec, metadata, apiVersion`.
  `order.mbt` compares characters; `fmt --sort`, the `key-order` rule and
  diagnostic sorting all use it.
- `set` keeps the anchor and the comments of a value it replaces, so an alias
  that pointed at it does not dangle.
- `get --json`, `diff` and `gen` resolve aliases instead of reporting `null`.
- 72 tests (up from 53), including multi-document editing, comment placement,
  ordering and alias resolution.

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
