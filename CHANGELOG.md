# Changelog

## 0.1.24 — 2026-12-25

Fourth adversarial audit (1,000 groups, 3,380 checks) covering formatter
core/key/block/flow/stream edges, comment ownership, all lint rules,
path/get/set/unset, merge/diff, the whole schema subset, regex and format
validators, gen/info/config/CLI/I/O/security/limits, docs contracts and 100
randomized property workflows:

- **`to_yaml` now escapes control characters too.** `get --yaml`, `merge` and
  the library helper used raw `@yaml.emit`, so DEL/C1/NEL/U+2028/U+2029 could
  produce invalid or altered output. They now go through safe stream emission.
- **Internal compact-break tag cannot collide with user data.** `fmt` at a
  non-2 indent (or with compact comments) stripped the fixed marker string
  from values containing it; the marker is now chosen absent from the
  document.
- **Unsupported regex escapes are rejected instead of treated as literals.**
  `\1`, `\b`, `\xNN`, `\uNNNN`, `\p{...}`, `\k<...>` and similar now report an
  invalid pattern (the documented subset has no backreferences/boundaries).
- **Lint false positives/negatives fixed.**
  - explicit empty scalars (`""`, `''`, empty block scalar) at the root are
    content, not an `empty-document`;
  - `---foo` is not accepted as a `document-start` marker;
  - `tabs`, `comment-spacing` and `hyphens` ignore lines inside multi-line
    quoted scalars, `hyphens` ignores plain-scalar continuation lines, and
    the event parser no longer rejects tabs in quoted-scalar separation;
  - `lint --fix` trims only ASCII spaces/tabs, preserving NBSP and other
    whitespace data; text rules still run after a `parse-error` (including
    `hyphens` on files the parser rejected).
- **Merge only applies `<<` to a non-empty all-mapping sequence.** A mixed
  sequence like `<<: [*b, 2]` is kept whole as an ordinary key instead of
  silently dropping the non-mapping item.
- **`gen` escapes all reserved MoonBit words and built-in type names.**
  `loop`, `break`, `continue`, `import`, `package`, etc. gain a trailing `_`;
  a root named `Array`, `String`, `Int`, `Bool`, `Option`, `Json`, `Map`, ...
  becomes `Array_` etc, so generated code compiles with `@json` without
  shadowing built-ins.
- **Schema equality handles NaN and non-finite integers.** `const`, `enum`
  and `uniqueItems` use total JSON equality (`.nan` matches `.nan`);
  `type: integer` rejects `.inf`/`-.inf`/`.nan`.
- **`set` edge fixes.** Setting a sequence index past its length pads gaps
  with `null` rather than copying the value into every gap; malformed YAML
  values and the empty value are stored as quoted strings instead of invalid
  YAML or null.
- **Comment preservation rewritten/extended.** Inline comments on block
  scalar headers, after an empty `key:` colon, on sequence dashes/empty items,
  after property-only lines (`&a # note`) and on `---` marker lines survive;
  `#!` shebang comments stay `#!` (not `# !`) in `fmt`, `set`, `unset` and
  `merge`; empty-document comments are emitted inside their own document;
  marker-less first documents with comments format idempotently; colons
  inside flow braces no longer make the comment scanner attach a root comment
  to a bogus key.
- **Path parser rejects trailing junk.** `"a"b`, `["a"b]` and `a[0]b` now exit
  2 instead of being silently parsed.
- **CLI `--exclude` / `--ignore` keep mixed command-line order** (last match
  wins), and the docs clarify that `--strict` is accepted for compatibility
  while all severities are shown by default.
- 196 tests (up from 179): the new regression set covers all fixes above.
  Docs include the fourth audit (1,000 groups / 3,380 checks) and the
  cumulative 1,230-group / 6,775-check adversarial evidence.

## 0.1.23 — 2026-12-24

Third adversarial audit (100 groups, 1,455 checks) over deeper parser,
formatter, lint, path, merge/diff, schema and tooling edges:

- **Control and line-separator characters are escaped, not emitted raw.**
  Double-quoted output now escapes YAML-forbidden C0/DEL/C1 and the line-break
  characters CR/NEL/U+2028/U+2029 as `\xNN`/`\uNNNN`. NEL/LS/PS use temporary
  private-use placeholders during emission so the upstream line wrapper cannot
  split them and insert indentation into the value. A string like
  `"\x7f"` no longer produces invalid raw DEL output and `"...\u0085..."` is
  preserved by both yamlkit and PyYAML.
- **`fmt --sort` never moves an alias before its anchor.** If sorted key
  order would place a pair using an alias above the sibling pair defining the
  anchor, that mapping keeps its input order; sorting nested pairs still
  applies where safe.
- **NaN compares equal to itself.** `diff` on `.nan` vs itself is clean and
  `fmt --debug-check` accepts `.nan` instead of treating NaN != NaN as a
  semantic change; merge de-duping uses the same JSON equality.
- **Comment ownership rewritten around document markers and duplicates.**
  Empty documents no longer copy their leading comments into the next
  document, comments after `---` on an empty first document stay put, and
  duplicate keys receive each comment once (first occurrence) instead of
  duplicating comments and growing them on each format.
- **`comment-spacing` column ignores trailing whitespace.** Previously
  `#bad  ` reported column 3 and `lint --fix` inserted a space inside the
  word (`#ba d`); the column is now the leading indent plus one and fix gives
  `# bad`.
- **New keys that are YAML keywords are quoted case-insensitively.**
  `Null`, `TRUE`, `FALSE`, `Yes`, `No`, `On`, `Off` (and other case variants)
  are double-quoted by `set`, so they round-trip as string keys rather than
  becoming null/boolean keys.
- **Schema files accept a UTF-8 BOM**, matching data files and configs.
- **CLI help/rules edges.** `rules` rejects stray arguments like `version`;
  help text lists the documented `--ignore`, `--max-severity`, `--quiet` and
  `--strict` aliases.
- Docs aligned: `--quotes minimal` keeps existing quoting unless quoting is
  required, `--quotes single` fallback, standalone `comment-spacing`, `set $`
  compatible tags, sort alias safety and controlled-character escaping.
- 179 tests (up from 170): NaN equality, alias-safe sort, escaped controls,
  empty-doc comments, duplicate-key comments, case-variant keyword keys,
  comment-spacing column, BOM schema and `rules`/`version` arguments.

## 0.1.22 — 2026-12-24

Second adversarial audit (100 groups, 1,348 checks) over previously untested
edges:

- **`--quotes single` no longer rewrites line-break controls.** CR, NEL,
  U+2028 and U+2029 in strings are YAML line breaks; single-quoted emission
  normalised them and changed data (`--debug-check` refused, but plain `fmt`
  would write). Those strings now fall back to double quotes.
- **Comments on a sorted first key in a sequence item stay valid.** Inline
  `- key: value` cannot hold a leading comment: the emitter wrote
  `-   # comment` then an unindented key. Such items now use the non-compact
  `-` line, and `attach_comments` tracks bare `-` items as well as nested
  quoted scalars so comments stay idempotent.
- **Lines starting with `#` inside multi-line quoted scalars are data.** The
  comment pass treated them as standalone comments and duplicated them; it
  now tracks block-context quote state across lines.
- **Bracketed path segments decode escapes.** `$["a\"b"]` and `$['it''s']`
  now scan the closing bracket with quote escapes/doubled quotes, matching
  the unquoted segment syntax.
- **Fractional sexagesimals are linted.** `1:30.5` is a YAML 1.1
  sexagesimal float; `sexagesimal` now accepts an optional fractional part.
- **Root tag compatibility on `set $`.** Replacing `&root !!map` with a
  scalar keeps the anchor but drops the incompatible `!!map` tag instead of
  writing invalid `!!map &root 5`; same-kind replacements keep both.
- **`diff` compares a single document with a stream positionally.** When
  either side holds several documents both sides use the document sequence,
  so adding a second document is `+ [1]`, not a whole-root replacement.
- **CLI config and help edges.** Config files with a UTF-8 BOM load cleanly;
  `version --help` prints usage and `version` rejects stray arguments; set,
  unset and merge help text names the documented `--in-place` alias.
- Docs corrected: `--quotes minimal` keeps existing quotes (adding quotes only
  where required), `--quotes single` fallback, `comment-spacing` standalone
  scope, and compatible root tags.
- 170 tests (up from 162): line-break quote fallback, sorted sequence-item
  comments, multi-line quoted `#` data, bracketed path escapes, root tag
  compatibility, fractional sexagesimal, BOM config, `version` arguments and
  positional single-vs-stream diff.

## 0.1.21 — 2026-12-24

Adversarial claim-vs-behaviour audit (30 groups, 592 checks):

- **Comments after `---` follow their key and `fmt --sort` is idempotent.**
  `moonyaml` stores a comment after a document marker in the document's
  leading block, so attaching it to the first key either lost it when the key
  moved (or replaced the root) or moved it above `---` on the next format.
  `attach_comments` now separates pre-marker headers from post-marker comments:
  headers stay before `---`, comments after it attach to the first key and
  follow it through sorting; `set $` keeps such leading comments when it
  replaces the root. A second format is byte-identical with or without `---`.
- **Docs match stream edits and alias limits.** Multi-document edits re-emit
  the whole stream from the parsed trees: other documents keep their content,
  comments and markers, while whitespace may be normalised (not byte-for-byte;
  wording in `docs/cli.md`, `docs/design.md` and the proposal notes corrected).
  `docs/cli.md` now states that an unresolvable alias (missing anchor, cycle or
  expansion limit) resolves to `null`, as `docs/design.md` already described.
- 162 tests (up from 161): comments after a marker follow sorted keys and stay
  idempotent; a header before `---` remains a header; CLI multi-document
  fixture updated to the corrected marker/comment placement.

## 0.1.20 — 2026-12-22

External validation and non-small stress hardening:

- **Verbatim tags no longer crash the tool.** `community/yaml` 0.0.10 loops
  and exhausts memory on non-empty `!<...>` tags; `block_scalar_lines` is now a
  pure lexical scanner and lint uses a same-width parser-safe copy that masks
  verbatim tags (and only a bare `? # comment`, which otherwise hangs) while
  keeping columns and block-scalar content intact.
- **Non-2 indentation no longer changes data.** `moonyaml` 0.2.2/0.2.4 emits
  compact nested mappings/sequences under `-` with continuation lines padded
  by the indent step, which is wrong for indent 3/4/etc. `emit_stream` now
  forces the valid non-compact branch with a temporary tag stripped after
  emission; output is semantic-preserving and idempotent for indent 1–1000.
- **Quadratic paths removed.** Stable merge sort replaces insertion sort
  (`fmt --sort` on 20k keys: minutes → seconds); comments are applied through
  one `CommentTrie` walk (10k comments: ~13 s → ~1 s); `merge_nodes` and
  `diff_walk` index mapping keys with maps instead of linear scans.
- **Validation and stress tooling.** `docs/validation.md` records the 406-case
  YAML Test Suite audit (0 crashes/hangs; lint rejects 74/74 error cases; own
  JSON matches 231/231 single-document expected values), the 120-document ×
  3-profile randomized PyYAML corpus (360/360), and `bench/` +
  `scripts/stress.sh` non-small fixtures; the native CI job now runs the
  stress script.
- 161 tests (up from 156): block-scalar scanner and parser-safe-copy tests,
  verbatim-tag/explicit-comment regressions, non-2 indent semantics across
  nested sequences/mappings/comments.

## 0.1.19 — 2026-12-22

- **Schema completeness.** Boolean schemas are honored in `validate_at`
  (`true` accepts everything, `false` rejects with "value is not allowed by
  schema"), fixing `properties: {x: false}`, `items: false` and `not: false`
  (which now accepts every value as the spec requires). Added
  `if`/`then`/`else` (then/else ignored without if), `dependentRequired`,
  `dependentSchemas`, and `minContains`/`maxContains` for `contains`
  (`minContains: 0` permits zero matching items; bounds are compared as
  doubles so huge numbers cannot overflow).
- **CI runner pin.** The test matrix now uses `macos-15` instead of
  `macos-latest`; the macOS 26 arm64 pool cancelled jobs without assigning a
  runner. All four CI jobs pass on the pinned image.
- 156 tests (up from 155): boolean schema root/subschema checks, six
  conditional branches, dependent required/schemas and bounded contains;
  smoke covers bounded contains and conditionals.

## 0.1.18 — 2026-12-22

- **`fmt --debug-check` semantic guard.** After formatting, both the source
  and the result are parsed, aliases and merge keys are resolved, and every
  document's JSON projection is compared. If the document count or any value
  differs, the file is reported on stderr, the run exits `2`, and that file is
  neither written nor printed; other files still run. This is the runtime
  counterpart of the conformance property test and mirrors Prettier's
  `--debug-check`.
- 155 tests (up from 154): direct `format_preserves_value` assertions
  (equal semantics, changed scalar/array, merge keys) and CLI tests for
  `--debug-check` with `--check` and `-w --sort`; smoke checks the flag too.

## 0.1.17 — 2026-12-22

- **Config lookup is per target file.** `lint`, `fmt` and `check` start the
  search for `yamlkit.yml` / `yamlkit.yaml` / `.yamlkit.yml` /
  `.yamlkit.yaml` in each target file's directory and walk up to the root, so
  one run over a monorepo applies each package's nearest config: different
  rule severities, ignore patterns and format options can coexist in one
  invocation. `--config` still picks one config for the whole run and
  `--no-config` disables configuration; an invalid config for any target exits
  `2`. Config files are cached by absolute path, and parsed lint configs /
  format styles are cached per config path.
- Config patterns still resolve relative to the config file that applies to a
  target; CLI `--exclude`/`--ignore` patterns stay relative to the working
  directory. The active config for a file is skipped as a target.
- 154 tests (up from 153): a CLI test runs nested packages with different lint
  rules, ignore patterns, format options and a broken config in one run; smoke
  now checks per-target discovery directly and keeps an explicit config file
  from becoming an accidental parent config.

## 0.1.16 — 2026-12-22

Schema validation and hardening:

- **Regex `pattern`, `patternProperties` and `propertyNames`.** A
  dependency-free regex engine (`regex.mbt`) compiles the common subset
  (literals, `.`, anchors, classes/ranges, `\d`/`\w`/`\s`, escapes, groups,
  alternation, `*` `+` `?` `{n}` `{n,}` `{n,m}`) to a Thompson NFA and
  simulates it in linear time, so hostile backtracking shapes cannot hang.
  Quantifiers above 1000 and programs above 50,000 instructions are rejected;
  invalid patterns are reported as findings. `patternProperties` keys count as
  known for `additionalProperties`, and `propertyNames` validates every key.
- **`format` validators** (`schema_format.mbt`): `email`, `uri`, `date`,
  `time`, `date-time`, `ipv4`, `ipv6`, `hostname` and `uuid`; unknown format
  names remain annotations and pass.
- **Alias-safe merge de-duping.** `merge --append-arrays` compares items with
  a structural walk (`node_structurally_equal`, mappings order-independent)
  instead of `Node::to_json`, so chained-anchor items cannot expand during
  duplicate checks.
- **CLI hardening.** Boolean flags reject inline values (`--fix=yes`), `--`
  ends option parsing, integer flags reject values that would wrap Int32, and
  `--indent` is capped at 1000 (matching `format.indent`).
- 153 tests (up from 144): regex unit tests (including invalid patterns and
  hostile shapes), schema format/pattern/patternProperties/propertyNames
  tests, alias-safe merge test, boolean-flag/`--`/numeric-bound CLI tests and
  smoke checks for schema regex/format and oversized options.

## 0.1.15 — 2026-12-22

Configuration and YAML read semantics:

- **Config discovery walks up.** `lint`, `fmt` and `check` look for
  `yamlkit.yml`, `yamlkit.yaml`, `.yamlkit.yml` and `.yamlkit.yaml` in the
  working directory and each parent up to the filesystem root, nearest first.
  `--config` still overrides and `--no-config` still disables configuration.
- **Ignore / exclude patterns.** Top-level `ignore` and `exclude` (newline
  string or list) and repeatable `--exclude` / `--ignore` flags filter files
  for `lint`, `fmt` and `check`. Patterns support `*`, `**`, `**/`, `?`,
  `[a-z]` classes, leading-slash and inner-slash anchoring, trailing-slash
  directory subtrees, and `!pattern` re-inclusion (last match wins). Config
  patterns are relative to the config directory, CLI patterns to the working
  directory. The active config file and the `check --schema` file are skipped
  as targets.
- **Stricter configuration validation.** Unknown top-level keys, unknown rule
  names, unknown rule options, unknown `format` keys and malformed
  `ignore`/`exclude` entries now fail with exit `2` instead of being ignored.
- **YAML merge keys resolve for reads.** `resolve_aliases` now applies plain
  `<<: *anchor` and `<<: [*a, *b]` mappings after expanding aliases; explicit
  keys win, earlier sequence sources win over later ones, quoted `"<<"` stays
  a literal key, and a non-mapping value is kept rather than dropped. `get`,
  `diff`, `check` and `gen` see inherited keys; `fmt` and edits leave `<<` and
  anchors untouched. `check` now resolves aliases and merge keys through the
  same tree path as `get`/`diff`/`gen`.
- 144 tests (up from 135): path/glob/ignore/config-discovery unit tests,
  merge-key conformance and CLI tests for config ignore, `--exclude`,
  unknown config keys and merge keys in `get`/`check`; smoke covers upward
  discovery from a subdirectory, ignore patterns and merge keys.

## 0.1.14 — 2026-12-22

Production-parity pass on lint and schema validation:

- **`truthy` now checks mapping keys by default**, matching yamllint, so
  `yes: 1` or `on: push` are reported. `rules: { truthy: { check-keys: false } }`
  skips keys for projects that rely on unquoted `on:`; the option is validated
  as a boolean. The repository's own workflow and `examples/ci.yaml` now quote
  `"on":`.
- **More JSON Schema keywords in `check`**: `exclusiveMinimum`,
  `exclusiveMaximum`, `multipleOf` (with a small floating-point tolerance),
  `not`, and `contains` (at least one matching array item).
- 135 tests (up from 133), covering key checking, `check-keys` validation and
  the new schema keywords.

## 0.1.13 — 2026-12-22

- **Comments inside multi-line flow collections are no longer lost.**
  `moonyaml` parses them away; `scan_flow_line` now follows bracket depth and
  quote state across flow lines, collects standalone and line-end comments
  (ignoring `#` inside quoted scalars), and attaches them to the enclosing
  key/collection. They are emitted above that key/collection, so the file is
  valid, idempotent and keeps every comment. Flow items with an inner comment
  may switch to block form so the comment stays above the item.
- 133 tests (up from 132), adding a conformance case for line-end and
  standalone flow comments, quoted `#`, root flow comments and flow inside a
  sequence.

## 0.1.12 — 2026-12-22

Editing polish found while probing `set` with awkward paths and root
replacement:

- **New keys created by `set` are quoted when needed.** `new_key_node` writes
  identifier-like keys plain and double-quotes keys that are empty, contain
  spaces or punctuation (`a: b`, `a#b`, `a,b`), start with an indicator
  (`*star`, `-dash`) or would resolve as a bool/number/null (`true`, `1`).
  Previously `set 'root."a: b"' v` emitted `a: b: v`, which is not valid YAML.
- **Root replacement keeps document metadata.** `set $ VALUE` goes through
  `keep_root_meta`, preserving the document's leading comments, anchors, tags
  and `---` / `...` markers instead of dropping them.
- 132 tests (up from 130), adding a conformance round-trip over unsafe keys
  and root metadata plus a CLI regression for setting and reading `a: b`.

## 0.1.11 — 2026-12-21

Another audit pass over editing, multi-document formatting and path safety:

- **Multi-document leading comments no longer create phantom documents.**
  Formatting a stream where a comment follows `---` used to emit `---`, the
  comment and a second `---`, producing an empty document. `emit_stream` now
  detects an existing marker after leading comments and does not prepend a
  second one. Output is valid, idempotent and keeps every comment.
- **Edits refuse to leave dangling aliases.** `set`, `unset` and `merge` check
  the result with `dangling_aliases` and exit `2` without writing if an anchor
  they removed is still referenced by `*name` (for example `unset base` when
  `ref: *base` remains).
- **`key-order` includes quoted keys.** Previously a quoted key was skipped,
  so `"b": 1` followed by `a: 2` passed silently.
- **Sequence index bounds.** Path indexes beyond 100000 in `set` are rejected
  with exit `2` instead of allocating a huge array of nulls, and overflowing
  path indexes raise a clean path error instead of wrapping Int32.
- **Alias bomb protection actually holds through JSON conversion.** Leftover
  alias nodes were still expanded unbounded by `moonyaml`'s `Node::to_json`
  through the anchor map, so `get $ --json` on a bomb could still exhaust
  wasm memory. Unexpanded aliases (cycle, missing anchor, depth or budget
  limit) now become null placeholders, the budget was lowered from 200,000 to
  10,000 copied nodes, and the bomb test exercises JSON conversion and runs
  deterministically.
- 130 tests (up from 124), adding conformance checks for multi-document
  comments, dangling aliases, quoted key ordering, index bounds and CLI
  regressions for each fix.

## 0.1.10 — 2026-12-21

Audit release after comparing the tool again with mature YAML tooling and
running adversarial and fuzz inputs (`docs/comparison.md`, `docs/testing.md`).
Every fix below has a regression test.

- **`fmt --layout flow` no longer loses data.** A flow collection containing
  a block scalar, multi-line scalar or nested standalone comment is kept in
  block form (the emitter used to write `[]`), and plain scalars that become
  flow syntax (such as `a,b`) are quoted. Nested comments are preserved.
- **Trailing comments are placed reliably.** A trailing comment whose text
  also appears in a string or block scalar is no longer dropped, and comments
  after a block scalar are no longer mistaken for scalar content or
  duplicated. Text rules now use the real source line range of block scalars:
  folded scalars no longer leak content lines to lint and the line right
  after a literal scalar is linted again.
- **`lint --fix` handles BOM and directives.** A BOM is stripped before the
  `---` marker is added (it used to end up after `---`, inside the first key),
  and a stream opening with `%TAG`/`%YAML` is not treated as missing `---`.
- **Strict CLI and config validation.** Invalid `--format`, `--layout`,
  `--quotes`, `--indent` (including `0`), `--document` (non-integer or
  negative), invalid severity names, wrong option types/ranges, an invalid
  `format.layout`/`format.quotes` or `format.indent: 0` now exit `2` with a
  message instead of silently using defaults or, for indent zero, changing
  the document structure. Extra positional arguments are rejected.
  `--raw` refuses collections.
- **`set`/`unset` support `*`** instead of silently doing nothing, and an
  emptied collection prints as `{}`/`[]` cleanly. Path parsing decodes quoted
  keys (`\"`, `\\`, `\n`, `\t`, `\r`, single-quoted `''`), allows an empty
  key, and `diff` paths quote awkward keys.
- **Schema fixes:** `enum` rejects `null` unless `null` is allowed or
  `nullable: true`; `minLength`/`maxLength` count Unicode code points, so
  emoji are one character.
- **Code generation fixes:** struct names that collide after CamelCase
  normalization get a numeric suffix, and a top-level sequence of mappings
  generates the item struct instead of an empty output.
- **Unified diff** prints one `\ No newline at end of file` marker for a
  context line that ends both files without a newline, not two.
- **JSON/SARIF escaping** covers all U+0000–U+001F control characters.
- 124 tests (up from 106), including 11 conformance regressions and 7 CLI
  regressions; `scripts/smoke.sh` covers invalid options, invalid severity,
  flow layout with block scalars/comments and BOM fixing.

## 0.1.9 — 2026-12-17

Following a second look at mature YAML tools — their remaining features, their
test suites and their security fixes (`docs/comparison.md`, `docs/testing.md`,
`SECURITY.md`):

- **Per-rule option objects in `yamlkit.yml`** (yamllint style):
  `line-length` accepts `max` and `level`; `empty-lines` accepts `max`,
  `max-start`, `max-end`; `hyphens` accepts `max-spaces-after`. Existing
  severity shorthand keeps working.
- **Configuration files are validated.** Invalid YAML, a non-mapping top
  level, or a wrong type for a known field (`max-line-length`, `rules`,
  `format` and its fields) now prints the field name and exits `2` from
  `lint` and `fmt` instead of silently using defaults. `--no-config` skips
  discovery and `--config` entirely (Prettier-style).
- **New lint rule `non-printable` (error)** for control characters YAML 1.2
  forbids: C0 controls other than tab/LF/CR, DEL, and C1 controls other than
  NEL. The parser accepts them silently; the rule runs on every line,
  including block scalars, and reports the column and code point.
- **Alias-bomb protection.** `resolve_aliases` now bounds expansion to 64
  alias hops and 200,000 visited nodes in addition to cycle detection, so
  `get --json`, `diff --json` and `gen` stay finite on "billion laughs"
  documents (the same class of limit yamlfmt/go-yaml tests).
- **Symlink-safe filesystem access.** Directory walks skip symbolic links;
  in-place writes (`fmt -w`, `lint --fix`, `set -i`, `unset -i`, `merge -i`)
  refuse symlinks and non-regular files with exit `2` (the class of issue yq
  fixed for `--inplace`).
- **Conformance tests** (`conformance_test.mbt`): formatting preserves the
  JSON value over a YAML-shape corpus, formatting is idempotent across three
  profiles, directives and explicit keys parse, control characters are
  caught, alias bombs and 119-hop chains stay bounded, per-rule config options
  and config errors are covered.
- **Docs and CI:** `SECURITY.md` records the threat model and reporting
  channel; `docs/testing.md` maps the test groups to yamllint, yamlfmt,
  yaml-language-server and Prettier; `docs/comparison.md` summarizes their
  testing and security practices. CI now has `permissions: contents: read`,
  `persist-credentials: false`, commit-SHA-pinned actions, timeouts and a
  concurrency group; Dependabot keeps action pins updated.
- 106 tests (up from 96): the new conformance group plus CLI tests for
  `--no-config` and invalid configuration; `scripts/smoke.sh` checks symlink
  refusal, control characters, per-rule config and invalid config.

## 0.1.8 — 2026-12-17

Following a comparison with mature YAML tools in other languages (yamllint,
yamlfmt, gofmt, prettier, yq, yaml-language-server; written up in
`docs/comparison.md`):

- **Two more yamllint-style lint rules**: `empty-lines` (more than two
  consecutive blank lines, or a blank line at the start or end of the file)
  and `hyphens` (more than one space after `-` in a block sequence). Both skip
  block scalars, because blank lines and leading spaces inside `|`/`>` are
  data.
- **`lint --format github`** prints one GitHub Actions workflow annotation per
  finding (`::warning file=...,line=...,col=...::[rule] message`) with
  workflow-command escaping for `%`, `\r`, `\n` and property separators.
- **`lint --list-files`** prints the files that file and directory arguments
  expand to and exits `0`, without parsing them.
- **`fmt --diff` / `-d`** prints a standard unified diff (three lines of
  context, `--- a/path` / `+++ b/path`, `\ No newline at end of file` where
  needed). **`fmt --list-different` / `-l`** prints only the paths that would
  change. `--check`, `--diff` and `-l` are read-only and exit `1` when
  something differs.
- **One `yamlkit.yml` configures both `lint` and `fmt`.** `lint` and `fmt`
  discover `yamlkit.yml` in the working directory when `--config` is not
  passed. `format:` accepts `indent`, `layout`, `quotes` and `sort`; explicit
  flags override the file, and `fmt --no-sort` turns off `format.sort: true`.
- `docs/comparison.md` records the tool comparison and what was adopted from
  each; `docs/rules.md`, `docs/cli.md`, `docs/design.md` and `scripts/smoke.sh`
  cover the new rules, flags, renderer and config precedence.
- 96 tests (up from 86), including blank-line edge cases inside and outside
  block scalars, hyphen spacing, unified-diff context/insertion/deletion and
  missing-newline output, format config and `--no-sort`, and CLI checks for
  `--diff`, `-l`, `--config`, `--format github` and `--list-files`.

## 0.1.7 — 2026-12-15

- **Schema check grew the keywords configuration files actually reach for:**
  `const`, `allOf`, `anyOf`, `oneOf`, `uniqueItems`, `minProperties`,
  `maxProperties`, and local `$ref` (`#/$defs/...`, `#/definitions/...`, `#`)
  with JSON-pointer escaping and a recursion guard. Remote references are not
  fetched.
- `check --format json` emits `{"file","path","message"}` objects;
  `info --format json` emits the shape statistics for scripts.
- Acceptance material for reviewers: `docs/acceptance.md` maps every
  acceptance criterion to evidence and commands; `THIRD_PARTY.md` records the
  three dependency licences and how each is used; `README.zh-CN.md` is a
  Chinese overview and quick start.
- `examples/embed/` is a MoonBit package that uses the library API
  (lint, path read, path edit, schema check, format) and runs with
  `moon run examples/embed`.
- `examples/stream.yaml` is a two-document sample for the multi-document
  commands.
- 86 tests (up from 81), including the new schema keywords, recursive refs
  and the JSON output flags.

## 0.1.6 — 2026-12-11

- Removed the astral "protection" layer added in 0.1.5. It was not necessary:
  `moonyaml` writes emoji correctly. The truncation came from yamlkit's own
  code-point-versus-UTF-16 slicing, which is fixed; values, keys, block scalars
  and comments now keep their original style.

## 0.1.5 — 2026-12-11

Found while running adversarial inputs through the CLI:

- **UTF-8 BOM files are accepted.** Editors on Windows add a BOM; the parser
  used to reject the first line. `lint`, `fmt`, `check` and `info` now strip it
  before parsing (and write it back without the BOM).
- **Emoji and other astral characters are no longer truncated.** The cause was
  yamlkit's own slicing (`print_out`, CRLF stripping, `trim_end`), which
  counted code points but sliced UTF-16 units; a line with an emoji lost its
  last character. 0.1.5 shipped a temporary workaround, removed in 0.1.6.
- **A self-referential anchor no longer overflows the stack.** `a: &x [*x]`
  stops at the reference instead of recursing forever.
- **String slicing no longer cuts astral characters in half.** `print_out`,
  CRLF line stripping and `--fix`'s trailing-space trim counted code points but
  sliced UTF-16 units; a line with an emoji could lose its last character.
- 80 tests (up from 73), including BOM, emoji round-trip, emoji keys, CRLF with
  emoji, and the cyclic anchor.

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
