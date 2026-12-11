# yamlkit

[![check](https://github.com/Pratricia/yamlkit/actions/workflows/check.yml/badge.svg)](https://github.com/Pratricia/yamlkit/actions/workflows/check.yml)

A YAML toolkit for MoonBit: lint, format, query, edit, merge, diff, schema
check and code generation, behind one small CLI and one small library.

MoonBit already has eight YAML parsers. It has no YAML **tooling**. `yamlkit`
is the tooling: it stands on the two best parsers instead of writing a ninth
one.

## Status

- 52 unit tests and one README doctest, all passing
- `moon check --deny-warn`, `moon fmt`, `moon test` clean
- GitHub Actions: Linux, macOS and Windows
- published on mooncakes.io as `Pratricia/yamlkit@0.1.2`

## Why another YAML project

Every other configuration language in MoonBit already has its layer of tools:

| Format | Parser | Tooling |
|---|---|---|
| JSON | core `json` | [`moonjson-toolkit`](https://github.com/BigSaltyMan/moonjson-toolkit) — format, query, diff, JSONPath |
| TOML | core `@toml` | `toml_cli` — format, get, set |
| XML | `moonbit-community/xml` | `xmlfmt` |
| KDL | `lenitain/kdl` | formatter with the parser |
| HCL | `lenitain/hcl` | formatter with the parser |
| **YAML** | **eight parsers** | **nothing** |

Searches on mooncakes.io and GitHub for a YAML linter, formatter, `yq`-style
query tool, editor or language server turn up zero MoonBit results. The
`moonyaml` tree is complete but has no CLI; `moonbit-community/yaml` emits an
event stream but no diagnostics. That is exactly the shape of a missing tool
layer, not a missing parser.

So this project **parses nothing itself**. It depends on the parsers and owns
the parts above them:

| Parser | What yamlkit takes from it | Used by |
|---|---|---|
| [`moonbitstack/moonyaml`](https://github.com/moonbitstack/moonyaml) | `Node` tree that keeps comments, anchors, tags and quoting | `fmt`, `get`, `set`, `unset`, `merge`, `diff`, `info`, `gen` |
| [`moonbit-community/yaml`](https://github.com/moonbit-community/yaml.mbt) | marked event stream (line/column for every token) | `lint` |

Comments survive a rewrite because `moonyaml` stores them; lint points at real
line and column numbers because `community/yaml` marks its events. Neither
library can do the other's job, so the boundary is honest rather than
political.

## Install

As a library:

```bash
moon add Pratricia/yamlkit
```

As a command:

```bash
moon install Pratricia/yamlkit/cmd/yamlkit
```

`moon install` compiles a native binary, so it needs a C toolchain: MSVC on
Windows, gcc or clang elsewhere. On a machine without one, build for Wasm
instead — no C compiler involved:

```bash
moon build --target wasm
moonrun _build/wasm/debug/build/cmd/yamlkit/yamlkit.wasm -- --help
```

Or build it from a checkout:

```bash
moon build --target wasm
moon run cmd/yamlkit --target wasm -- --help
```

## Commands

| Command | What it does |
|---|---|
| `lint` | 15 rules over the text and the event stream; `--fix` repairs the safe ones |
| `fmt` | normalise layout, quoting and key order, **keeping comments** |
| `get` | read the value at a path, as YAML, JSON or raw text |
| `set` | write the value at a path, creating what is missing |
| `unset` | remove the value at a path (an emptied mapping stays `{}`) |
| `merge` | deep-merge documents; later files win |
| `diff` | structural changes between two documents, text or JSON |
| `check` | validate a document against a JSON Schema subset |
| `gen` | generate MoonBit structs from a sample document |
| `info` | shape statistics: documents, nodes, depth |
| `rules` | list the lint rules |
| `version` | print the version |

Every command takes `--help`. Errors go to stderr, results to stdout, and the
exit code is `0` clean, `1` findings or a difference, `2` bad usage or I/O.

### Paths

`a.b[0]."key with spaces"` addresses nested values. `[n]` indexes a sequence,
`*` matches every child, and `$` is the document itself. Keys may be quoted
when they contain `.` or `[`.

## A quick tour

Examples live in [`examples/`](examples). None of the output below is
hand-written.

### Lint

`moon run cmd/yamlkit -- lint examples/messy.yaml`:

```text
examples/messy.yaml:2:1: [warning] document-start: stream does not begin with `---`
examples/messy.yaml:9:13: [warning] octal-like: plain '0755' is an octal number in YAML 1.1; quote it or drop the leading zero
examples/messy.yaml:20:18: [warning] truthy: plain 'yes' is a boolean in YAML 1.1 and a string in 1.2; quote it to be unambiguous
examples/messy.yaml:22:18: [warning] truthy: plain 'no' is a boolean in YAML 1.1 and a string in 1.2; quote it to be unambiguous
```

`--format json` and `--format sarif` emit the same findings for editors and
code scanning. `--min-severity error`, `-q` and `--strict` narrow the set.

### Lint `--fix`

Only what cannot change meaning is rewritten: line endings, trailing spaces
outside block scalars, the final newline, `# ` before comment text and a
missing `---`. Every other rule returns with a message, on the fixed text:

```bash
moon run cmd/yamlkit -- lint --fix examples/messy.yaml
```

```text
examples/messy.yaml: fixed
examples/messy.yaml:9:13: [warning] octal-like: ...
examples/messy.yaml:20:18: [warning] truthy: ...
examples/messy.yaml:22:18: [warning] truthy: ...
```

### Format

`moon run cmd/yamlkit -- fmt --sort examples/unsorted.yaml`:

```yaml
# a small file used to show `fmt`
a:
  - one
  - two
b: 2
c:
  y: 2
  z: 1
```

`--indent 4`, `--layout block|flow|auto` and `--quotes minimal|single|double`
change the profile. Formatting is idempotent — a test formats twice and
compares. `--check` exits `1` if a file would change, which is what CI wants;
`-w` rewrites in place.

Comments attached to a value or at the end of the stream come back unchanged.

### Query and edit

```bash
moon run cmd/yamlkit -- get server.tls examples/base.yaml
moon run cmd/yamlkit -- get server examples/base.yaml --json
moon run cmd/yamlkit -- set server.port 9090 examples/base.yaml
moon run cmd/yamlkit -- unset logging.format examples/overlay.yaml
```

```yaml
enabled: false
```

```json
{
  "host": "localhost",
  "port": 8080,
  "tls": {
    "enabled": false
  }
}
```

`set` creates intermediate mappings, so `set a.b.c 1` works on a document
that only has `a`. `get --all` with a `*` wildcard prints every match, and a
path that matches nothing exits `1` rather than pretending it read a value.

`unset` removes the leaf. A mapping left empty stays as `{}`: "empty" and
"absent" are different documents to whatever reads the file next, so the tool
does not decide that for you.

### Merge

`moon run cmd/yamlkit -- merge examples/base.yaml examples/overlay.yaml`:

```yaml
---
server:
  host: localhost
  port: 9090
  tls:
    enabled: true
    ca: /etc/ssl/ca.pem
logging:
  level: debug
  format: json
```

Mappings merge recursively, sequences are replaced unless `--append-arrays`
is given, and scalars from later files win.

### Diff

`moon run cmd/yamlkit -- diff examples/base.yaml examples/overlay.yaml`:

```text
- server.host: "localhost"
~ server.port: 8080 -> 9090
~ server.tls.enabled: false -> true
+ server.tls.ca: "/etc/ssl/ca.pem"
~ logging.level: "info" -> "debug"
+ logging.format: "json"
```

`--json` produces a list of `add`/`remove`/`replace` operations with the
before and after values, ready to feed to another tool.

### Schema check

The supported subset is what configuration files use: `type`, `enum`,
`required`, `properties`, `additionalProperties`, `items`, `minimum`,
`maximum`, `minLength`, `maxLength`, `minItems`, `maxItems` and `nullable`.

`moon run cmd/yamlkit -- check --schema examples/server.schema.yaml examples/settings.bad.yaml`:

```text
examples/settings.bad.yaml: $.server.host: expected string, found number
examples/settings.bad.yaml: $.server.port: 70000 is greater than the maximum 65535
examples/settings.bad.yaml: $.server.tls: expected object, found string
examples/settings.bad.yaml: $: unknown property 'extra'
```

### Generate MoonBit types

`moon run cmd/yamlkit -- gen --name Deploy examples/deployment.yaml` writes
structs with `#derive(@json.ToJson, @json.FromJson, Debug, Eq)`, one per
mapping shape, keys turned into identifiers (`my-key` becomes `my_key`,
`type` becomes `type_`), scalars typed from their content. Pipe it into a
file and edit the names you care about.

### Info

```text
examples/deployment.yaml: documents=1 nodes=52 mappings=13 sequences=3 scalars=36 depth=9
```

## Lint rules

| Rule | Default | What it catches |
|---|---|---|
| `trailing-spaces` | warning | a line ends with a space or a tab |
| `tabs` | error | indentation uses a tab |
| `line-length` | warning | a line is over `max-line-length` |
| `final-newline` | warning | the file does not end with a newline |
| `crlf` | warning | CRLF line endings |
| `document-start` | warning | the stream does not begin with `---` |
| `empty-document` | warning | a document has no content |
| `duplicate-key` | error | a mapping repeats a key; the first line is named |
| `key-order` | off | keys are not in ascending order |
| `truthy` | warning | `yes`/`no`/`on`/`off` are booleans in YAML 1.1 |
| `octal-like` | warning | `0755` is octal in YAML 1.1 |
| `sexagesimal` | info | `1:30` is base 60 in YAML 1.1 |
| `comment-spacing` | warning | a comment starts with `#` and no space |
| `multi-document` | info | the stream holds more than one document |
| `parse-error` | error | the document does not parse |

Text rules never look inside block scalars: a shell script in `|` may end a
line with spaces on purpose. Documented one by one in
[`docs/rules.md`](docs/rules.md).

## Configuration

`yamlkit.yml` is itself YAML, which is a fair test of the tool:

```yaml
max-line-length: 100
rules:
  key-order: off
  truthy: error
  sexagesimal: off
```

Pass it with `--config yamlkit.yml`. A rule is set to `off`, `info`,
`warning` or `error`; `true` leaves the default and `false` silences it.

## In CI

```yaml
- name: Install MoonBit
  uses: moonbit-community/setup-moonbit@main

- name: Lint YAML
  run: |
    moon install Pratricia/yamlkit/cmd/yamlkit
    ~/.moon/bin/yamlkit lint --min-severity warning config/ .github/

- name: Format check
  run: ~/.moon/bin/yamlkit fmt --check --sort config/
```

SARIF output plugs into GitHub code scanning:

```yaml
- run: yamlkit lint --format sarif config/ > yamlkit.sarif
- uses: github/codeql-action/upload-sarif@v3
  with:
    sarif_file: yamlkit.sarif
```

## Using the library

```bash
moon add Pratricia/yamlkit
moon add moonbitstack/moonyaml   # only for the Node API used below
```

```mbt check
///|
test "README example" {
  let source = "---\nserver:\n  port: 8080\n"
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, summary) = @yamlkit.lint_source(config, "app.yaml", source)
  assert_eq(diagnostics.length(), 0)
  assert_eq(summary.documents, 1)
  let root = @yaml.parse(source)
  let port = @yamlkit.get_path(root, @yamlkit.parse_path("server.port"))
  assert_true(port is Some(_))
}
```

The public surface is small on purpose: `LintConfig` / `lint_source` /
`fix_source`, `parse_path` / `get_path` / `set_path` / `unset_path` /
`select_path`, `merge_nodes`, `diff_nodes`, `format_source`,
`validate_schema`, `generate_types`, and the `Diagnostic` renderers.

## Design notes

**Two parsers, one tool.** Lint needs positions, which only the marked event
stream provides; everything that must write YAML back needs comments and
styles, which only the tree provides. Running both is cheap next to the
alternative of re-implementing either.

**CRLF is normalised before parsing.** The event stream counts `\r\n` as two
line breaks, which shifts block-scalar line numbers by one. `lint_source`
parses a normalised copy and still reports the original file's CRLF once, so
diagnostics line up with what an editor shows.

**`--fix` is conservative.** A fixer that guesses loses data. Only rules whose
repair is unambiguous are fixed; `truthy` and friends are reported, not
rewritten, because quoting `no` might not be what the author meant.

**Idempotency is a test, not a promise.** `fmt` run twice produces the same
bytes, and the CI job checks that formatting a checked-in example changes
nothing.

**Exit codes carry meaning.** `0` clean, `1` findings/difference, `2` usage or
I/O, so `lint` and `diff` drop into a pipeline without a wrapper.

## Limits

- Schema support is the subset listed above, not the full JSON Schema.
- `gen` generates one struct per mapping shape and does not merge shapes seen
  in different branches of a sequence.
- `lint` cannot see problems that need type knowledge (`port: "not a number"`),
  which is what `check --schema` is for.
- `fmt` leaves documents without `---` alone; `lint --fix` is what adds one.
- No language server. That is a separate project, and pretending otherwise
  would be a promise this repository does not keep.

## Project layout

```text
yamlkit/
  cli.mbt            argument parsing, subcommands, exit codes
  diagnostic.mbt     severity, text/JSON/SARIF rendering
  lint.mbt           rules, event-stream walker, fixer
  format.mbt         normalising formatter
  path.mbt           path grammar
  node_ops.mbt       get/set/unset/merge/diff/stats
  schema.mbt         JSON Schema subset
  gen.mbt            MoonBit type generation
  yamlkit_test.mbt   library tests
  cli_wbtest.mbt     CLI tests: exit codes and files written
  cmd/yamlkit/          the executable
  examples/          inputs used by the docs and the CI smoke test
  docs/rules.md      one section per lint rule
  docs/cli.md        every flag
  docs/design.md     layers, data flow, contracts, limits
  scripts/           README sync and end-to-end smoke test
```

## Testing

```bash
moon check --deny-warn
moon fmt && git diff --exit-code
moon test --target wasm
```

The suite covers each rule, the block-scalar exemption, CRLF handling, path
parsing (including quoted keys and wildcards), every mutation, merge
semantics, diff operations, formatting (including a double-format idempotency
check), schema validation, code generation and the renderers.

A second group drives the CLI itself — `run` with real argument arrays — and
asserts the exit codes (`0` clean, `1` findings/difference, `2` misuse) and the
files it writes, including `lint --fix`, `fmt -w`, `set -i` and `unset -i`.
`scripts/smoke.sh` does the same against a real binary, so the shell path is
tested too.

## #proposal

### Basic information

- **Project**: `yamlkit` — a YAML toolkit for MoonBit
- **Repository**: <https://github.com/Pratricia/yamlkit>
- **License**: Apache-2.0
- **Category**: developer tooling / configuration

### Summary

`yamlkit` is the missing tool layer for YAML in MoonBit: a linter with SARIF
output and safe auto-fixes, a comment-preserving formatter, `yq`-style query
and edit, deep merge, structural diff, a JSON Schema subset check and MoonBit
type generation — as a library and a CLI.

### Why this is not a duplicate

There are eight YAML parsers in the ecosystem and zero YAML tools. This
project adds no parser: `moonbitstack/moonyaml` and
`moonbit-community/yaml` remain the parsers, and `yamlkit` depends on both.
Its scope is comparable to `moonjson-toolkit` for JSON, `toml_cli` for TOML
and `xmlfmt` for XML — each of which coexists with its parser rather than
replacing it. Nothing here can be merged into either parser without turning
that parser into a toolkit, which is precisely the split those projects chose
not to make.

### Scope

In: 15 lint rules with text/JSON/SARIF output and `--fix`; formatting with
indent/layout/quoting/key-sort profiles and comment retention; path-based get,
set, unset with wildcards; deep merge; structural diff (text and JSON);
schema check over a practical JSON Schema subset; MoonBit code generation;
shape statistics; a test suite and CI on three operating systems.

Out: a new YAML parser, a language server, full JSON Schema, YAML 1.1-only
features.

### Verification

- `moon check --deny-warn`, `moon fmt` clean; 52 tests plus a README doctest.
- `examples/` are exercised by the CI smoke test: lint, `--fix`, format
  idempotency, get/set/merge/diff/check/gen.
- CI runs on Linux, macOS and Windows.
- Every feature above is reachable from the CLI shown in this README.

### AI disclosure

The code, tests, documentation and commit history were written with an AI
assistant (DeepSeek through the OpenCode harness) under human direction; the
design decisions, scope cuts and review are the author's. The work does not
copy code from another project: both dependencies are used through their
published APIs, with licences recorded below.

## Review checklist

| Criterion | Where |
|---|---|
| 01 MoonBit-first | every line of implementation is MoonBit; no wrappers around another language's binary |
| 02 public repo, steady commits | <https://github.com/Pratricia/yamlkit> |
| 03 runnable | `moon run cmd/yamlkit --target wasm -- --help`, `examples/`, 53 tests, CI |
| 04 substantial addition | new project; no prior YAML tooling exists in the ecosystem |
| 05 licence and provenance | Apache-2.0; dependencies `moonyaml` (Apache-2.0) and `moonbit-community/yaml` (MIT) used as libraries, not copied |
| 06 explainable by AI | README, `docs/rules.md`, `docs/cli.md`, `docs/design.md` and `#proposal` above |

## License

Apache-2.0. See [LICENSE](LICENSE).

Dependencies: [`moonbitstack/moonyaml`](https://github.com/moonbitstack/moonyaml)
(Apache-2.0), [`moonbit-community/yaml`](https://github.com/moonbit-community/yaml.mbt)
(MIT), `moonbitlang/x` (Apache-2.0).
