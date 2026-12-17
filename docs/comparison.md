# Compared with mature YAML tools

`yamlkit` is young, so the honest question is: which mature tools in other
languages solve the same problems, and what did this project learn from them?
This page lists the tools that set expectations for a YAML toolkit, the
features `yamlkit` adopted (0.1.8 added the GitHub lint annotations, the
`empty-lines` / `hyphens` rules, `--list-files`, `fmt --diff` /
`--list-different` and the shared `yamlkit.yml`), and the places where it
deliberately differs.

| Tool | Language | What it is known for | What `yamlkit` adopted |
|---|---|---|---|
| [yamllint](https://github.com/adrienverge/yamllint) | Python | A large rule set, per-rule options, config file, `parsable` / `standard` / `github` outputs, `--list-files` | Rule style and names (`trailing-spaces`, `truthy`, `octal-like`, `key-order`, `empty-lines`, `hyphens`, …), `--format github` annotations, `--list-files`, `yamlkit.yml` auto-discovery, `--min-severity` |
| [yamlfmt](https://github.com/google/yamlfmt) | Go | Format / lint / dry-run modes, recursive directories, config file, exclude patterns | Recursive directory arguments, `--check`, unified `--diff` output, `-l` / `--list-different`, `format:` section in `yamlkit.yml` |
| [gofmt](https://pkg.go.dev/cmd/gofmt) | Go | `-d`, `-l`, `-w`, idempotent formatting, exit code when files differ | `fmt -d` / `-l` / `-w` semantics, idempotency as a test, unified diff with three lines of context |
| [prettier](https://prettier.io/docs/cli) | JavaScript | `--check`, `--write`, `--list-different`, config with CLI override, exit codes 0 / 1 / 2 | Exit-code contract (`0` clean, `1` findings or difference, `2` usage or I/O), `--list-different`, CLI flags overriding the config file |
| [yq](https://github.com/mikefarah/yq) | Go | Path expressions, multi-document streams, comment and anchor preservation, in-place edits | Path grammar (keys, `[n]`, quoted keys, `*`, `$`), `--document N`, `-i` edits, `--sort` formatting, comment reattachment, multi-document safety |
| [yaml-language-server](https://github.com/redhat-developer/yaml-language-server) | TypeScript | Schema validation and editor intelligence | Offline JSON Schema subset in `check` (`$ref`, `allOf`, `anyOf`, `oneOf`, `const`, `uniqueItems`, ranges), `--format json` for tooling |

## What was learned, concretely

**From yamllint — diagnostics are a product, not a print statement.**
Before this comparison `yamlkit lint` had text output only. It now has four
renderers (`text`, `json`, `sarif`, `github`), lists the files it would visit
with `--list-files`, discovers `yamlkit.yml` in the working directory, and
carries two more yamllint-style text rules: `empty-lines` (more than two
consecutive blank lines, or a blank line at the start or end of the file) and
`hyphens` (more than one space after `-` in a block sequence). Both skip block
scalars, because a blank line or `-  x` inside `|` is data.

**From yamlfmt and gofmt — a formatter needs a read-only story.**
`yamlkit fmt` gained `--diff` / `-d` (unified diff, three lines of context,
`--- a/path` / `+++ b/path`, `\ No newline at end of file` when needed) and
`-l` / `--list-different` (print paths that would change). Both are read-only
and exit `1` when something differs, so a CI job can use them without writing
to the checkout. `--check` remains the plain "would be reformatted" message.

**From prettier — one configuration file, CLI wins.**
`yamlkit.yml` can now carry both lint and format settings:

```yaml
max-line-length: 100
rules:
  key-order: warning
format:
  indent: 2
  layout: auto
  quotes: minimal
  sort: true
```

`lint` and `fmt` both look for `yamlkit.yml` when `--config` is not passed,
and an explicit flag (`--sort`, `--no-sort`, `--quotes`, …) overrides the
file. This mirrors prettier's `cli-override` precedence.

**From yq — documents are plural and comments are part of the file.**
`--document N` selects one document of a stream; edits write the others back
byte-for-byte; `diff` compares documents by position; a comment pass
reattaches standalone comments to their nodes before a rewrite. `fmt --sort`
moves a comment with its key instead of leaving it behind.

**From yaml-language-server — validation should be scriptable.**
`check` validates every document, supports local `$ref` and the combinators
configuration files reach for, and can emit JSON objects for another program
to consume. It is intentionally offline: remote `$ref` is not fetched, which
keeps a check reproducible with no network.

## Where yamlkit deliberately differs

- **No full expression language.** yq's `eval` is a programming language.
  `yamlkit` supports paths (`a.b[0]`, quoted keys, `*`, `$`) and edits, which
  covers configuration work without a second grammar to learn. Anyone who
  needs arbitrary transformations can use the library API.
- **No stdin yet.** The MoonBit native runtime does not expose standard
  input in the version this project targets; yamlfmt and prettier support
  `-` / `-in`. Directory arguments and `--eval` style literals are the current
  answer. This is a runtime limitation, tracked in the README Limits.
- **No per-rule option objects yet.** yamllint allows options such as
  `line-length: {max: 80, allow-non-breakable-words: true}`. `yamlkit.yml`
  currently maps a rule to a severity only. The defaults are chosen to match
  the common yamllint defaults (`line-length` 120 here, because
  configuration files tend to have long image names and URLs).
- **No editor/LSP.** `lint --format json|sarif|github` gives editors and code
  scanning the same data; a language server is a separate project.

## Next steps if the project continues

- `--exclude` patterns and `.gitignore`-style excludes for directory walks
  (yamlfmt has both).
- More yamllint rules where a text check is unambiguous: flow punctuation
  spacing (`colons`, `commas`, `braces`, `brackets`) needs token positions
  from the marked event stream to avoid false positives inside quoted
  scalars.
- Schema `pattern` and `format` keywords would need a small regex engine or a
  documented subset; `check` stays dependency-free for now.
