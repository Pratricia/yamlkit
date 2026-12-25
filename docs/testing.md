# How yamlkit is tested

Mature YAML tools test more than the happy path. This page describes what
`yamlkit` checks, why those checks exist, and how they map to the test suites
of yamllint, yamlfmt, yaml-language-server and Prettier.

## Run everything

```bash
moon check --deny-warn
moon fmt && git diff --exit-code
moon test --target wasm --deny-warn
bash scripts/smoke.sh          # every command through the real CLI
```

CI runs the unit/CLI suite on Linux, macOS and Windows plus a native Linux
job that installs the binary, runs `scripts/smoke.sh`, checks that
`README.md` is in sync with `README.mbt.md`, and lints yamlkit's own YAML
files with the built binary.

## Groups of tests

| File | What it pins down |
|---|---|
| `yamlkit_test.mbt` | Feature behaviour: every lint rule, block-scalar exemption, CRLF/BOM/emoji handling, path grammar, mutations, merge, diff, formatter profiles and idempotency, comment reattachment, multi-document editing, aliases, schema keywords, codegen, renderers, unified diff, format options |
| `conformance_test.mbt` | Properties and regression corners: formatting preserves the JSON value of a corpus, formatting is idempotent across layouts/quotes, flow layout keeps block scalars/comments/commas, comments inside multi-line flow collections survive, trailing comments stay once, multi-document leading comments do not create empty documents, lines after block scalars are linted, schema null/Unicode length corners, schema format validators and unknown formats, schema pattern/patternProperties/propertyNames, boolean schemas / if-then-else / dependencies / minContains-maxContains, unified-diff missing-newline marker, path quoting round-trips, codegen collisions/top-level lists, wildcard edits, dangling-alias detection after edits, key-order with quoted keys, safe quoting of newly created keys, root edits keeping document metadata, truthy keys and check-keys option, schema exclusive bounds/multipleOf/not/contains, alias-safe merge array de-duping, YAML merge keys (explicit keys win, sequence precedence, quoted `"<<"`, non-mapping value kept, formatter leaves `<<` alone), JSON control escaping, per-rule config options, invalid config messages |
| `ignore_wbtest.mbt` | Path normalisation, parent/relative path helpers, glob matching (`*`, `**`, `**/`, `?`, classes), ignore anchoring/directory-only/negation, config validation of unknown keys, bad patterns and out-of-range numbers, upward config discovery and precedence |
| `regex_wbtest.mbt` | Regex literals/anchors/search, classes and escapes, groups/alternation/quantifiers, invalid pattern rejection, and linear behavior on hostile backtracking shapes |
| `comment_wbtest.mbt` | Lexical block-scalar scanner (headers, tags/anchors, explicit indent, plain `|` false positives), parser-safe tag/comment masking, verbatim-tag and explicit-key-comment regressions |
| `bench/` + `scripts/stress.sh` | Non-small generated fixtures: 20k-key mappings, 30k sequence items, 10k comments, 1k documents, 150 levels, 5k-line block scalar, 4k records at indent 4; format/debug-check/idempotency, lint, get/set, diff, merge, schema and info |
| `cli_wbtest.mbt` | The CLI as a product: `run([...])` with real argument arrays asserts exit codes (`0` clean, `1` findings/difference, `2` misuse/I/O), files written, `--document`, `--diff`, `--config`, `--no-config`, per-target config discovery with nested packages (different lint rules, ignore patterns and format options in one run), boolean-flag inline values and `--`, bounded numeric options, config ignore and repeatable `--exclude` across lint/fmt/check, `fmt --debug-check` semantic comparison, unknown config keys, merge keys in get/check, GitHub annotations and `--list-files` |
| `README.mbt.md` (doctest) | The library example printed in the README compiles and passes |
| `scripts/smoke.sh` | The same surfaces end to end in a shell: all 12 subcommands, symlink refusal, non-printable characters, block scalars, comments, multi-document safety, config precedence, upward config discovery from a subdirectory, ignore patterns, merge keys, schema pattern/format/patternProperties, bounded option values |

The split matters: the library tests say "the rule works"; the CLI tests say
"the tool exits with the right code and writes the right bytes"; smoke says
"the installed binary behaves the same way outside MoonBit's test runner".

## Properties instead of snapshots

Snapshots rot when formatting changes on purpose. The conformance tests
assert properties:

- **Semantic preservation.** For a corpus of YAML inputs, parse the input to
  JSON, format it, parse the output to JSON, and require the two JSON values
  to be equal. This is the YAML analogue of Prettier's `--debug-check`
  ("formatting did not change correctness").
- **Idempotency.** Formatting an already formatted file returns the same
  bytes for every profile (default, sorted/double-quoted/block, 4-space/
  single-quoted/flow). CI also runs `fmt --check` on the examples.
- **Resource bounds.** A four-level alias bomb (10^7 potential leaves) and a
  119-hop alias chain must resolve to a finite tree under the depth/node
  limits, and a cyclic alias must not recurse forever.
- **Graceful failure.** Broken YAML produces a `parse-error` diagnostic
  instead of an exception; unknown aliases do too; non-printable characters
  get the `non-printable` rule; invalid option values and config values exit
  `2` instead of being ignored.
- **Round-trip fuzzing (local audit).** During the 0.1.10 audit, 40 random
  documents generated by PyYAML were formatted under six flag profiles and
  re-loaded; zero semantic differences remained after the flow-layout fix.
  The fixed cases from that audit live in `conformance_test.mbt`. A larger
  0.1.20 audit covered 120 documents × 3 profiles (360 runs, 0 failures) and
  the 406-case YAML Test Suite; 0.1.21–0.1.24 added four claim-vs-behaviour
  audits: 30 groups / 592 checks, 100 groups / 1,348 checks, 100 groups /
  1,455 checks and 1,000 groups / 3,380 checks. See
  [`docs/validation.md`](validation.md).

`docs/rules.md` explains each rule, and every rule has at least one test
where it fires and one where a nearby valid input stays silent (block
scalars, comments, quoted values, tabs in values).

## What the mature projects do

| Project | Testing practice | What yamlkit took |
|---|---|---|
| yamllint | A dedicated test module per rule (222 rule tests), parser tests for syntax errors and control characters, many encodings including UTF-16/32, CLI exit-code tests, a Python 3.10–3.15 matrix, self-lint/flake8/ruff/doc8/rstcheck/docs-linkcheck in CI | Rule-by-rule positive/negative tests, control-character cases, BOM/CRLF cases, CLI exit-code tests, three-OS matrix, self-lint job |
| yamlfmt | Table-driven unit tests, golden-file command integration tests (`before/after/stdout` directories), yaml-test-suite-derived parser tests, go-yaml limit tests for "excessive aliasing" and max depth 10, Go 1.23–1.25 matrix, license-header check | Property-based conformance corpus, alias bomb and depth tests, end-to-end smoke script instead of duplicated fixture trees, pinned actions |
| yaml-language-server | Unit tests per validation/service, integration tests against the real Kubernetes JSON schema, symbol/performance-limit tests | Schema tests with local `$ref` and combinators; repository stays offline so tests need no network schema |
| Prettier | `--check` / `--list-different` / `--write` exit-code contract, `--debug-check` semantic check, config precedence tests, CI example with minimal permissions | Exit code contract, config precedence tests, semantic-preservation corpus, least-privilege CI |
| yaml-test-suite | Shared data for many YAML parsers: input, event stream, JSON value, error flag | The corpus shape inspired `conformance_test.mbt`. The suite itself tests parsers, and yamlkit does not ship a ninth parser; parser-level conformance belongs to `moonyaml` and `community/yaml`. |

## Adding a test

- **New lint rule:** add a positive case, a negative case, and a block-scalar
  case to `yamlkit_test.mbt` (or `conformance_test.mbt` for spec-shaped
  input), update `docs/rules.md`, and if it is safe to auto-fix, add a
  `--fix` CLI test.
- **New flag:** add a `cli_wbtest.mbt` test asserting the exit code and any
  file contents, then add one `contains` check to `scripts/smoke.sh` and a row
  to `docs/cli.md`.
- **Formatter change:** add the input to the semantic-preservation and
  idempotency lists in `conformance_test.mbt`.
- **Bug fix:** write the failing input as a test first. Multi-document data
  loss, emoji truncation, comment loss and dictionary-order bugs all have a
  named test pinning the regression.

Current counts live in the [README status](../README.mbt.md#status) and are
checked by the release checklist, not duplicated here.
