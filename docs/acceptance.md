# Acceptance map

This page maps each acceptance criterion of the December MoonBit hackathon to
concrete, re-runnable evidence. It is written for the reviewer who has ten
minutes and a fresh clone.

Last verified: 2026-12-17 · version 0.1.8 · 30 commits · 96 tests (95 unit/CLI
+ 1 README doctest)

## One-command check

```bash
git clone https://github.com/Pratricia/yamlkit
cd yamlkit
moon update
moon check --deny-warn
moon fmt && git diff --exit-code
moon test --target wasm --deny-warn
bash scripts/smoke.sh          # 12 subcommands end to end
```

The same steps run on Linux, macOS and Windows in
[`.github/workflows/check.yml`](../.github/workflows/check.yml), plus a native
binary job that installs the package and runs the installed `yamlkit`.

## Criteria

| Criterion | Evidence |
|---|---|
| 01 MoonBit-first | Every implementation file is MoonBit (`cli.mbt`, `lint.mbt`, `format.mbt`, `comment.mbt`, `node_ops.mbt`, `stream.mbt`, `schema.mbt`, `gen.mbt`, `diagnostic.mbt`, `unidiff.mbt`, `order.mbt`, `path.mbt`). No wrapper around another language's binary; the CLI entry point is `cmd/yamlkit/main.mbt`. |
| 02 public repository, traceable commits | <https://github.com/Pratricia/yamlkit>, default branch `main`, 30 commits, tags `v0.1.0` … `v0.1.8`. Each release is a separate commit with its CHANGELOG entry. |
| 03 runnable | `moon run cmd/yamlkit --target wasm -- --help`; examples in `examples/`; `scripts/smoke.sh` exercises lint, `--fix`, fmt, get, set, unset, merge, diff, check, gen, info, rules, version; library example in `examples/embed/`. |
| 04 meaningful work | New project; the ecosystem audit in the README lists every YAML CLI found (a converter, a demo, a domain checker) and the capabilities none of them has. |
| 05 open-source compliance | Apache-2.0 (`LICENSE`); dependency licences and usage in [`THIRD_PARTY.md`](../THIRD_PARTY.md); no copied source. |
| 06 explainable AI use | README `#proposal` has an AI disclosure; `docs/design.md` explains the layering, contracts and deliberate limits; `docs/rules.md` explains each rule; `docs/cli.md` explains every flag; `docs/comparison.md` explains what was learned from mature YAML tools and what was left out. |

## What was built (completeness)

- **12 subcommands**: `lint`, `fmt`, `get`, `set`, `unset`, `merge`, `diff`,
  `check`, `gen`, `info`, `rules`, `version`.
- **17 lint rules** with severities, a YAML config file, text/JSON/SARIF/
  GitHub output, `--list-files`, and a conservative `--fix` that never
  rewrites a block scalar.
- **Formatter** with indent / layout / quoting / key-sort profiles, idempotent
  output, read-only `--check` / `--diff` / `--list-different` modes (unified
  diff with three lines of context), shared `yamlkit.yml` format options, and
  a comment pass that reattaches standalone comments to the nodes they
  describe (including after sorting).
- **Multi-document safety**: `set`/`unset` rewrite the whole stream and replace
  only the selected document; `diff` compares by position; `check` validates
  every document; `merge` refuses a stream with a clear message.
- **Schema check**: `type`, `enum`, `const`, `required`, `properties`,
  `additionalProperties`, `minProperties`, `maxProperties`, `items`,
  `uniqueItems`, `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`,
  `maxItems`, `nullable`, `allOf`, `anyOf`, `oneOf`, local `$ref`;
  `--format json` for tooling.
- **Code generation**: `gen` infers MoonBit structs with
  `#derive(@json.ToJson, @json.FromJson, Debug, Eq)`.
- **Robustness**: UTF-8 BOM, CRLF, emoji/astral characters, cyclic aliases and
  directory arguments are covered by tests.

## Code quality

- `moon check --deny-warn` → 0 warnings.
- `moon fmt` → no diff.
- **96 tests**: rule-by-rule lint tests, blank-line and hyphen edge cases,
  block-scalar exemption, CRLF and BOM, paths (quoted keys, indexes,
  wildcards), every mutation, merge semantics, diff operations, formatting
  idempotency and ordering, comment placement, multi-document editing, alias
  resolution, schema keywords, code generation, unified diff output, format
  configuration and precedence, GitHub annotations, renderers, and a CLI group
  that asserts exit codes and files written.
- **CI**: Linux/macOS/Windows wasm test matrix, a native binary job that
  installs and runs the tool, `scripts/smoke.sh`, README sync check, and
  "yamlkit lints its own workflow".
- **Independent consumer check**: a fresh project can `moon add
  Pratricia/yamlkit@0.1.8` and compile/run against it.

## MoonBit ecosystem relevance

- Depends on two ecosystem parsers instead of competing with them:
  `moonbitstack/moonyaml` (tree, comments, anchors) and
  `moonbit-community/yaml` (marked event stream). Both are used through their
  published APIs.
- Published on mooncakes.io as `Pratricia/yamlkit@0.1.8`; installable as a
  command (`moon install Pratricia/yamlkit/cmd/yamlkit`) and as a library
  (`moon add Pratricia/yamlkit`).
- Same layer as `moonjson-toolkit` for JSON and `toml_cli` for TOML; fills the
  YAML tooling gap described in the README's ecosystem audit.
- Built with standard MoonBit layout (`moon.mod`, `moon.pkg`, `moon test`,
  `moon fmt`, `moon info`), so other packages can depend on it the usual way.

## Reproduce one feature per criterion

```bash
# 01 / 03: lint a directory and block on findings
moon run cmd/yamlkit --target wasm -- lint .github
# 03: safe fix keeps block-scalar text
moon run cmd/yamlkit --target wasm -- lint --fix examples/messy.yaml
# 04: multi-document edit keeps the other documents
moon run cmd/yamlkit --target wasm -- get kind --document 1 examples/stream.yaml
# 04: format dry run as a unified diff, and GitHub annotations for CI
moon run cmd/yamlkit --target wasm -- fmt --diff --sort --quotes double examples/unsorted.yaml
moon run cmd/yamlkit --target wasm -- lint --format github examples/messy.yaml
# 05: the schema subset
moon run cmd/yamlkit --target wasm -- check --schema examples/server.schema.yaml examples/settings.bad.yaml
# 06: the design, rules and comparison with mature tools
less docs/design.md docs/rules.md docs/comparison.md
```
