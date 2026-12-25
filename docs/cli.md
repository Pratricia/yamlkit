# Command reference

```text
yamlkit <command> [options] [file...]
```

Every command prints results on stdout, problems on stderr, and answers with
one of three exit codes:

| Code | Meaning |
|---|---|
| `0` | clean, or the requested result |
| `1` | findings, or the files differ |
| `2` | bad usage (unknown flag/value, wrong argument count, invalid `--document`), or a file could not be read or written |

`-h` / `--help` works on every command. Flags accept both `--flag value` and
`--flag=value`; a boolean flag given a value (`--fix=yes`) is a usage error,
and `--` ends option parsing so a file name beginning with `-` can be passed.
Integer options are bounded: `--indent` is at most `1000` and values outside
Int32 range are rejected instead of wrapping.

Where a command takes files, it also takes directories: `lint`, `fmt`,
`check` and `info` walk each directory for `*.yaml` and `*.yml`, skip `.git`,
`_build`, `.mooncakes` and `node_modules`, do not follow symbolic links, and
process the result in sorted order. A directory with no YAML files is a usage
error (`2`). `lint`, `fmt` and `check` additionally drop files matched by
ignore patterns, the active config file itself, and (for `check`) the
`--schema` file; if everything is filtered out they succeed with no findings.

In-place writes (`fmt -w`, `lint --fix`, `set -i`, `unset -i`, `merge -i`)
only write regular files; a symbolic link or special file is refused with
exit `2` and a message, so a link cannot redirect a rewrite to another file.

---

## lint

```text
yamlkit lint [--config FILE] [--no-config] [--exclude GLOB|--ignore GLOB]...
             [--format text|json|sarif|github]
             [--min-severity LEVEL] [--max-severity LEVEL] [--fix]
             [--list-files] [-q|--quiet] [--strict] FILE...
```

| Flag | Meaning |
|---|---|
| `--config FILE` | read the config from FILE instead of auto-discovery |
| `--no-config` | ignore discovered config and `--config`, use defaults |
| `--exclude GLOB`, `--ignore GLOB` | skip matching files; repeatable, relative to the working directory |
| `--format text` | `file:line:column: [severity] rule: message` (default) |
| `--format json` | array of objects, one per finding |
| `--format sarif` | SARIF 2.1.0 for GitHub code scanning |
| `--format github` | one GitHub Actions annotation per finding |
| `--min-severity LEVEL` | hide findings below `info`, `warning` or `error` |
| `--max-severity LEVEL` | alias kept for the first release |
| `-q`, `--quiet` | only errors |
| `--strict` | keep info findings (all severities are shown by default; accepted for compatibility) |
| `--fix` | repair the safe findings in place, then report the rest |
| `--list-files` | print the files the paths expand to and exit `0` |

`--fix` rewrites the file only when something changed. It fixes line endings,
trailing whitespace outside block scalars, the final newline, `# ` before
comment text and a missing `---`. See [rules.md](rules.md).

## fmt

```text
yamlkit fmt [--indent N] [--layout block|flow|auto]
            [--quotes minimal|single|double] [--sort|--no-sort]
            [--config FILE] [--no-config] [--exclude GLOB]...
            [--check] [--diff|-d] [--list-different|-l] [--debug-check]
            [-w|--write] FILE...
```

| Flag | Meaning |
|---|---|
| `--indent N` | spaces per level (default 2, or `format.indent`); integer 1–1000 |
| `--layout block` | block collections |
| `--layout flow` | inline collections where every child fits on one line; collections with block/multi-line scalars or nested standalone comments stay block (and plain scalars that would change meaning in flow are quoted) |
| `--layout auto` | keep the collection's own layout (default) |
| `--quotes minimal` | keep existing quoting, adding quotes only where YAML requires them (default) |
| `--quotes single` | single-quote every string it can represent safely (strings with CR, NEL or Unicode line/paragraph separators fall back to double quotes) |
| `--quotes double` | double-quote every string |
| `--sort` | sort mapping keys |
| `--no-sort` | keep key order even if the config file sorts |
| `--config FILE` | read the config from FILE instead of auto-discovery |
| `--no-config` | ignore discovered config and `--config`, use defaults |
| `--exclude GLOB`, `--ignore GLOB` | skip matching files; repeatable, relative to the working directory |
| `--check` | print files that would change, exit `1` |
| `--diff`, `-d` | print a unified diff of each file that would change, exit `1` |
| `--list-different`, `-l` | print paths that would change, exit `1` |
| `--debug-check` | re-parse before/after, compare resolved JSON values; if a transformation would change a document, report it and leave the file untouched (exit `2`) |
| `-w`, `--write` | rewrite files in place |

With an indent step other than 2, a nested block mapping or sequence under a
sequence item is written with the dash on its own line (`-` then indented
entries), because the upstream emitter's compact `- key: value` form only
preserves alignment at indent 2. The result is valid, semantic-preserving and
idempotent for every indent from 1 to 1000.

`--sort` never reorders a mapping in a way that would move an alias above the
anchor it refers to; if sorting a mapping's keys would do that, that mapping
keeps its input order (sorting still applies inside safe nested mappings and
sequences). Strings containing control characters or YAML line-separator
characters (CR, NEL, U+2028, U+2029, DEL, C0/C1 controls) are emitted as
double-quoted scalars with `\xNN` / `\uNNNN` escapes even under
`--quotes minimal`, so the output is valid YAML and survives other YAML
readers.

Without a read-only flag or `-w`, the formatted document goes to stdout.
`--check`, `--diff` and `--list-different` never write to disk; a file that is
already formatted produces no output. Formatting is idempotent and keeps
comments. Explicit flags override values from the nearest `yamlkit.yml`
(`--no-sort` turns off `format.sort: true`). `--debug-check` is a runtime
safety net modelled on Prettier's flag: source and formatted text are both
parsed, aliases and merge keys are resolved, and the JSON projections of every
document must be equal before anything is written or printed. `--indent` must
be an integer from 1 to 1000;
`--layout` must be `auto`, `block` or `flow`; `--quotes` must be `minimal`,
`single` or `double`; other values exit `2`.

## get

```text
yamlkit get <path> <file> [--json|--yaml|--raw] [--format F]
            [--all] [--document N] [--indent N]
```

| Flag | Meaning |
|---|---|
| `--yaml` | print the value as YAML (default) |
| `--json` | print the value as JSON |
| `--raw` | print a scalar without quotes; collections are rejected with exit `2` |
| `--format F` | same as the three flags above (`yaml`, `json`, `raw`) |
| `--all` | print every match of a wildcard path |
| `--document N` | read document N of a stream (0-based, default 0); non-negative integer |
| `--indent N` | JSON indentation (default 2); integer 0–1000 |


Exit `1` when the path matches nothing. A path without a wildcard must match
exactly one value. Path segments containing `.`, `[`, `]`, spaces, quotes or
backslashes are written in quotes; double-quoted keys accept `\n`, `\t`, `\r`,
`\"` and `\\`. `$[""]` and `""` address an empty-string key. Malformed path
syntax such as an unclosed bracket/quote or trailing characters after a
quoted segment (`"a"b`, `["a"b]`, `a[0]b`) is a usage error (exit `2`).
`--format` only accepts `yaml`, `json` and `raw`.

`get` resolves aliases and YAML merge keys before selecting the path, so a key
inherited through `<<: *defaults` or `<<: [*a, *b]` is readable. A quoted
`"<<"` key stays a literal key. Explicit keys win over merged keys, and earlier
sources in a merge sequence win over later ones. Alias expansion is bounded
(64 hops, 10,000 visited nodes); a cycle, a missing anchor or an expansion
over a limit resolves to `null` rather than looping or expanding without
bound (see `docs/design.md`).

## set

```text
yamlkit set <path> <value> <file> [-i|--in-place] [--document N]
```

Writes the new document to stdout, or back to the file with `-i`. Missing
intermediate mappings are created, so `set a.b.c 1` works on a document with
only `a`; setting a sequence index beyond its length pads the gaps with
`null`. The value is read as YAML: `42` becomes a number, `true` a boolean,
`text` a string. A value that is not valid YAML (for example `[unclosed`) or
is the empty string is stored as a quoted string, never as malformed YAML or
null.

On a stream, only document N's value changes. Every other document keeps its
content, comments and `---`/`...` markers, though the stream is re-emitted from
the parsed trees so whitespace inside those documents may be normalised. An
index past the end is a usage error (`2`). A sequence index in
the path may be at most `100000` (a larger index is rejected with exit `2`
rather than allocating a huge array of nulls), and an edit whose result would
leave an alias `*name` without its anchor is refused with exit `2`.

A newly created key is written plain when safe and double-quoted when it is
empty, contains spaces or punctuation such as `:`, `#` or `,`, or would
resolve as a number/boolean/null (`true`, `1`, …). Setting `$` replaces the
document value while keeping the document's leading comments, anchors,
`---`/`...` markers and tags that still apply to the new value (a `!!map` tag
is dropped if the new root is a scalar).

## unset

```text
yamlkit unset <path> <file> [-i|--in-place] [--document N]
```

Removes a mapping entry or a sequence item. A path that does not exist is not
an error; the document is returned unchanged. A mapping that becomes empty
stays behind as `{}` (and an emptied sequence as `[]`): "empty" and "absent"
mean different things to the next reader, so the choice is left to you.

`set` and `unset` accept `*` in a path. `set 'items[*].x' 9` writes `x` in
every item; `unset 'items[*].x'` removes it from every item; a wildcard as the
last segment replaces every child (`set`) or empties the collection
(`unset`). `unset` refuses with exit `2` if removing the path would delete an
anchor still referenced by an alias elsewhere in the document, so it never
writes invalid YAML.

## merge

```text
yamlkit merge [--append-arrays] [-i|--in-place] <base> <overlay...>
```

Mappings merge recursively and later files win. Sequences are replaced unless
`--append-arrays` is given; then overlay items not already present in the
result (compared by JSON value) are appended, while duplicates already in the
base stay as written. A `<<` merge value is applied only when it is a mapping
or a non-empty sequence made only of mappings; a mixed sequence such as
`<<: [*b, 2]` is kept whole as an ordinary key. With `-i`, the result goes back
into `<base>`. A merge whose result would leave an alias without its anchor
is refused with exit `2`.

Merge is defined for single-document files. A file that holds a stream is
refused with exit `2` instead of silently merging only its first document.

## diff

```text
yamlkit diff <before> <after> [--json]
```

Default output is one line per change:

```text
+ path: value          added
- path: value          removed
~ path: old -> new    replaced
```

`--json` emits `{"op":"add|remove|replace","path":...,"value":...}` or
`{"op":"replace","path":...,"before":...,"after":...}`. Exit `1` when the
documents differ, `0` when they are structurally equal.

When either side is a stream, documents are compared by position and paths are
prefixed with the index: `~ [1].kind: "Service" -> "Deployment"`. Before
comparison both sides are read with aliases and merge keys resolved, so a
document with `<<` compares equal to the same document written out.

## check

```text
yamlkit check --schema <schema.yaml> [--format text|json]
              [--config FILE] [--no-config] [--exclude GLOB]... <file...>
```

Validates documents against a JSON Schema subset: `type`, `enum`, `const`,
`required`, `properties`, `patternProperties`, `additionalProperties`,
`propertyNames`, `dependentRequired`, `dependentSchemas`, `minProperties`,
`maxProperties`, `items`, `uniqueItems`, `minimum`, `maximum`, `minLength`,
`maxLength`, `minItems`, `maxItems`, `exclusiveMinimum`, `exclusiveMaximum`,
`multipleOf`, `not`, `contains` with `minContains` / `maxContains`,
`if` / `then` / `else`, `nullable`, `allOf`, `anyOf`, `oneOf`, boolean schemas
(`true` accepts every value; `false` rejects every value, including in
`properties`, `items` and `not`), and local `$ref` (`#/$defs/...`,
`#/definitions/...`, `#`). `dependentRequired` requires listed properties when
a trigger key is present; `dependentSchemas` applies a subschema to the whole
object when a trigger key is present; `minContains: 0` allows zero matching
items. Remote references are not fetched. Findings are printed as
`file: $path: message`; exit `1` if any. `--format json` prints an array of
`{"file","path","message"}` objects.

`pattern` and `patternProperties` use a common regex subset: literals, `.`,
`^`/`$`, `[a-z]` / `[^...]`, `\d`/`\w`/`\s` and negated forms, escapes,
`(...)` / `(?:...)`, `|`, and `*` `+` `?` `{n}` `{n,}` `{n,m}` (optional lazy
`?` accepted). Lookarounds, backreferences, word-boundary/hex/Unicode/property
escapes (`\1`, `\b`, `\xNN`, `\uNNNN`, `\p{...}`), flags, and quantifiers above
1000 are rejected; an invalid pattern is reported as a finding. `const`,
`enum` and `uniqueItems` use total equality (so `.nan` matches `.nan`), and
`integer` rejects non-finite `.inf`/`-.inf`/`.nan`. Matching is a
Thompson NFA simulation in O(text length × program size), bounding quantifier
repetition at 1000 and compiled programs at 50,000 states, so hostile patterns
cannot trigger exponential backtracking. `format` checks `email`, `uri`,
`date`, `time`, `date-time`, `ipv4`, `ipv6`, `hostname` and `uuid`;
`email` requires a dotted domain and a 2+ letter alphabetic TLD, and `time`
requires a `Z` or `±HH:MM` offset as RFC 3339 full-time. Unknown format names
are annotations and pass.

Every document in a stream is validated. With more than one, the line reads
`file: document[i]: $path: message`. Each document is resolved (aliases and
merge keys) before validation, and ignore patterns from `yamlkit.yml` or
`--exclude` apply; `--schema` and the active config file are not validated as
data.

## gen

```text
yamlkit gen [--name Root] [--document N] <sample.yaml>
```

Emits MoonBit structs for every mapping shape in the sample, with
`#derive(@json.ToJson, @json.FromJson, Debug, Eq)`. Keys become identifiers
(`my-key` → `my_key`, `type` → `type_`, `loop` → `loop_`), arrays of mappings
become `Array[Struct]`, and scalars are typed from their content. When
`--name` (or a generated name) collides with a MoonBit keyword, reserved word
or built-in type name (`Array`, `String`, `Int`, `Bool`, `Option`, `Json`,
`Map`, …), a trailing `_` is appended so the output remains compilable.

## info

```text
yamlkit info [--format text|json] <file...>
```

Prints documents, nodes, mappings, sequences, scalars and the maximum depth
per file. Useful before deciding whether a file needs splitting. `--format
json` prints an array of objects with the same fields.

## rules

```text
yamlkit rules
```

Lists every rule with its default severity and one-line description.

## version

```text
yamlkit version
```

Prints the library version, which a test keeps in step with `moon.mod`.

## Configuration file

`lint`, `fmt` and `check` resolve configuration per target file: starting in
the directory containing that file, they walk up to the filesystem root looking
for `yamlkit.yml`, `yamlkit.yaml`, `.yamlkit.yml` or `.yamlkit.yaml` (in that
order within each directory) and use the nearest one. A single run over a
monorepo therefore applies each package's own rules, ignore patterns and format
options; each config is read once per run. `--config FILE` selects one file for
the whole run (and skips auto-discovery); `--no-config` disables both. One file
can configure all three commands:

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

Under `rules`, a value is a severity (`off`, `info`, `warning`, `error`) or an
object with `level` plus the rule's options: `line-length` takes a positive
integer `max`; `empty-lines` takes non-negative integers `max`, `max-start`,
`max-end`; `hyphens` takes non-negative integer `max-spaces-after`; `truthy`
takes boolean `check-keys` (default `true`, set `false` to skip keys like
GitHub Actions `on:`). `true` keeps the default and `false` silences the rule.
Under `format`, the keys match the `fmt` flags: `indent` (positive integer),
`layout` (`auto`, `block` or `flow`), `quotes` (`minimal`, `single` or
`double`) and `sort` (boolean). Command-line flags win over the file;
`--no-config` ignores both the file and `--config`.

Top-level `ignore` and `exclude` accept a newline-separated string or a list of
glob patterns, relative to the directory holding the config file that applies
to that target:

| Pattern | Matches |
|---|---|
| `vendor/` | a directory named `vendor` at any depth and everything below it |
| `*.generated.yaml` | that file name at any depth |
| `docs/*.yaml` | `docs/*.yaml` relative to the config directory |
| `**/fixtures/*.yaml` | that shape at any depth, including `fixtures/x.yaml` |
| `/top.yaml` | `top.yaml` only at the config directory root |
| `file[0-9].yaml`, `?.yaml` | character class / one character |
| `!keep.yaml` | re-includes an earlier match; the last matching pattern wins |

`--exclude GLOB` (and its alias `--ignore GLOB`) can be repeated on `lint`,
`fmt` and `check`; command-line patterns are relative to the working
directory and are applied after config patterns, so a CLI `!pattern` can
re-include a config-ignored file. The active config file is skipped when a
directory is walked.

A config that is not valid YAML, has an unknown top-level key, an unknown rule,
an unknown rule option or `format` key, a wrong type, an unknown severity name
(for example `truthy: errorr`), an out-of-range option, an invalid
`layout`/`quotes`, an `indent` below 1, or a malformed `ignore`/`exclude` is
reported on stderr with the field name and exits `2`; `lint`, `fmt` and `check`
do not silently run with defaults. A `--config` path that cannot be read is
also exit `2`; auto-discovered files are only read when present.
