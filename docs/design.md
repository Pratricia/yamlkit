# Design

This document explains how `yamlkit` is put together, why it depends on two
parsers instead of writing one, and which contracts the code is held to. The
user-facing description is in the [README](../README.mbt.md); this is the
reasoning behind it.

## Layers

```text
             +-------------------------------+
  YAML text  |  moonbit-community/yaml       |  marked event stream
             |  (line + column per token)    |
             +---------------+---------------+
                             |  lint rules, text rules
                             v
             +-------------------------------+
             |  yamlkit core                 |  Diagnostic, LintSummary
             |                               |  fix_source
             +-------------------------------+

             +-------------------------------+
  YAML text  |  moonbitstack/moonyaml        |  Node tree with comments,
             |  (kind, style, before/after)  |
             +---------------+---------------+
                             |  format, query, edit, merge, diff, gen
                             v
             +-------------------------------+
             |  yamlkit core                 |  Node -> Node, Node -> text
             +---------------+---------------+
                             |
                             v
             +-------------------------------+
             |  cli.mbt                      |  argv -> exit code
             +-------------------------------+
```

Two independent paths on purpose. A lint pass never builds a `Node`; a rewrite
never touches the event stream. Each path uses the library that is actually
good at that job.

### Why not one parser

`moonyaml` keeps what a formatter needs (comments, quoting style, anchors,
tags) but does not report positions. `moonbit-community/yaml` reports
positions but throws away style and comments on the way to JSON. Making either
one do both would mean forking it, and a fork would be a ninth YAML parser —
the exact duplication this project exists to avoid.

The split also keeps the dependency footprint honest: `lint` users get the
event-stream parser, everything else gets the tree, and both are already
published and tested by their authors.

### Why not a language server

An LSP needs a long-lived process, incremental document sync and a protocol
implementation. `mizchi/lsp` is not mature enough to carry that, and a broken
LSP is worse than no LSP: editors trust it. `lint --format json` and
`--format sarif` give editors the same information through formats that are
already standard. This is a scope cut, and it is stated in the README rather
than hidden.

## Modules

| File | Responsibility | Depends on |
|---|---|---|
| `diagnostic.mbt` | `Severity`, `Diagnostic`, sorting, text/JSON/SARIF | core |
| `unidiff.mbt` | line split, LCS edit script, unified diff for `fmt --diff` | core |
| `lint.mbt` | rule catalog, event-stream walker, text rules, `fix_source` | `community/yaml` |
| `path.mbt` | path grammar: keys, indexes, quoted keys, `*`, `$` | core |
| `node_ops.mbt` | `select/get/set/unset`, `merge`, `diff`, stats, JSON projection, alias and merge-key resolution | `moonyaml` |
| `ignore.mbt` | path normalisation, glob matching, ignore-pattern decisions, config discovery | core, `x/fs` |
| `format.mbt` | normalising rewrite of a tree, stream assembly | `moonyaml` |
| `comment.mbt` | reattaches standalone comments to the nodes they describe | `moonyaml`, `community/yaml` |
| `order.mbt` | lexicographic string order | core |
| `stream.mbt` | parse/emit/replace documents in a multi-document stream | `moonyaml` |
| `schema.mbt` | JSON Schema subset over `@json.Json` | core `json`, `regex.mbt`, `schema_format.mbt` |
| `regex.mbt` | Thompson-NFA regex engine for `pattern` / `patternProperties` | core |
| `schema_format.mbt` | `format` validators (email, uri, date/time, ip, host, uuid) | core |
| `gen.mbt` | MoonBit struct inference from a sample tree | `moonyaml` |
| `cli.mbt` | argument parsing, subcommands, `yamlkit.yml` parsing and validation, output renderers (text/JSON/SARIF/GitHub), symlink-safe writes, exit codes | all of the above |
| `cmd/yamlkit/main.mbt` | `@env.args()` → `run` → `@env.exit` | `cli.mbt` |

The executable holds no logic. Every command is a function of
`(argv, files) -> stdout, stderr, exit code` that a test can call directly;
`cmd/yamlkit/main.mbt` is twelve lines.

## Data flow

### Lint

1. `to_lf` normalises CRLF. The event stream counts `\r\n` as two line breaks,
   which would shift block-scalar line numbers by one.
2. `@yamlc.Parser::Parser` walks the document and calls `Linter::on_event`
   with a marker for every token. The walker keeps a stack of frames (is this
   a mapping? which keys were seen? is the next scalar a key?) and records
   what rules need.
3. `lint_text` reads the raw lines for whitespace, width, comments, line
   endings and the document marker. Lines inside block scalars are skipped:
   they are data, not YAML, and a shell script may legitimately end a line
   with spaces.
4. Diagnostics are sorted by file, line, column. `crlf` is reported against
   the original file, not the normalised copy.

Block-scalar line ranges are derived from the source after parsing, not from
the newline count of the scalar's value. Folded scalars join source lines and
clip mode reports a trailing newline, so counting `\n` in the value marked
the line *after* a block scalar as content and could miss later folded lines.
The shared `block_scalar_lines_from_starts` finds the header, works out the
content indent (including an explicit `|2`/`>2` indicator), and marks source
lines until indentation drops. Both the linter and the comment pass use it,
so a `b: 1` after a literal scalar is still linted and comments after a block
scalar are neither dropped nor duplicated.

A parse failure is one `parse-error` diagnostic carrying the parser's message
and position; the text pass still runs, so a file with one typo gets one
error rather than silence.

### Rewrite

1. `@yaml.parse_all` builds trees; `format_node` rewrites containers to the
   requested layout, sorts pairs when asked, and adjusts quoting style. Keys
   are left alone — sorting is the reason to touch a key, not quoting.
2. The tree is emitted by `moonyaml`, which writes back comments, anchors and
   tags it stored on the nodes.
3. `format_source` re-attaches full-line comments that sit after the last
   node, because they have nothing to attach to in the tree.

Flow layout uses `flow_safe` before turning a collection inline. The emitter
writes `[]` when an inline collection contains a node that needs its own
lines (a block scalar, a multi-line scalar, or a nested comment), so those
collections stay in block form and safe plain scalars that would become flow
syntax (for example `a,b`) are quoted. Trailing comments are appended only
when the emitted body does not already end with those exact lines, and lines
inside block scalars are excluded when collecting them.

Comments inside a multi-line flow collection are parsed away by `moonyaml`.
`scan_flow_line` follows bracket depth and quote state across those lines and
collects both standalone and line-end comments; they are attached to the
enclosing key/collection and emitted above it, so formatting cannot silently
drop them. The collection keeps its flow form when the comments sit on an
enclosing key; a comment attached inside a sequence item keeps that item
block so the comment stays above it.

Mutation commands (`set`, `unset`, `merge`) build a new tree from the old one
and re-emit. They never patch text, so the result is always valid YAML. A
collection that becomes empty through an edit is marked flow so it prints as
`{}` or `[]`, never as an over-indented placeholder inside a sequence entry.
`set` and `unset` apply wildcard segments to every child; a trailing wildcard
replaces every child or empties the collection. A key created by `set` goes
through `new_key_node`: plain only for identifier-like safe names, otherwise
double-quoted, so `set 'root."a: b"' v` cannot emit a broken `a: b: v` line.
Setting the root (`$`) uses `keep_root_meta`, preserving document comments,
anchors, tags and `---`/`...` markers.

## Contracts

These are enforced by tests, not by convention.

### Exit codes

| Code | Meaning |
|---|---|
| `0` | clean; or the expected result was produced |
| `1` | findings, difference, or a path with no value |
| `2` | misuse, unreadable file, unwritable file |

`2` exists so a typo in a CI job does not look like a lint failure.

### Idempotency

`fmt` applied twice produces identical bytes. A unit test formats a document
with quotes and sorting, then formats the output again, and CI runs `--check`
against the examples. A formatter that oscillates breaks every pre-commit hook
that uses it.

### `--fix` is conservative

`fix_source` applies only repairs with exactly one sensible result:

| Rule | Repair |
|---|---|
| `trailing-spaces` | delete trailing whitespace, outside block scalars |
| `final-newline` | add one `\n` |
| `crlf` | rewrite with LF |
| `document-start` | insert `---` before the first content |
| `comment-spacing` | insert one space after `#` |

`truthy`, `octal-like` and `sexagesimal` are reported, never rewritten:
quoting `no` may change what a downstream tool reads, and the author is the
only one who knows the intent.

### Comments and style survive

`moonyaml` keeps the block that opens a document, a comment after an earlier
key, and line-end comments; it drops a comment that sits directly above the
first key of a nested block and comments between sequence items. `comment.mbt`
walks the source with an indentation stack, computes the key or index path the
next content line will have, and attaches the comment to that node's `before`
list. Formatting and editing then carry it along; because it is attached to the
key, `--sort` moves the comment with the key instead of leaving it behind.

A `#` inside a block scalar is data. `block_scalar_lines` collects those line
numbers from the marked event stream and the pass skips them.

### Documents are preserved

Commands that edit parse every document, replace the selected one with
`replace_document`, and emit the stream with `---` separators. The default is
document 0; `--document N` selects another; an index past the end is a usage
error. `merge` is the exception: it refuses a stream rather than merging the
first document and dropping the rest. `emit_stream` checks for a `---`
marker after leading comment lines, not only at the first byte; a document
whose leading comment was emitted before its own marker used to receive a
second marker and become an empty document. The untouched documents are
re-emitted from their parsed trees as well, so their values, comments and
markers are preserved while whitespace may be normalised; edits rewrite the
tree, not the original bytes.

Edits check `dangling_aliases` before writing: if `set`, `unset` or `merge`
would remove an anchor while an alias still references it, the command exits
`2` and leaves the file unchanged. Sequence indexes in `set` paths are capped
at 100000 so a typo cannot allocate an enormous padding array.

### Ordering

MoonBit's `String::compare` is not lexicographic: `"b" > "aa"`. `order.mbt`
compares characters and a shorter prefix first, and `fmt --sort`, `key-order`
and diagnostic sorting use it. Before that fix, sorting the keys of a
Kubernetes manifest produced `kind, spec, metadata, apiVersion`.

### Paths

`a.b[0]."x.y"` is a key `a`, key `b`, index `0`, key `x.y`. Double-quoted
keys decode `\n`, `\t`, `\r`, `\"` and `\\`; single-quoted keys use YAML's
`''` escape. `path_to_string` escapes the same characters so a path printed
by `diff` or passed to `get` round-trips. `*` matches every child of a
container (`set`/`unset` apply it to every child), `$` is the document.
`$[""]` and `""` address an empty-string key. A path without a wildcard
resolves to exactly one value or nothing; `get` exits `1` for nothing.

### Schema values

`minLength`/`maxLength` count Unicode code points, not UTF-16 code units, so
an emoji is one character. `enum` checks null like any other value: null
matches only when `null` is in the allowed list (or `nullable: true` is set).
`exclusiveMinimum`/`exclusiveMaximum` are strict numeric bounds, `multipleOf`
accepts a small floating-point tolerance around integers, `not` inverts a
subschema and `contains` counts matching array items against
`minContains`/`maxContains` (default minimum 1, `minContains: 0` permits zero).
Boolean schemas are handled at the top of `validate_at`: `true` accepts, and
`false` reports "value is not allowed by schema", so `properties: {x: false}`,
`items: false` and `not: false` follow the spec instead of being silently
treated as `{}`. `if` validates its subschema into a throwaway issue list and
applies `then` or `else` accordingly; `then`/`else` without `if` are ignored.
On objects, `dependentRequired` checks required sibling keys when a trigger key
is present, and `dependentSchemas` validates the whole object against a
subschema under the same condition.
Diagnostic JSON/SARIF escaping covers every U+0000–U+001F character, not only
newline, carriage return and tab.

`truthy` checks both keys and values by default; `truthy.check-keys: false`
restores the old value-only behavior for files that use unquoted `on:` keys.

### Schema patterns and formats

`pattern`, `patternProperties` and `propertyNames` are evaluated in `regex.mbt`
instead of a third-party regex dependency. The parser builds a small AST
(literals, `.`, anchors, classes/ranges, escapes, `\d`/`\w`/`\s`, groups,
alternation, bounded/unbounded repetition) and compiles it to a Thompson NFA in
`regex_compile_node`. Quantifiers above 1000 and programs above 50,000
instructions are rejected at compile time, so nested counted repetitions such
as `(a{1000}){1000}` fail cleanly instead of allocating. `regex_matches`
simulates a set of active states and injects the start state at each text
position (unanchored search), which is O(text length × program size) and has no
backtracking stack, so classic catastrophic shapes like `^(a+)+$` stay linear.
Unsupported constructs (lookarounds, backreferences, inline flags) make the
schema pattern invalid, and `validate_schema` reports that as a finding rather
than silently treating the value as valid. `propertyNames` validates every key
as a string; `patternProperties` runs each matching subschema and counts as
known for `additionalProperties`, which only fires when neither `properties`
nor any matching pattern covers a key.

Format helpers live in `schema_format.mbt`: `email`, `uri`,
`date`, `time`, `date-time`, `ipv4`, `ipv6`, `hostname` and `uuid`. They parse
characters directly (no regex dependency, no locale), validate calendar dates
including leap years and RFC 3339 offsets, reject non-ASCII in byte-oriented
addresses before slicing, and treat unknown format names as annotations. The
JSON Schema `format` keyword is annotation-only in several drafts, so rejecting
unknown names would make valid schemas fail; the known set is checked
practically and documented in `docs/cli.md`.

### Alias-safe array de-duping

`merge --append-arrays` compares items with `node_structurally_equal` rather
than `Node::to_json`. JSON conversion of a raw tree can follow anchors inside
an item; a chained anchor item could therefore expand for a long time during a
simple duplicate check. Structural equality compares kinds, scalars, alias
names, sequences and mappings (order-independent for mappings) directly and
never expands aliases. CLI numeric options are bounded as well: `--indent`
must be 1–1000 (or 0–1000 for JSON output) and `parse_int_strict` rejects
magnitudes that would wrap Int32 before allocation.

### Diagnostics

`file:line:column: [severity] rule: message` is the text form; the JSON, SARIF
and GitHub forms carry the same fields. Line and column are 1-based, matching
what editors show. The GitHub renderer escapes `%`, `\r` and `\n` in messages
and `:`, `,` in file properties, following the workflow-command escaping
rules, so a path or message cannot split an annotation.

### Parser-safe event input and non-2 indentation

The `community/yaml` event parser has two input-triggered loops in 0.0.10:
non-empty verbatim tags (`!<...>`) exhaust memory and a comment on a bare
`?` explicit-key line hangs. `parser_safe_source` in `comment.mbt` builds a
same-width copy for lint only: verbatim tags become `!x` plus padding spaces,
and only bare `? #` comments are blanked to spaces. Quoted scalars and block
scalar content are untouched, and other comments stay so invalid comment
placements are still rejected. Block-scalar line ranges are found by a pure
lexical scanner (`block_scalar_lines`) instead of calling the event parser, so
document-tree commands never touch that upstream loop.

Comment attachment also tracks block-context quote state across physical lines
and bare `-` sequence items. Lines inside a multi-line quoted scalar are data
even when they start with `#`, and comments under a non-compact `-\n  key:
value` item stay attached to that item's keys (which keeps the comment output
idempotent when sorting forces the non-compact form).

The `moonyaml` emitter in 0.2.2/0.2.4 writes a nested block mapping/sequence
inside a sequence item inline and pads its continuation lines with the indent
step, which is only correct when the step is 2. For a non-2 indent,
`mark_compact_sequence_items` gives such items a temporary internal tag so the
emitter takes its non-compact branch (dash on its own line), and the tag is
stripped from the emitted text. Output stays valid, semantic-preserving and
idempotent; `conformance_test.mbt` covers indents 3 and 4.

### Large-input performance

Non-small workloads are part of the test surface (`bench/`, `scripts/stress.sh`,
`docs/validation.md`). Three quadratic paths found by them were replaced:
`sort_pairs` is a stable merge sort (a 20,000-key sort dropped from minutes to
seconds); `attach_comments` groups all comments into a `CommentTrie` and walks
the document once (10,000 commented keys went from ~13 s to ~1 s CLI); and
`merge_nodes` / `diff_walk` build `Map[String, Int32]` key indexes instead of
linear `find_pair` lookups per key.

### Escaping, alias-safe sorting and duplicate comments

The upstream emitter escapes C0 controls but writes DEL, C1 controls, CR and
the YAML 1.1 line-break characters NEL/U+2028/U+2029 raw. `format_source` /
`emit_stream` force any scalar (keys included) containing those characters to
double-quoted style. NEL/LS/PS are replaced by document-unique private-use
placeholders before emission so the emitter's line wrapper cannot split them,
then every raw control or placeholder is turned into `\xNN`/`\uNNNN` after
emission. The output is valid YAML and reads back to the same value in yamlkit
and PyYAML.

`fmt --sort` collects the anchor and alias names of each root mapping pair.
If sorted pair order would put an alias before an anchor defined in a sibling
pair of the same mapping, that mapping keeps its input order; nested mappings
still sort when their own order is safe. JSON comparisons in `diff`,
`fmt --debug-check` and merge de-duplication use `json_equal`, which treats
NaN as equal to NaN so `.nan` is stable rather than a perpetual change.

Comment ownership is reconstructed by the lexical scan rather than trusting
the upstream parser's leading-comment block, because that parser copies
comments from an empty document into both neighbouring documents. Empty-doc
comments stay with the empty doc; duplicate mapping keys apply a path's
comments once to the first occurrence that does not already carry them, so
repeated formatting cannot duplicate comments.

### Comment ownership and output safety (0.1.24)

`to_yaml` / `emit_stream` are the single emission path for `fmt`, `get --yaml`,
`set`, `unset` and `merge`, so control-character escaping and shebang
restoration apply everywhere. The temporary compact-break tag is chosen from
text absent in the document, so it cannot collide with user data. The lexical
comment scanner also records inline comments on block-scalar headers, empty
`key:` values, sequence dashes/empty entries, property-only lines and `---`
markers, and ignores colons inside flow braces when deciding whether a line is
a mapping pair. Empty documents emit their leading comments after their own
marker; marker-less first documents insert a synthetic marker after their
leading comments, keeping repeated formatting byte-identical. Shebang comments
(`#!...`) are restored from the source after emission because the YAML writer
would otherwise insert a space after `#`.

The linter distinguishes real YAML structure from scalar data: `tabs`,
`comment-spacing` and `hyphens` skip continuation lines of multi-line quoted
scalars, `hyphens` requires a node starting on the line (except in the text
pass after a `parse-error`, where parser events are incomplete), and the event
parser gets a copy with tabs in quoted-scalar separation masked. `--fix` trims
only ASCII space/tab so NBSP data survives. Regex compilation rejects any
ASCII letter/digit escape outside the documented subset (`\d\D\w\W\s\S`,
`\n\r\t\f\v` and escaped punctuation). `gen` escapes the full reserved-word
list and built-in type names with a trailing `_`. Schema comparisons use
`json_equal` (NaN total equality) and `integer` requires a finite number.
Malformed path suffixes are rejected by `parse_path`; mixed command-line
`--exclude` / `--ignore` patterns keep their order for last-match-wins.

### Formatting safety check

`fmt --debug-check` compares the resolved JSON projection of each document
before and after formatting (`format_preserves_value`, in `cli.mbt`). Parsing
uses `parse_documents` and `resolve_aliases`, so anchors, merge keys and
multi-document streams are compared the way a reader sees them. If the
document count or any value differs, the file is reported on stderr, marked
failed (exit `2`), and neither written nor printed; other files still run. This
is the runtime counterpart of the conformance property test that formats a
corpus and compares JSON values, and mirrors Prettier's `--debug-check`.

### Read-only formatting modes

`fmt --check`, `--diff` and `--list-different` share one path: compute the
formatted text, compare it with the input, report and set the exit code; they
never call `write_source`. `--diff` prints a standard unified diff with three
lines of context from `unidiff.mbt`. The edit script is an LCS table; inputs
over four million cells degrade to a whole-file delete/add pair, which is
still a valid unified diff. The output is not coloured, so it pastes cleanly
into CI logs and patches.

### Configuration precedence

`lint`, `fmt` and `check` resolve configuration per target file through
`config_for_target`: `--no-config` turns configuration off; otherwise
`--config FILE` wins for every file; otherwise the target path is made
absolute and `discover_config_from` walks from its directory to the filesystem
root looking for `yamlkit.yml`, `yamlkit.yaml`, `.yamlkit.yml`,
`.yamlkit.yaml` in each directory; otherwise defaults apply. This makes a
single run over a monorepo apply each package's nearest config, including
different rule severities, ignore patterns and format options per file.
Discovery uses only the filesystem and the lexical path helpers in `ignore.mbt`
(no environment-variable config lookup), so behavior is the same on Windows,
macOS and Linux. An explicit missing `--config` is exit `2`, while an absent
auto-discovered file is not an error. `ConfigCache` keys loaded config files by
absolute path, so a config shared by many files is read once; parsed lint
configs and format styles are cached per config path too. `cmd_lint`, `cmd_fmt`
and `cmd_check` collect `(path, config)` pairs first, skipping ignored files
and the active config file, then run using each file's own settings.

The file is checked with `config_error` before it is applied. Invalid YAML,
unknown top-level keys, unknown rules, unknown rule options or `format` keys,
wrong types, invalid severities, out-of-range options and malformed
`ignore`/`exclude` values are exit `2` with the field name. This is strict on
purpose: silently ignoring a misspelt `rulez:` or `maxx:` is how a CI check
ends up doing nothing. For `fmt`, flags override the file one field at a time,
and `--no-sort` exists so `format.sort: true` can be turned off for one
invocation.

### Ignore matching

`ignore` / `exclude` in the config and repeatable `--exclude` / `--ignore`
flags are compiled by `ignore.mbt` into a small glob language and matched
per target file against a forward-slash path relative to the pattern's base
(the directory of the config file that applies to that target for config
patterns, the working directory for CLI patterns).
Matching is a dynamic-programming pass per token, so `**` cannot backtrack
exponentially on adversarial patterns. A pattern without `/` matches any path
segment; a slash anchors it; a trailing `/` turns it into a directory prefix;
`!` re-includes; the last matching pattern wins. Config patterns run first and
CLI patterns after, so the command line can override the file. The active
config file itself and the `check --schema` file are excluded from the walk
even without an explicit pattern.

### Merge keys

`resolve_aliases` runs for reads (`get`, `diff`, `check`, `gen` and JSON
conversion). After expanding aliases within the alias budget it applies plain
`<<` keys: a mapping value contributes its keys, a sequence contributes its
mapping elements in order, explicit keys always win, and earlier sequence
sources win over later ones. A quoted `"<<"` is an ordinary key; a non-mapping
`<<` value is kept rather than dropped. `fmt` and edits do not call this pass,
so anchors and `<<` are written back exactly as the author wrote them. This is
a deliberate slice of YAML 1.1: merge keys are common in deployment configs,
while other 1.1-only coercions are left alone.

### Untrusted input and safe writes

The tool has no network client, no subprocess execution, no environment
interpolation and no expression evaluator. Two resource limits guard alias
expansion in `resolve_aliases`: at most 64 alias hops and at most 10,000
visited nodes while copying targets. A cycle is stopped by anchor name
regardless, and an alias that cannot be expanded (cycle, missing anchor,
depth or budget limit) becomes a null placeholder. Leaving the alias node in
the tree would let `moonyaml`'s `Node::to_json` expand it again through the
anchor map with no bound and exhaust memory; with the placeholder, JSON
conversion is finite. This mirrors the alias-ratio/depth limits of Go's
yaml.v3 (and therefore yamlfmt) without copying its code.

`write_source` checks `@fs.kind(path, follow_symlink=false)` before writing:
symlinks and non-regular files are refused with exit `2`. `collect_yaml`
likewise skips symlinks while walking directories. Explicit file arguments
are still read through links, because the caller named them; only mutation
through a link is refused. Writes are direct rather than atomic because the
current `moonbitlang/x/fs` API has no rename operation.

The text pass reports YAML 1.2 non-printable characters itself (`non-printable`)
because the parser used for lint accepts them; it runs on every line including
block scalars.

## Tests

| Group | What it pins down |
|---|---|
| `yamlkit_test.mbt` | every rule, block-scalar exemption, CRLF, paths, all mutations, merge, diff, formatting + idempotency + ordering, comments, multi-document editing, aliases, schema, codegen, renderers, unified diff, format config |
| `conformance_test.mbt` | semantic preservation and idempotency over a YAML-shape corpus, flow layout with block scalars/comments/commas, comments inside multi-line flow collections, trailing-comment placement, block-scalar line ranges, schema null/Unicode/bound/not/contains corners, schema boolean/if-then-else/dependencies/minContains/maxContains, schema pattern/format/patternProperties/propertyNames, truthy keys and check-keys, alias-safe array merge de-duping, YAML merge keys, unified-diff missing newline, path escaping, codegen collisions/top-level lists, wildcard edits, JSON control escaping, per-rule config and config errors |
| `cli_wbtest.mbt` | `run` with real argument arrays: exit codes and the files it writes, including `--document`, multi-document safety, `fmt --diff`/`-l`/`--config`/`--no-config`, `fmt --debug-check` semantic guard, per-target config discovery with different configs in one lint/fmt/check run, boolean-flag inline values, `--` end-of-options, bounded numeric options, ignore filtering and `--exclude` on lint/fmt/check, merge keys in get/check, unknown config keys, GitHub annotations and `--list-files` |
| `ignore_wbtest.mbt` | path normalisation/parent/relative helpers, glob star/double-star/classes, ignore anchoring/directories/negation, config validation and upward discovery, numeric config range checks |
| `regex_wbtest.mbt` | regex literals/anchors/search, classes and escapes, groups/alternation/quantifiers, invalid pattern rejection and linear behavior on hostile backtracking shapes |
| `comment_wbtest.mbt` | lexical block-scalar scanner, parser-safe verbatim-tag/comment masking, verbatim-tag and explicit-key-comment regressions |
| `bench/` + `scripts/stress.sh` | non-small generated fixtures and end-to-end stress checks; results and methodology in `docs/validation.md` |
| `README.mbt.md` | the example in the README actually compiles and passes |
| `scripts/smoke.sh` | the same commands against a real binary, in a shell, including symlink refusal |

The CLI group exists because "the library works" and "the tool works" are
different claims. `docs/testing.md` maps these groups to what mature YAML
tools test; the current numbers are in the README.

## Deliberate limits

- Schema support is a subset. Full JSON Schema is a project of its own; the
  regex subset has no lookarounds/backreferences, quantifiers above 1000 are
  rejected, and `format` checks a practical set of common formats.
- `gen` emits one struct per mapping shape; it does not unify shapes seen in
  different branches of a sequence.
- Lint cannot type-check (`port: "not a number"`); that is `check --schema`.
- `fmt` does not add `---` to a single-document file; `lint --fix` does.
- Empty mappings are not pruned by `unset`, because `{}` and absent are
  different documents downstream.
- A comment inside a multi-line flow collection is moved above the enclosing
  key/collection, not kept inside the flow.
- A comment after the last node of a document survives `fmt` but not an edit.
- Ignore patterns are evaluated per file path; they do not prune directories
  during the walk (symlinks and VCS/build directories are skipped there).
- Only YAML 1.1 merge keys (`<<`) are interpreted; the rest of the 1.1 schema
  is not applied.
- External YAML Test Suite coverage is bounded by the two upstream parsers:
  in the 0.1.20 audit 21/332 valid cases were rejected and 29/74 error cases
  were accepted by `moonyaml`; `lint` rejected 74/74 error cases. Details in
  `docs/validation.md`.
- An indent step other than 2 emits nested block collections under `-` on a
  separate line (a safe non-compact form), not compact `- key: value`.
- There is no input-size or timeout limit; parser memory and depth remain the
  upstream libraries' responsibility.
- In-place writes are not atomic (no rename in `moonbitlang/x/fs`).
