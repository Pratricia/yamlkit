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
`--flag=value`.

Where a command takes files, it also takes directories: `lint`, `fmt`,
`check` and `info` walk each directory for `*.yaml` and `*.yml`, skip `.git`,
`_build`, `.mooncakes` and `node_modules`, do not follow symbolic links, and
process the result in sorted order. A directory with no YAML files is a usage
error (`2`).

In-place writes (`fmt -w`, `lint --fix`, `set -i`, `unset -i`, `merge -i`)
only write regular files; a symbolic link or special file is refused with
exit `2` and a message, so a link cannot redirect a rewrite to another file.

---

## lint

```text
yamlkit lint [--config FILE] [--no-config]
             [--format text|json|sarif|github]
             [--min-severity LEVEL] [--fix] [--list-files] [-q] FILE...
```

| Flag | Meaning |
|---|---|
| `--config FILE` | read `max-line-length` and `rules` from FILE |
| `--no-config` | ignore `yamlkit.yml` and `--config`, use defaults |
| `--format text` | `file:line:column: [severity] rule: message` (default) |
| `--format json` | array of objects, one per finding |
| `--format sarif` | SARIF 2.1.0 for GitHub code scanning |
| `--format github` | one GitHub Actions annotation per finding |
| `--min-severity LEVEL` | hide findings below `info`, `warning` or `error` |
| `--max-severity LEVEL` | alias kept for the first release |
| `-q`, `--quiet` | only errors |
| `--strict` | show info findings too |
| `--fix` | repair the safe findings in place, then report the rest |
| `--list-files` | print the files the paths expand to and exit `0` |

`--fix` rewrites the file only when something changed. It fixes line endings,
trailing whitespace outside block scalars, the final newline, `# ` before
comment text and a missing `---`. See [rules.md](rules.md).

## fmt

```text
yamlkit fmt [--indent N] [--layout block|flow|auto]
            [--quotes minimal|single|double] [--sort|--no-sort]
            [--config FILE] [--no-config] [--check] [--diff|-d]
            [--list-different|-l] [-w|--write] FILE...
```

| Flag | Meaning |
|---|---|
| `--indent N` | spaces per level (default 2, or `format.indent`) |
| `--layout block` | block collections |
| `--layout flow` | inline collections where every child fits on one line; collections with block/multi-line scalars or nested standalone comments stay block (and plain scalars that would change meaning in flow are quoted) |
| `--layout auto` | keep the collection's own layout (default) |
| `--quotes minimal` | quote only when YAML requires it (default) |
| `--quotes single` | single-quote every string |
| `--quotes double` | double-quote every string |
| `--sort` | sort mapping keys |
| `--no-sort` | keep key order even if the config file sorts |
| `--config FILE` | read `format` options from FILE |
| `--no-config` | ignore `yamlkit.yml` and `--config`, use defaults |
| `--check` | print files that would change, exit `1` |
| `--diff`, `-d` | print a unified diff of each file that would change, exit `1` |
| `--list-different`, `-l` | print paths that would change, exit `1` |
| `-w`, `--write` | rewrite files in place |

Without a read-only flag or `-w`, the formatted document goes to stdout.
`--check`, `--diff` and `--list-different` never write to disk; a file that is
already formatted produces no output. Formatting is idempotent and keeps
comments. Explicit flags override values from `yamlkit.yml` (`--no-sort`
turns off `format.sort: true`). `--indent` must be an integer of at least 1;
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
| `--indent N` | JSON indentation (default 2); non-negative integer |


Exit `1` when the path matches nothing. A path without a wildcard must match
exactly one value. Path segments containing `.`, `[`, `]`, spaces, quotes or
backslashes are written in quotes; double-quoted keys accept `\n`, `\t`, `\r`,
`\"` and `\\`. `$[""]` and `""` address an empty-string key. `--format` only
accepts `yaml`, `json` and `raw`.

## set

```text
yamlkit set <path> <value> <file> [-i|--in-place] [--document N]
```

Writes the new document to stdout, or back to the file with `-i`. Missing
intermediate mappings are created, so `set a.b.c 1` works on a document with
only `a`. The value is read as YAML: `42` becomes a number, `true` a boolean,
`text` a string.

On a stream, only document N changes; every other document is written back
untouched. An index past the end is a usage error (`2`). A sequence index in
the path may be at most `100000` (a larger index is rejected with exit `2`
rather than allocating a huge array of nulls), and an edit whose result would
leave an alias `*name` without its anchor is refused with exit `2`.

A newly created key is written plain when safe and double-quoted when it is
empty, contains spaces or punctuation such as `:`, `#` or `,`, or would
resolve as a number/boolean/null (`true`, `1`, …). Setting `$` replaces the
document value while keeping the document's leading comments, anchors, tags
and `---`/`...` markers.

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
base stay as written. With `-i`, the result goes back into `<base>`. A merge
whose result would leave an alias without its anchor is refused with exit
`2`.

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
prefixed with the index: `~ [1].kind: "Service" -> "Deployment"`.

## check

```text
yamlkit check --schema <schema.yaml> [--format text|json] <file...>
```

Validates documents against a JSON Schema subset: `type`, `enum`, `const`,
`required`, `properties`, `additionalProperties`, `minProperties`,
`maxProperties`, `items`, `uniqueItems`, `minimum`, `maximum`, `minLength`,
`maxLength`, `minItems`, `maxItems`, `exclusiveMinimum`, `exclusiveMaximum`,
`multipleOf`, `not`, `contains`, `nullable`, `allOf`, `anyOf`, `oneOf` and
local `$ref` (`#/$defs/...`, `#/definitions/...`, `#`). Remote references are
not fetched. Findings are printed as `file: $path: message`; exit `1` if any. `--format json` prints an array of `{"file","path","message"}` objects.

Every document in a stream is validated. With more than one, the line reads
`file: document[i]: $path: message`.

## gen

```text
yamlkit gen [--name Root] [--document N] <sample.yaml>
```

Emits MoonBit structs for every mapping shape in the sample, with
`#derive(@json.ToJson, @json.FromJson, Debug, Eq)`. Keys become identifiers
(`my-key` → `my_key`, `type` → `type_`), arrays of mappings become
`Array[Struct]`, and scalars are typed from their content.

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

`lint` and `fmt` read `yamlkit.yml` from the working directory when it exists,
and `--config FILE` selects another file (and skips auto-discovery). One file
can configure both commands:

```yaml
max-line-length: 100
rules:
  key-order: off
  truthy: error
  line-length:
    level: warning
    max: 80
  empty-lines:
    max: 1
    max-start: 1
  hyphens:
    max-spaces-after: 2
  truthy:
    check-keys: true
format:
  indent: 2
  layout: auto
  quotes: minimal
  sort: true
```

Under `rules`, a value is a severity (`off`, `info`, `warning`, `error`) or an
object with `level` plus the rule's options: `line-length` takes a positive
integer `max`; `empty-lines` takes non-negative integers `max`, `max-start`,
`max-end`; `hyphens` takes non-negative integer `max-spaces-after`; `truthy`
takes boolean `check-keys` (default `true`, set `false` to skip keys like
GitHub Actions `on:`). `true`
keeps the default and `false` silences the rule. Unknown rule names are
ignored, so a config written for a newer release still works. Under `format`,
the keys match the `fmt` flags: `indent` (positive integer), `layout`
(`auto`, `block` or `flow`), `quotes` (`minimal`, `single` or `double`) and
`sort` (boolean). Command-line flags win over the file; `--no-config` ignores
both the file and `--config`.

A config that is not valid YAML, a known key with the wrong type, an unknown
severity name (for example `truthy: errorr`), an out-of-range option, an
invalid `layout`/`quotes` or `indent` below 1 is reported on stderr with the
field name and exits `2`; `lint` and `fmt` do not silently run with defaults.
A `--config` path that cannot be read is also exit `2`; auto-discovered
`yamlkit.yml` is only read when present.
