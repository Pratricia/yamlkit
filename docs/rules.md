# Lint rules

`yamlkit lint` runs two passes over one file:

1. **Structure.** The document is parsed with `moonbit-community/yaml`, which
   reports the line and column of every token. Rules that need to know what a
   scalar *is* — a key, a value, a repeated key — read this marked event
   stream.
2. **Text.** Lines, indentation, comments and line endings are checked
   directly. Lines that belong to a block scalar (`|`, `>`) are skipped by the
   text pass: the contents are data, not YAML.

Every diagnostic has a file, a 1-based line, a 1-based column, a rule name, a
severity and a message. `--format json`, `--format sarif` and `--format github`
expose the same data to other tools; `github` prints workflow annotations such
as `::warning file=...,line=...,col=...::[rule] message`.

Default severities are listed below. `yamlkit.yml` can change any of them to
`off`, `info`, `warning` or `error`.

## trailing-spaces (warning)

A line ends with a space or a tab. It is invisible, it makes diffs noisy, and
some editors strip it on save, which turns a review into a guessing game.

```yaml
# bad
name: demo␠

# good
name: demo
```

Fixed by `--fix` outside block scalars.

## tabs (error)

A tab in indentation is not YAML. Parsers disagree about it, so the file works
in one tool and fails in another. Rule: indentation is spaces only.

Tab characters *inside* a quoted string or a block scalar are fine and are not
reported.

Not fixed automatically: replacing a tab with the right number of spaces is a
guess.

## line-length (warning)

The line is longer than `max-line-length` (default `120`). Long lines are hard
to review and wrap badly in terminals.

Not fixed automatically.

## final-newline (warning)

The file does not end with `\n`. A missing final newline shows up as a spurious
diff line in almost every version control system, and some tools glue the next
file's first line onto it.

Fixed by `--fix`.

## crlf (warning)

The file uses `\r\n`. YAML permits it, but mixed line endings are a classic
merge conflict, and tools that count lines (including the marked event stream)
can disagree by one.

Fixed by `--fix`, which rewrites the file with LF.

## document-start (warning)

The stream starts with content but no `---`. Without the marker, a file that
begins with a scalar looks like a fragment, and a mistake in the first line is
harder to spot.

```yaml
# bad
name: demo

# good
---
name: demo
```

A leading `%YAML` or `%TAG` directive satisfies the rule. Fixed by `--fix`.

## empty-document (warning)

A document between `---` markers has no content: a stray separator was
probably left behind.

Not fixed automatically: deleting a document changes the stream's shape, and
`---\n---` might mean something to whoever wrote it.

## duplicate-key (error)

A mapping repeats a key. YAML says the last one wins, which silently discards
the first value — a very common cause of "but I changed the config" bugs.

```yaml
# bad
image: nginx:1.25
image: nginx:1.27

# good
image: nginx:1.27
```

The message names the line of the first definition. Not fixed automatically.

## key-order (off)

Keys of a mapping are not in ascending order. Off by default because order can
carry meaning in some formats; turn it on for configuration trees.

`yamlkit fmt --sort` fixes a whole file; `lint --fix` does not reorder keys.

## truthy (warning)

A plain scalar such as `yes`, `no`, `on` or `off` is a boolean in YAML 1.1 and
a string in YAML 1.2 — and, worse, `y`, `Y`, `n`, `N` are booleans in some
1.1 parsers. A configuration file that means the string `"no"` must quote it.

```yaml
# bad: parsed as false by many tools
mode: off

# good
mode: "off"
```

Not fixed automatically: quoting may not be the author's intent.

## octal-like (warning)

A plain scalar like `0755` is octal in YAML 1.1, so `0755` becomes `493`. File
permissions and version numbers are the usual victims.

```yaml
# bad
mode: 0755

# good
mode: "0755"
```

Not fixed automatically.

## sexagesimal (info)

`1:30` is a base-60 number in YAML 1.1, so a time-like string silently becomes
`90`. Quoting keeps it a string; the rule is informational because the value
is rarely used as a number.

Not fixed automatically.

## comment-spacing (warning)

A comment starts with `#` and no space, which reads like a commented-out
directive rather than prose. `#!` (shebang), `##` (decorative) and `# ` are
accepted.

```yaml
# bad
#note

# good
# note
```

Fixed by `--fix`.

## empty-lines (warning)

More than two blank lines in a row, or a blank line at the very start or end of
the file. Long runs of blank lines push related keys off one screen and hide
accidental deletions; blank lines at the edges are noise in every diff.

```yaml
# bad
---
a: 1



b: 2

# good
---
a: 1

b: 2
```

Blank lines inside a block scalar are content and are never reported or
counted. Not fixed automatically: removing a blank line changes the line
numbers a reviewer may be looking at.

## hyphens (warning)

A block sequence entry has more than one space after `-`. One space is the
conventional indent, and extra spaces make sibling entries line up differently
from their keys.

```yaml
# bad
list:
  -  one

# good
list:
  - one
```

Not fixed automatically, because a file that aligns nested content under the
`-` on purpose would be rewritten in more places than the flag points at.

## multi-document (info)

The stream holds more than one document. Perfectly legal YAML, but tools that
read "the document" only see the first one, which is a surprise worth
reporting at info level.

Not fixed automatically.

## parse-error (error)

The file does not parse. The diagnostic carries the parser's message and
position, and the text rules still run afterwards, so a file with one typo
gets one error instead of silence.

## Fixing

`yamlkit lint --fix` applies only the repairs that cannot change meaning:

| Rule | Fixed |
|---|---|
| `trailing-spaces` | yes, outside block scalars |
| `final-newline` | yes |
| `crlf` | yes |
| `document-start` | yes |
| `comment-spacing` | yes |
| everything else | reported, left to a human |

After fixing, the remaining diagnostics are printed and the exit code still
says whether anything is left.
