# Acceptance map

This page maps each acceptance criterion of the December MoonBit hackathon to
concrete, re-runnable evidence. It is written for the reviewer who has ten
minutes and a fresh clone.

Last verified: 2026-12-25 · version 0.1.24 · 65 commits · 196 tests (195
unit/conformance/CLI + 1 README doctest)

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
| 01 MoonBit-first | Every implementation file is MoonBit (`cli.mbt`, `lint.mbt`, `format.mbt`, `comment.mbt`, `node_ops.mbt`, `ignore.mbt`, `regex.mbt`, `schema.mbt`, `schema_format.mbt`, `stream.mbt`, `gen.mbt`, `diagnostic.mbt`, `unidiff.mbt`, `order.mbt`, `path.mbt`). No wrapper around another language's binary; the CLI entry point is `cmd/yamlkit/main.mbt`. |
| 02 public repository, traceable commits | <https://github.com/Pratricia/yamlkit>, default branch `main`, 65 commits, tags `v0.1.0` … `v0.1.24`. Each release is a separate commit with its CHANGELOG entry. |
| 03 runnable | `moon run cmd/yamlkit --target wasm -- --help`; examples in `examples/`; `scripts/smoke.sh` exercises lint, `--fix`, fmt, get, set, unset, merge, diff, check, gen, info, rules, version, symlink refusal, control characters, per-rule config, invalid config, merge keys, upward config discovery and ignore patterns, schema pattern/format/patternProperties and bounded option values; library example in `examples/embed/`. |
| 04 meaningful work | New project; the ecosystem audit in the README lists every YAML CLI found (a converter, a demo, a domain checker) and the capabilities none of them has. |
| 05 open-source compliance | Apache-2.0 (`LICENSE`); dependency licences and usage in [`THIRD_PARTY.md`](../THIRD_PARTY.md); no copied source. |
| 06 explainable AI use | README `#proposal` has an AI disclosure; `docs/design.md` explains the layering, contracts and deliberate limits; `docs/rules.md` explains each rule; `docs/cli.md` explains every flag; `docs/comparison.md` explains what was learned from mature YAML tools (features, tests and security) and what was left out; `docs/testing.md` explains the test groups; `SECURITY.md` states the threat model. |

## What was built (completeness)

- **12 subcommands**: `lint`, `fmt`, `get`, `set`, `unset`, `merge`, `diff`,
  `check`, `gen`, `info`, `rules`, `version`.
- **18 lint rules** with severities, per-rule config options, validated YAML
  config, text/JSON/SARIF/GitHub output, `--list-files`, `--no-config`, and a
  conservative `--fix` that never rewrites a block scalar.
- **Formatter** with indent / layout / quoting / key-sort profiles, idempotent
  output, read-only `--check` / `--diff` / `--list-different` modes (unified
  diff with three lines of context), shared `yamlkit.yml` format options, and
  a comment pass that reattaches standalone comments to the nodes they
  describe (including after sorting).
- **Hardening**: alias expansion capped at 64 hops / 10,000 nodes, with
  unexpanded aliases neutralized to null; directory
  walks skip symlinks; in-place writes refuse symlinks and non-regular files;
  `non-printable` catches control characters the parser accepts; CI runs with
  read-only token permissions, SHA-pinned actions and Dependabot.
- **Audit fixes (0.1.10)**: flow layout preserves block scalars/comments and
  quotes flow-unsafe plain scalars; exact block-scalar line ranges; trailing
  comments place once; BOM/`%TAG` safe `lint --fix`; strict CLI/config
  validation; `set`/`unset` wildcards; schema null enum and Unicode lengths;
  unique generated struct names and top-level list codegen; one no-newline
  diff marker; JSON control-character escaping.
- **Follow-up fixes (0.1.11)**: multi-document leading comments no longer
  produce phantom empty documents; `set`/`unset`/`merge` refuse dangling
  aliases; `key-order` counts quoted keys; sequence index bounds prevent huge
  allocations and Int32 overflow.
- **Editing polish (0.1.12)**: new keys created by `set` are quoted when
  unsafe (`a: b`, `#hash`, `*star`, `true`, `1`, empty); replacing `$` keeps
  leading comments, anchors, tags and document markers.
- **Flow comment retention (0.1.13)**: comments inside multi-line flow
  collections are collected and emitted above the enclosing key/collection
  instead of being dropped; quoted `#` is not mistaken for a comment.
- **Production parity (0.1.14)**: `truthy` checks keys by default with a
  `check-keys` option; `check` adds `exclusiveMinimum`, `exclusiveMaximum`,
  `multipleOf`, `not` and `contains`.
- **Config and YAML semantics (0.1.15)**: `yamlkit.yml` / `.yamlkit.yml` is
  discovered upward from the working directory; top-level `ignore`/`exclude`
  and repeatable `--exclude`/`--ignore` filter lint/fmt/check with glob,
  directory, anchoring and `!` negation rules; the active config and
  `--schema` files are never treated as data; config validation now rejects
  unknown top-level keys, rules, options and `format` keys; reads (`get`,
  `diff`, `check`, `gen`) resolve YAML merge keys `<<` (explicit keys win,
  sequence precedence, quoted `"<<"` stays literal).
- **Schema and robustness (0.1.16)**: a dependency-free Thompson-NFA regex
  engine powers `pattern`, `patternProperties` and `propertyNames` (linear
  time, quantifier/program caps, invalid patterns reported); `format`
  validates email/uri/date/time/date-time/ipv4/ipv6/hostname/uuid; `merge
  --append-arrays` de-dupes structurally without alias expansion; boolean CLI
  flags reject inline values, `--` ends options, and oversized numeric options
  are rejected instead of wrapping or allocating huge indentation.
- **Monorepo config (0.1.17)**: `lint`, `fmt` and `check` resolve config per
  target file (nearest `yamlkit.yml` walking up from the file's directory), so
  one run uses each package's own rule severities, ignore patterns and format
  options; configs and styles are cached by absolute path, and a broken config
  for any target exits `2`.
- **Formatter safety guard (0.1.18)**: `fmt --debug-check` re-parses source
  and formatted output, resolves aliases/merge keys, and compares every
  document's JSON projection; a mismatch is reported with exit `2` and the file
  is left untouched. Covered by direct semantic-comparison assertions and CLI
  write tests.
- **Schema completeness (0.1.19)**: boolean schemas (`true`/`false`) are
  honored everywhere including `properties`/`items`/`not`; `if`/`then`/`else`,
  `dependentRequired`, `dependentSchemas` and bounded `contains`
  (`minContains`/`maxContains`, including `minContains: 0`) are validated with
  conformance and smoke tests. The CI matrix pins macOS to `macos-15` (the
  `macos-latest` macOS 26 arm64 queue had cancelled jobs without a runner).
- **External validation and non-small stress (0.1.20)**: the 406-case YAML
  Test Suite audit, a 120-document × 3-profile randomized PyYAML corpus and
  generated stress fixtures (`bench/`, `scripts/stress.sh`: 20k keys, 30k
  sequence items, 10k comments, 1k documents, 4k records at indent 4) are
  recorded in `docs/validation.md` and run in the native CI job. They found
  and fixed verbatim-tag parser crashes, a `? # comment` parser hang,
  data-changing non-2 indentation in the upstream emitter, and three
  quadratic paths (comment trie, merge sort, indexed diff/merge).
- **Claim-vs-behaviour adversarial audit (0.1.21)**: 30 groups / 592 checks
  against the documented CLI, config, schema, formatting, editing and
  security contracts. It found and fixed comments after `---` not following
  sorted keys (and `fmt --sort` not being idempotent with an explicit marker),
  `set $` losing a leading comment after `---`, and over-strict wording about
  multi-document "untouched" bytes and unresolved-alias `null` placeholders.
- **Second adversarial audit (0.1.22)**: 100 more groups / 1,348 checks over
  format syntax edges, lint rule boundaries, get/set/unset/path escapes,
  merge/diff algebra and streams, the complete schema subset, gen/info,
  config/CLI precedence and security limits. It found and fixed: single-quote
  data corruption on CR/NEL/U+2028/U+2029; invalid compact emission for a
  commented first key in a sequence item (plus bare-dash comment tracking);
  `#` lines inside multi-line quoted scalars being mistaken for comments;
  `$["a\"b"]` path escapes; fractional sexagesimals; incompatible `set $`
  root tags; single-document vs stream diff positions; BOM config files;
  `version --help`/argument handling and help-text `--in-place` aliases.
  Details in `docs/validation.md` section 6.
- **Third adversarial audit (0.1.23)**: 100 groups / 1,455 checks covering
  block/folded scalar headers, quoted/plain escapes, flow/anchors, lint rule
  and config boundaries, path escapes/wildcards/streams, merge/diff algebra,
  every schema keyword, generated-code compilation (two MoonBit projects
  built with `@json`), config discovery/validation, file I/O/security,
  resource limits, README/rules/help contracts and 100 new-seed random
  documents × 3 profiles (300 PyYAML roundtrips). It found and fixed: raw
  DEL/C1/NEL/LS/PS output (now escaped with placeholder-safe emission),
  `--sort` moving aliases above anchors, NaN inequality in diff/debug-check,
  empty-doc and duplicate-key comment duplication, `comment-spacing` column
  and fix corruption on trailing whitespace, case-variant YAML keyword keys,
  BOM schema files, `rules` stray arguments and missing help aliases.
  Details in `docs/validation.md` section 7.
- **Fourth adversarial audit (0.1.24)**: 1,000 groups / 3,380 checks covering
  formatter scalars/keys/blocks/flow/streams, comment ownership, every lint
  rule, paths/get/set/unset, merge/diff, the complete schema subset, regex and
  format validators, gen/info/config/CLI/I/O/security/limits, docs contracts
  and randomized property workflows (50 format, 25 edit, 25 merge). It found
  and fixed: raw control characters in `to_yaml` (`get --yaml`/`merge`);
  compact-break marker corrupting user data; unsupported regex escapes
  treated as literals; lint false positives on explicit empty scalars,
  `---foo`, quoted/plain scalar continuations, `--fix` deleting NBSP and
  hyphens after parse errors; partial merge sequences dropping items; `gen`
  reserved keywords/type names; schema NaN/non-finite integers; mixed CLI
  ignore-option order; `set` sequence gap padding and malformed/empty value
  quoting; comment loss on block headers/empty values/sequence dashes/directives
  and shebang, empty-doc emission and marker-less multi-doc idempotence;
  malformed path suffixes. Details in `docs/validation.md` section 8.
- **Multi-document safety**: `set`/`unset` rewrite the whole stream from the
  parsed trees, changing only the selected document's value; other documents
  keep their content, comments and markers (whitespace may normalise).
  `diff` compares by position; `check` validates every document; `merge`
  refuses a stream with a clear message.
- **Schema check**: `type`, `enum`, `const`, `required`, `properties`,
  `patternProperties`, `additionalProperties`, `propertyNames`, `minProperties`,
  `maxProperties`, `items`, `uniqueItems`, `minimum`, `maximum`,
  `exclusiveMinimum`, `exclusiveMaximum`, `multipleOf`, `not`, bounded
  `contains` (`minContains`/`maxContains`), `if`/`then`/`else`,
  `dependentRequired`, `dependentSchemas`, boolean schemas, `minLength`,
  `maxLength`, `minItems`, `maxItems`, `nullable`, `allOf`, `anyOf`, `oneOf`,
  regex `pattern`, `format` (email/uri/date/time/date-time/ipv4/ipv6/hostname/
  uuid), local `$ref`; `--format json` for tooling.
- **Code generation**: `gen` infers MoonBit structs with
  `#derive(@json.ToJson, @json.FromJson, Debug, Eq)`.
- **Robustness**: UTF-8 BOM, CRLF, emoji/astral characters, cyclic aliases and
  directory arguments are covered by tests.

## Code quality

- `moon check --deny-warn` → 0 warnings.
- `moon fmt` → no diff.
- **196 tests**: rule-by-rule lint tests, truthy keys with check-keys, blank-line and hyphen edge cases,
  control characters, block-scalar exemption and line ranges, CRLF and BOM,
  paths (quoted keys with escapes, empty keys, indexes, wildcards), every
  mutation, merge semantics, diff operations, formatting idempotency,
  semantic preservation and ordering, flow-layout safety, comment placement
  and trailing comments, comments inside multi-line flow collections,
  multi-document editing and leading comments, alias resolution plus
  bomb/depth limits and dangling-alias guards, schema keywords including null
  enums and Unicode lengths, code generation (collisions and top-level lists),
  unified diff output, format configuration and precedence, invalid config
  and CLI values, index bounds, quoted keys in `key-order`, quoting of created
  keys and root metadata, merge keys, path/glob/ignore rules and upward config
  discovery, ignore filtering with CLI `--exclude`, strict config validation
  for unknown keys/rules/options, regex/format/patternProperties schema tests,
  alias-safe merge de-duping, bounded CLI numeric options and boolean flag
  validation, per-target nested config discovery across lint/fmt/check,
  `fmt --debug-check` semantic guarding, schema conditionals/dependencies/
  boolean schemas/bounded contains, non-2 indent semantics, verbatim tags and
  explicit-key comments, comments after `---` following sorted keys, root
  replacement keeping leading comments, `--no-config`, GitHub annotations,
  renderers, line-break quote fallback, sorted sequence-item comments,
  multi-line quoted `#` data, bracketed path escapes, compatible root tags,
  fractional sexagesimals, BOM configs, `version` arguments and positional
  single-vs-stream diff, NaN equality, alias-safe sort, control/line-separator
  escaping, empty-doc and duplicate-key comment ownership, case-variant
  keyword keys, comment-spacing columns, BOM schemas and `rules`/`version`
  arguments, `to_yaml` control escaping, compact-marker data, regex
  unsupported escapes, lint empty-scalar/quote-continuation/NBSP fixes, partial
  merge sequences, malformed set-value quoting, sequence gap padding, gen
  reserved words/type names, schema NaN/non-finite integers, shebang/comment
  ownership and marker-less multi-doc idempotence, malformed paths, mixed
  ignore-option order, and a CLI group that asserts exit codes and files
  written; plus external YAML Test Suite / PyYAML audits, 30-group / 592-check,
  100-group / 1,348-check, 100-group / 1,455-check and 1,000-group / 3,380-check
  claim-vs-behaviour audits (1,230 groups / 6,775 checks total), and `bench/` +
  `scripts/stress.sh` non-small fixtures.
- **CI**: Linux/macOS/Windows wasm test matrix, a native binary job that
  installs and runs the tool, `scripts/smoke.sh`, README sync check, and
  "yamlkit lints its own workflow".
- **Independent consumer check**: a fresh project can `moon add
  Pratricia/yamlkit@0.1.24` and compile/run against it.

## MoonBit ecosystem relevance

- Depends on two ecosystem parsers instead of competing with them:
  `moonbitstack/moonyaml` (tree, comments, anchors) and
  `moonbit-community/yaml` (marked event stream). Both are used through their
  published APIs.
- Published on mooncakes.io as `Pratricia/yamlkit@0.1.24`; installable as a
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
# 06: the design, rules, comparison with mature tools and security policy
less docs/design.md docs/rules.md docs/comparison.md docs/testing.md SECURITY.md
```
