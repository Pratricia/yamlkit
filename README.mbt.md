# yamlkit

[![check](https://github.com/Pratricia/yamlkit/actions/workflows/check.yml/badge.svg)](https://github.com/Pratricia/yamlkit/actions/workflows/check.yml)

A YAML toolkit for MoonBit: lint, format, query, edit, merge, diff, schema
check and code generation, behind one small CLI and one small library.

中文说明：[README.zh-CN.md](README.zh-CN.md) · 验收对照：[docs/acceptance.md](docs/acceptance.md) · 成熟工具对标：[docs/comparison.md](docs/comparison.md) · 测试方法：[docs/testing.md](docs/testing.md) · 外部验证与压测：[docs/validation.md](docs/validation.md) · 安全说明：[SECURITY.md](SECURITY.md)

MoonBit already has eight YAML parsers. It has almost no YAML **tooling**.
`yamlkit` is the tooling: it stands on the two best parsers instead of writing
a ninth one.

## Status

- 178 unit/CLI tests and one README doctest, all passing
- `moon check --deny-warn`, `moon fmt`, `moon test` clean
- GitHub Actions: Linux, macOS and Windows
- published on mooncakes.io as `Pratricia/yamlkit@0.1.24`

## Why another YAML project

Every other configuration language in MoonBit already has its layer of tools:

| Format | Parser | Tooling |
|---|---|---|
| JSON | core `json` | [`moonjson-toolkit`](https://github.com/BigSaltyMan/moonjson-toolkit) — format, query, diff, JSONPath |
| TOML | core `@toml` | `toml_cli` — format, get, set |
| XML | `moonbit-community/xml` | `xmlfmt` |
| KDL | `lenitain/kdl` | formatter with the parser |
| HCL | `lenitain/hcl` | formatter with the parser |
| **YAML** | **eight parsers** | **no published toolkit** |

Being precise about what already exists matters, so here is every YAML CLI in
the ecosystem this project could find, and why it is not the same thing:

| Project | What it is | What it does not do |
|---|---|---|
| [`2892480843/moonyaml`](https://github.com/2892480843/moonyaml) | parser + `yj` CLI | `yj` converts YAML↔JSON; no rules, style profiles, paths, merge, diff, schema or codegen. Not published to mooncakes |
| [`wuhaiting321/moon-yaml`](https://github.com/wuhaiting321/moon-yaml) | parser + demo CLI | `format` converts to JSON/YAML/tree, `check` is syntax only, `lint` reports trailing spaces, `diff` answers identical/differ; no severities, SARIF, `--fix`, query/edit, merge, schema or codegen. September hackathon demo, not published |
| [`Gen123s/moonbit-yaml`](https://github.com/Gen123s/moonbit-yaml) | parser with a comment-preserving API | the library edits a tree; `compose-check` is a compose-shaped demo app, not a general CLI. Not published |
| [`moonbit-community/actionlint`](https://github.com/moonbit-community/actionlint) | GitHub Actions linter | checks workflow semantics, not YAML syntax, style or structure |
| [`t-ujiie-g/yxl`](https://github.com/t-ujiie-g/yxl) | YAML → `.xlsx` compiler | a spreadsheet tool that happens to read YAML |
| `MuVirus/moonfig`, `moonrockz/moon-lander-config` | typed configuration loaders | runtime config resolution, not file tooling |

So the claim is not "nothing exists"; it is that **no published package is a
YAML toolkit**, and the three CLIs above cover conversion, a demo, and one
domain. None of them can lint with severities and SARIF, format with profiles
and `--check`, address a path, merge, diff structurally, validate against a
schema, or generate types. That is the gap this project fills.

`yamlkit` **parses nothing itself**. It depends on the parsers and owns the
parts above them:

| Parser | What yamlkit takes from it | Used by |
|---|---|---|
| [`moonbitstack/moonyaml`](https://github.com/moonbitstack/moonyaml) | `Node` tree with anchors, tags, quoting and line-end comments | `fmt`, `get`, `set`, `unset`, `merge`, `diff`, `info`, `gen` |
| [`moonbit-community/yaml`](https://github.com/moonbit-community/yaml.mbt) | marked event stream (line/column for every token) | `lint` |

Neither library can do the other's job. `moonyaml` keeps some comments but not
all, so `yamlkit` adds its own pass that reattaches the rest before a rewrite;
`community/yaml` marks positions but has no rules, so `yamlkit` supplies them.
The boundary is technical, not political.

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
| `lint` | 18 rules over the text and the event stream; `--fix` repairs the safe ones |
| `fmt` | normalise layout, quoting and key order, **keeping comments**; `--diff` / `-l` dry runs |
| `get` | read the value at a path, as YAML, JSON or raw text; `--document N` |
| `set` | write the value at a path, creating what is missing; `--document N` |
| `unset` | remove a value at a path; an emptied mapping stays `{}` |
| `merge` | deep-merge single-document files; later files win |
| `diff` | structural changes, by document when the files hold streams |
| `check` | validate every document against a JSON Schema subset (text or JSON) |
| `gen` | generate MoonBit structs from a sample document; `--document N` |
| `info` | shape statistics: documents, nodes, depth (text or JSON) |
| `rules` | list the lint rules |
| `version` | print the version |

Every command takes `--help`. Errors go to stderr, results to stdout, and the
exit code is `0` clean, `1` findings or a difference, `2` bad usage or I/O.

A command that takes files also takes directories: `lint`, `fmt`, `check` and
`info` walk each directory for `*.yaml` and `*.yml`, skipping `.git`, `_build`,
`.mooncakes` and `node_modules`. That is what the CI snippets below use.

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

`--format json`, `--format sarif` and `--format github` emit the same findings
for editors, code scanning and Actions annotations. `--list-files` prints the
files a path or directory expands to without linting them. All severities
(including `info`) are shown by default; `--min-severity warning` or
`--min-severity error` and `-q` narrow the set, while `--strict` is accepted
for compatibility and keeps info findings.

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
change the profile. `--layout flow` writes a collection on one line when
every child can be inline; a collection containing a block or multi-line
scalar, or a nested standalone comment, stays in block form so its content
and comments are not dropped. Plain strings that would change meaning in
flow context (for example `a,b`) are quoted. Formatting is idempotent — a
test formats twice and compares. `--check` prints files that would change
and exits `1`; `--diff` / `-d` prints a unified diff with three lines of
context; `--list-different` / `-l` prints only the paths. All three are
read-only and exit `1` when something differs, so CI can pick the output it
wants. `-w` rewrites in place. `--debug-check` re-parses the source and the
formatted result, compares each document's resolved JSON value, and refuses to
write/print a file if formatting changed it (exit `2`). With an indent step
other than 2, a block mapping/sequence inside a sequence item is written with
the dash on its own line (`-\n    key: value`) rather than compact
`- key: value`, because the upstream emitter's compact form is only sound at
indent 2. Invalid option values (`--layout`, `--quotes`, an `--indent` outside
1–1000, an unknown `--format`) are usage errors with exit `2`.

Standalone comments are reattached to the node they sit above before the
rewrite, so they survive and move with their key when `--sort` is used. A `#`
inside a block scalar is content and is never touched. Comments inside a
multi-line flow collection are collected and written above the enclosing
key/collection, so formatting does not silently drop them (their position
inside the flow moves to the block position outside it).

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
that only has `a`. `*` matches every child in `get` (`--all` prints each
match), and `set`/`unset` apply to every child: `set 'items[*].x' 9` updates
each item and `unset 'items[*].x'` removes the key from each. Keys containing
`.`, `[`, `]`, spaces, quotes or backslashes are quoted in paths, with `\"`,
`\\`, `\n`, `\t`, `\r` escapes for double-quoted keys; `$[""]` and `""`
address an empty-string key. A path that matches nothing exits `1` rather
than pretending it read a value. `--raw` is for scalars and rejects
collections with exit `2`.

`unset` removes the leaf. A mapping left empty stays as `{}`: "empty" and
"absent" are different documents to whatever reads the file next, so the tool
does not decide that for you. An edit that would remove an anchor while an
alias `*name` still references it is refused with exit `2`, so `set`, `unset`
and `merge` never write invalid YAML; sequence indexes in `set` paths are
capped at 100000 so a typo cannot allocate an enormous padding array. A key
created by `set` is plain when safe and double-quoted otherwise (`a: b`,
`#hash`, `*star`, `true`, `1`, empty), so it cannot produce a broken mapping
line. Replacing the root with `set $ VALUE` keeps the document's leading
comments, anchors, `---` / `...` markers and tags that still apply to the new
value (a `!!map` tag is dropped if the new root is a scalar).

Editing keeps what it was not asked to change: comments, anchors, tags and
same-line trailing comments all come back. A `$` path is not involved; the
commands rewrite the tree, not the bytes.

When a document is **read** (`get`, `diff`, `check`, `gen`), YAML merge keys
are applied: `<<: *defaults` and `<<: [*a, *b]` inherit keys, explicit keys
win over merged ones, and earlier sources in a sequence win over later ones.
Quoted `"<<"` stays an ordinary key, while `fmt` and edits write `<<` and
anchors back untouched.

### Multi-document files

A stream is a normal input, not an edge case. Kubernetes manifests, CI configs
and multi-tenant files are streams.

```bash
moon run cmd/yamlkit -- set kind Ingress k8s.yaml -i              # first document
moon run cmd/yamlkit -- get metadata.name --document 1 k8s.yaml   # second
moon run cmd/yamlkit -- unset metadata.annotations --document 2 k8s.yaml -i
```

- `set` and `unset` rewrite **all** documents; only the selected one changes.
  On 0.1.2 and earlier they silently dropped every document after the first —
  that is fixed, and a test pins it.
- `--document N` is 0-based. An index past the end is a usage error (`2`), not
  an empty result.
- `diff` compares documents by position, so a change in the second document
  reads `[1].kind: ...`.
- `check` validates every document and prefixes findings with
  `document[i]` when there is more than one.
- `merge` refuses a stream with a clear message rather than merging only the
  first document. Merge is defined for one document per file.
- `fmt` formats every document and keeps the `---` separators. Leading
  comments between documents are preserved; a comment emitted before a
  document's own marker is not given a second `---`, so formatting never
  creates a phantom empty document.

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
is given, and scalars from later files win. With `--append-arrays`, an
overlay item already present in the result (compared by JSON value) is not
added again; duplicates already in the base stay as written.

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
`const`, `required`, `properties`, `patternProperties`, `additionalProperties`,
`propertyNames`, `dependentRequired`, `dependentSchemas`, `minProperties`,
`maxProperties`, `items`, `uniqueItems`, `minimum`, `maximum`, `minLength`,
`maxLength`, `minItems`, `maxItems`, `exclusiveMinimum`, `exclusiveMaximum`,
`multipleOf`, `not`, `contains` with `minContains`/`maxContains`,
`if`/`then`/`else`, `nullable`, `allOf`, `anyOf`, `oneOf`, boolean schemas
(`true` accepts everything, `false` rejects) and local `$ref`
(`#/$defs/...`, `#/definitions/...`, `#`). `--format json` prints the findings
as objects for another tool to consume.

`pattern` and `patternProperties` accept the common regular-expression subset
used by configuration schemas: literals, `.`, `^`/`$`, `[a-z]`/`[^...]`
classes, `\d`/`\w`/`\s` (and negated forms), escapes, `(...)` / `(?:...)`,
`|`, and quantifiers `*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}` (a trailing `?` is
accepted). Lookarounds, backreferences and flags are rejected, and an invalid
pattern is reported as a finding instead of passing silently. Matching uses a
Thompson NFA with a set of active states, so it runs in linear time and cannot
be driven into exponential backtracking; quantifiers are capped at 1000 and a
compiled program at 50,000 states. `format` validates `email`, `uri`, `date`,
`time`, `date-time`, `ipv4`, `ipv6`, `hostname` and `uuid`; unknown format
names are treated as annotations and do not fail.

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
| `truthy` | warning | `yes`/`no`/`on`/`off` are booleans in YAML 1.1, in keys and values |
| `octal-like` | warning | `0755` is octal in YAML 1.1 |
| `sexagesimal` | info | `1:30` is base 60 in YAML 1.1 |
| `comment-spacing` | warning | a comment starts with `#` and no space |
| `empty-lines` | warning | more than two blank lines in a row, or blank lines at the start or end |
| `hyphens` | warning | a block sequence entry has more than one space after `-` |
| `non-printable` | error | a line contains a control character YAML 1.2 forbids |
| `multi-document` | info | the stream holds more than one document |
| `parse-error` | error | the document does not parse |

Text rules never look inside block scalars: a shell script in `|` may end a
line with spaces on purpose. Documented one by one in
[`docs/rules.md`](docs/rules.md).

## Configuration

`yamlkit.yml` is itself YAML, which is a fair test of the tool, and one file
configures both `lint` and `fmt`:

```yaml
max-line-length: 100
rules:
  key-order: off
  truthy:
    level: error
    check-keys: true
  line-length:
    level: warning
    max: 80
  empty-lines:
    max: 1
    max-start: 1
  hyphens:
    max-spaces-after: 2
format:
  indent: 2
  layout: auto
  quotes: minimal
  sort: true
ignore: |
  vendor/
  **/generated.yaml
  !vendor/keep.yaml
```

Config lookup is **per target file**: `lint`, `fmt` and `check` look for
`yamlkit.yml` (or `yamlkit.yaml`, `.yamlkit.yml`, `.yamlkit.yaml`) in the
file's directory and then in each parent directory up to the filesystem root,
so one run over a monorepo applies each package's nearest config (including
different rule severities, ignore patterns and format options per file).
`--config FILE` selects one config for the whole run, and `--no-config` ignores
configuration entirely. A config file is never linted or reformatted as its
own target, and the `--schema` file is not validated as data by `check`.

A rule is set to `off`, `info`, `warning` or `error`, or to an object with
`level` plus options (`line-length.max`, `empty-lines.max/max-start/max-end`,
`hyphens.max-spaces-after`, `truthy.check-keys`, default true). `true` leaves
the default and `false` silences it. `format` keys mirror the `fmt` flags
(`indent`, `layout`, `quotes`, `sort`), and command-line flags override the
file — `--no-sort` turns off `format.sort: true` for one run.

Top-level `ignore` and `exclude` (each a newline-separated string or a list)
hold glob patterns relative to the config file's directory: `*` stays
inside a segment, `**` crosses directories, `**/` matches zero or more leading
directories, `?` is one character, `[a-z]` is a class, a trailing `/` matches
directories (their whole subtree), a leading `/` or inner `/` anchors the
pattern, and `!pattern` re-includes a path matched earlier. `--exclude GLOB`
(and its alias `--ignore GLOB`) can be repeated on `lint`, `fmt` and `check`;
CLI patterns are relative to the working directory and are applied after the
config patterns.

A config that is not valid YAML, has an unknown top-level key, an unknown
rule, an unknown rule option or `format` key, a wrong type, an unknown
severity name, an out-of-range option, an invalid `layout`/`quotes`, an
`indent` below 1, or a malformed `ignore`/`exclude` exits `2` and names the
field instead of silently running with defaults.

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
`fix_source`, `config_error` / `config_from_yaml`, `parse_path` / `get_path` /
`set_path` / `unset_path` / `select_path`, `merge_nodes`, `diff_nodes`,
`format_source`, `unified_diff`, `validate_schema`, `generate_types`, and the
`Diagnostic` renderers.

## Design notes

**Two parsers, one tool.** Lint needs positions, which only the marked event
stream provides; everything that must write YAML back needs comments and
styles, which only the tree provides. Running both is cheap next to the
alternative of re-implementing either.

**CRLF is normalised before parsing.** The event stream counts `\r\n` as two
line breaks, which shifts block-scalar line numbers by one. `lint_source`
parses a normalised copy and still reports the original file's CRLF once, so
diagnostics line up with what an editor shows.

**Comments get their own pass.** `moonyaml` keeps the block that opens a
document, a comment that follows an earlier key, and line-end comments; a
comment directly above the first key of a nested block, or between sequence
items, is parsed away. `comment.mbt` walks the source once, uses indentation
and key paths to decide which node each standalone comment belongs to, and
attaches it to that node's `before` list. Formatting then moves comments with
their keys; editing rewrites them untouched. A `#` inside a block scalar or a
multi-line quoted scalar is data and is skipped by the pass.

**Text order is lexicographic.** MoonBit's `String::compare` orders by length
before content, so `"b" > "aa"`. A key sorter built on it produced `kind`,
`spec`, `metadata`, `apiVersion`. `order.mbt` compares characters, and both
`fmt --sort` and the `key-order` rule use it.

**Every document is read.** Editing commands parse the whole stream and replace
one document, so a multi-document file cannot lose its tail. `merge` says so
when a file is a stream instead of quietly using the first document.

**`--fix` is conservative.** A fixer that guesses loses data. Only rules whose
repair is unambiguous are fixed; `truthy` and friends are reported, not
rewritten, because quoting `no` might not be what the author meant.

**Idempotency is a test, not a promise.** `fmt` run twice produces the same
bytes, and the CI job checks that formatting a checked-in example changes
nothing.

**Exit codes carry meaning.** `0` clean, `1` findings/difference, `2` usage or
I/O, so `lint` and `diff` drop into a pipeline without a wrapper.

**Untrusted input is bounded.** There is no network client, subprocess,
environment lookup or expression evaluator. Alias expansion stops after 64
hops or 10,000 visited nodes, so a "billion laughs" document cannot exhaust
memory in `get --json`, `diff --json` or `gen`. Directory walks skip
symlinks, and in-place writes refuse symlinks and non-regular files with exit
`2`. Config files are validated before use. `SECURITY.md` states the full
threat model and its limits.

## Limits

- Schema support is the subset listed above, not the full JSON Schema.
- `gen` generates one struct per mapping shape and does not merge shapes seen
  in different branches of a sequence.
- `lint` cannot see problems that need type knowledge (`port: "not a number"`),
  which is what `check --schema` is for.
- `fmt` leaves documents without `---` alone; `lint --fix` is what adds one.
- An edit drops a comment that sits after the last node of a document
  (`fmt` keeps it), and a comment inside a multi-line flow collection is
  moved above the enclosing key/collection rather than kept inside the flow.
- There is no input-size or timeout limit; deeply nested or very large input
  can still consume parser memory and CPU. In-place writes are direct, not
  atomic (the current file API has no rename).
- `merge` is defined for single-document files; it refuses a stream.
- No language server. That is a separate project, and pretending otherwise
  would be a promise this repository does not keep.

## Project layout

```text
yamlkit/
  cli.mbt            argument parsing, subcommands, config file, exit codes
  diagnostic.mbt     severity, text/JSON/SARIF rendering
  unidiff.mbt        unified diff for `fmt --diff`
  lint.mbt           rules, event-stream walker, fixer
  format.mbt         normalising formatter
  comment.mbt        reattaches standalone comments to their nodes
  order.mbt          lexicographic string order
  path.mbt           path grammar
  node_ops.mbt       get/set/unset/merge/diff/stats, alias and merge-key resolution
  ignore.mbt         path normalisation, glob matching, ignore rules, config discovery
  stream.mbt         parse/emit/replace documents in a stream
  schema.mbt         JSON Schema subset
  regex.mbt          linear-time regex engine for schema pattern keywords
  schema_format.mbt  format validators (email, uri, date/time, ip, host, uuid)
  gen.mbt            MoonBit type generation
  yamlkit_test.mbt   library tests
  conformance_test.mbt  spec-shaped properties: semantic preservation, limits
  ignore_wbtest.mbt  path/glob/ignore-rule and config-discovery unit tests
  regex_wbtest.mbt   regex parser/NFA tests including hostile patterns
  comment_wbtest.mbt block-scalar scanner and parser-safe-copy unit tests
  cli_wbtest.mbt     CLI tests: exit codes and files written
  bench/             MoonBit benchmark runner and large-fixture generator
  cmd/yamlkit/       the executable
  examples/          inputs used by the docs and the CI smoke test
  docs/rules.md      one section per lint rule
  docs/cli.md        every flag
  docs/design.md     layers, data flow, contracts, limits
  docs/comparison.md what mature YAML tools do and what yamlkit adopted
  docs/testing.md    test groups and how they map to mature YAML tools
  docs/validation.md YAML Test Suite, PyYAML corpus and large stress evidence
  docs/acceptance.md how each acceptance criterion is evidenced
  SECURITY.md        threat model, resource limits, reporting a vulnerability
  THIRD_PARTY.md     dependency licences and how they are used
  README.zh-CN.md    Chinese overview and quick start
  scripts/           README sync, end-to-end smoke and non-small stress checks
```

## Testing

```bash
moon check --deny-warn
moon fmt && git diff --exit-code
moon test --target wasm
```

The suite covers each rule, the block-scalar exemption and line ranges, CRLF
handling, path parsing (including quoted keys with escapes, empty keys and
wildcards), every mutation, merge semantics, diff operations (including
document positions), formatting (including a double-format idempotency check,
flow-safe fallback and key ordering), comment reattachment and trailing
comments, multi-document editing and leading comments, directory expansion,
schema validation (including null enums and Unicode code-point lengths), code
generation (including colliding names and top-level sequences), unified diff
(context, insertion, deletion, missing final newline), format configuration,
CLI/config validation, dangling-alias guards, sequence-index bounds, quoted
keys in `key-order`, quoting of newly created keys, root-metadata preservation,
comments inside multi-line flow collections, YAML merge keys, ignore/exclude
globs and per-target upward config discovery (different configs in one run),
regex/schema pattern, format, patternProperties and propertyNames validation,
alias-safe array de-duping in merge, `fmt --debug-check` semantic guarding,
schema boolean schemas, `if`/`then`/`else`, dependencies and bounded
`contains`, non-2 indent nested blocks, verbatim tags and explicit-key
comments, GitHub annotations and the renderers. `docs/validation.md` records
the external YAML Test Suite run (406 cases), a 120-document × 3-profile
PyYAML corpus and the non-small bench/stress workloads (20,000-key mappings,
30,000-item sequences, 10,000 comments, 1,000 documents).
`conformance_test.mbt` adds property-style checks over a YAML-shape corpus:
formatting preserves the JSON value, formatting is idempotent across
profiles, control characters are reported, alias bombs and deep alias chains
stay bounded, and per-rule config options behave. `docs/testing.md` explains
the groups and how to add a test.

A second group drives the CLI itself — `run` with real argument arrays — and
asserts the exit codes (`0` clean, `1` findings/difference, `2` misuse) and the
files it writes, including `lint --fix`, `fmt -w`, `set -i`, `unset -i` and
`--document`. `scripts/smoke.sh` does the same against a real binary, so the
shell path is tested too; `scripts/stress.sh` runs the same commands on
non-small generated fixtures (20k keys, 30k sequence items, 10k comments,
4k records at indent 4, etc.) and is part of the native CI job. External
validation and timings are in [`docs/validation.md`](docs/validation.md).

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

### Ecosystem audit

Method (2026-12-11): the full mooncakes.io registry — 4,379 modules — was
downloaded and filtered on name, description and keywords for YAML and
config-file tooling; GitHub repository search was run for `yaml moonbit`,
`yml moonbit`, `topic:moonbit`, `yamlfmt`, `yaml-lint`, `yq`, `yaml language
server` and `yaml editor`; and the `moonbit-community`, `moonbitstack` and
`moonbitlang` organisations (367 + 101 + 94 repositories) were listed whole.
Every YAML-related project found is in the table above. None is a published
YAML toolkit.

What only `yamlkit` does in this ecosystem:

- lint with 18 rules, severities, per-rule options in a checked YAML config
  file, text/JSON/SARIF/GitHub output, `--list-files` and a conservative
  `--fix`
- format with indent / layout / quoting / key-sort profiles, `--check`,
  `--diff` and `--list-different`, idempotency, and standalone comments
  reattached — the underlying parser drops comments the formatter still has
  to keep
- path query and edit that preserve every other document in a multi-document
  stream, plus structural diff by document position
- schema validation and MoonBit type generation in the same binary

Those four are not combinations of what `yj`, the `moon-yaml` demo CLI or
`compose-check` provide; each of them stops before the first item.

### Why this is not a duplicate

There are eight YAML parsers and three small CLIs in the ecosystem, and this
project duplicates none of them:

- `2892480843/moonyaml`'s `yj` is a converter; it has no lint, format, query,
  merge, diff, schema or codegen.
- `wuhaiting321/moon-yaml`'s CLI is a September demo: syntax check, conversion,
  one trailing-space rule, and an identical/differ diff. No severities, SARIF,
  `--fix`, style profiles, paths, merge, schema or codegen. Not published.
- `Gen123s/moonbit-yaml` is a library with a comment-preserving editor and a
  compose-shaped demo; there is no general CLI and it is not published.
- `moonbit-community/actionlint` lints GitHub Actions semantics, not YAML.

This project adds no parser: `moonbitstack/moonyaml` and
`moonbit-community/yaml` remain the parsers, and `yamlkit` depends on both. Its
scope is comparable to `moonjson-toolkit` for JSON, `toml_cli` for TOML and
`xmlfmt` for XML — each coexists with its parser rather than replacing it.
Nothing here can be merged into either parser without turning that parser into
a toolkit, which is the split those projects chose not to make.

### Scope

In: 18 lint rules with text/JSON/SARIF/GitHub output, per-rule options
(`line-length`, `empty-lines`, `hyphens`, `truthy`), strict config validation,
`--list-files`, `--no-config`, `--fix` and ignore/exclude globs; formatting
with indent/layout/quoting/key-sort profiles plus `--check`, `--diff` and
`--list-different` read-only modes; shared `yamlkit.yml` configuration with
per-target upward discovery (monorepo-aware) and CLI override; YAML merge-key
resolution for reads;
a comment reattachment pass so standalone
comments survive rewrites and move with sorted keys; path-based get, set,
unset with wildcards and `--document`; whole-stream editing that never drops a
document; deep merge (array de-duping is alias-safe); structural diff (text
and JSON, by document); schema check over a practical JSON Schema subset with
linear-time regex patterns and common `format` checks; MoonBit code
generation; shape statistics; bounded alias expansion, symlink-safe writes, a
security policy, property-based conformance tests and CI on three operating
systems.

Out: a new YAML parser, a language server, full JSON Schema, a general YAML
1.1 schema (merge keys `<<` are resolved when values are read; other
1.1-only coercions are not).

### Verification

- `moon check --deny-warn`, `moon fmt` clean; 195 tests plus a README doctest, 196 in total.
- External validation and non-small stress evidence: `docs/validation.md`
  (406-case YAML Test Suite audit, 360-run randomized PyYAML corpus, 20k-key /
  30k-item / 10k-comment / 1k-document / indent-4 record fixtures via
  `bench/` and `scripts/stress.sh`, plus four claim-vs-behaviour adversarial
  audits: 30 groups / 592 checks, 100 groups / 1,348 checks, 100 groups /
  1,455 checks and 1,000 groups / 3,380 checks).
- `examples/` are exercised by the CI smoke test: lint, `--fix`, format
  idempotency, get/set/merge/diff/check/gen; the smoke script also checks
  symlink refusal, control characters, per-rule config, invalid config and
  invalid option values, flow layout with block scalars, merge keys, upward
  config discovery with ignore patterns, schema pattern/format/patternProperties
  and BOM fixing. `cli_wbtest.mbt` also runs two packages with different
  configs in one `lint`/`fmt` invocation.
- CI runs on Linux, macOS and Windows, plus a native binary job, with
  read-only token permissions and SHA-pinned actions.
- Every feature above is reachable from the CLI shown in this README.
- Security and testing notes: `SECURITY.md`, `docs/testing.md`.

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
| 03 runnable | `moon run cmd/yamlkit --target wasm -- --help`, `examples/`, 196 tests, CI, stress fixtures |
| 04 substantial addition | new published toolkit; the three existing YAML CLIs convert, demo or check one domain (table above) |
| 05 licence and provenance | Apache-2.0; dependencies `moonyaml` (Apache-2.0) and `moonbit-community/yaml` (MIT) used as libraries, not copied |
| 06 explainable by AI | README, `docs/rules.md`, `docs/cli.md`, `docs/design.md`, `docs/comparison.md`, `docs/testing.md`, `SECURITY.md` and `#proposal` above |

## License

Apache-2.0. See [LICENSE](LICENSE).

Dependencies: [`moonbitstack/moonyaml`](https://github.com/moonbitstack/moonyaml)
(Apache-2.0), [`moonbit-community/yaml`](https://github.com/moonbit-community/yaml.mbt)
(MIT), `moonbitlang/x` (Apache-2.0).
