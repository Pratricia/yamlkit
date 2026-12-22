# Compared with mature YAML tools

`yamlkit` is young, so the honest question is: which mature tools in other
languages solve the same problems, and what did this project learn from them?
This page lists the tools that set expectations for a YAML toolkit, the
features `yamlkit` adopted (0.1.8 added the GitHub lint annotations, the
`empty-lines` / `hyphens` rules, `--list-files`, `fmt --diff` /
`--list-different` and the shared `yamlkit.yml`; 0.1.9 added per-rule
options, `--no-config`, the `non-printable` rule, strict config validation,
alias-expansion limits, symlink-safe writes and the testing/security notes
below), and the places where it deliberately differs.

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
- **Only the options that change a rule's decision exist.** yamllint has
  option objects for all of its 23 rules; `yamlkit` supports them for
  `line-length` (`max`, `level`), `empty-lines` (`max`, `max-start`,
  `max-end`), and `hyphens` (`max-spaces-after`). Other rules still take a
  severity, because adding an option with no test would be configuration
  theatre.
- **No editor/LSP.** `lint --format json|sarif|github` gives editors and code
  scanning the same data; a language server is a separate project.

## What mature projects test and how they harden themselves

Features are only half the story. The repositories above also show what a
YAML tool is expected to survive. This is what was found (December 2026) and
what `yamlkit` changed in response.

| Project | How it is tested | Security measures |
|---|---|---|
| yamllint | One test module per rule (222 rule tests), syntax-error tests including NUL/DEL/control characters, UTF-16/UTF-32/BOM encodings, CLI exit-code tests, Python 3.10–3.15 matrix, flake8/ruff/doc8/rstcheck, self-lint, docs build + link check, `permissions: contents: read` | Uses `yaml.safe_load` for configuration, no network; `--strict` separates warnings (exit 2) from errors (exit 1) |
| yamlfmt | Unit tests, golden-file command tests (`before`/`after`/`stdout` directories), yaml-test-suite-derived parser tests, explicit limit tests for "excessive aliasing" and depth 10000, Go 1.23–1.25 matrix, license-header check | Alias-ratio and max-depth checks in its yaml.v3 fork; `disallow_anchors` option; cosign-signed checksums and SBOM-grade release artifacts; least-privilege release workflow |
| yq | Large expression/operator test suite; security advisories carry regression tests | No HTTP/network libraries at all; `--security-disable-env-ops`, `--security-disable-file-ops`, `--security-allow-write-any-path`; 2026 advisories fixed `--inplace` following symlinks, `--split-exp` path traversal and shell-output command injection |
| yaml-language-server | Unit tests per service, integration tests against the real Kubernetes JSON schema, performance-limit tests (`maxItemsComputed`) | Schema sources have explicit precedence, remote schema fetching can be disabled, modeline can disable validation, OpenSSF Scorecard 7.6 |
| Prettier | Exit-code contract tests, config precedence, CI example with `permissions: {}`, `--debug-check` semantic verification | Does not follow symlinks when expanding arguments; ignores `node_modules` by default; pinned version recommended in CI |

What `yamlkit` adopted from this round:

- **Per-rule option objects and strict config errors** (yamllint). Malformed
  `yamlkit.yml`, or a known key with the wrong type, exits `2` and names the
  field instead of silently falling back to defaults. `--no-config` skips
  discovery like Prettier.
- **Non-printable control characters are an error** (yamllint's parser
  tests). YAML 1.2 forbids NUL, C0 controls other than tab/LF/CR, DEL and C1
  controls other than NEL. The community parser accepts them silently, so
  `yamlkit` reports `non-printable` itself.
- **Alias-bomb limits** (yamlfmt/go-yaml). `resolve_aliases` stops after 64
  alias hops or 10,000 visited nodes in addition to cycle detection, so
  `get --json`, `diff --json` and `gen` stay finite on "billion laughs"
  documents.
- **Symlink-safe writes and walks** (yq's `--inplace` advisory, Prettier's
  path policy). Directory walks skip symbolic links; in-place rewrites refuse
  symlinks and non-regular files with exit `2`.
- **A second audit round (0.1.10)** checked the project against the same
  tools with adversarial inputs and a PyYAML round-trip fuzz. It found and
  fixed data-loss bugs in `--layout flow` (block scalars and `a,b` plain
  values), trailing comments duplicating or disappearing near block scalars,
  block-scalar line ranges shifting lint onto the next line, `lint --fix`
  moving a BOM after `---` and corrupting `%TAG` files, silently ignored
  invalid CLI/config values, schema length counting UTF-16 units and null
  enums, duplicate generated struct names, wildcard `set`/`unset` no-ops and
  a duplicated no-newline marker in unified diffs. A follow-up (0.1.11) fixed
  multi-document leading comments producing a phantom empty document, refused
  edits that leave an alias without its anchor, counted quoted keys in
  `key-order`, bounded sequence indexes and rejected overflowing path indexes.
  The 0.1.12 follow-up quotes newly created unsafe keys and preserves document
  comments, anchors and markers when `set` replaces the root document. 0.1.13
  collects comments inside multi-line flow collections so the formatter no
  longer drops them. 0.1.14 brings `truthy` closer to yamllint by checking
  keys by default (with a `check-keys` option) and adds `exclusiveMinimum`,
  `exclusiveMaximum`, `multipleOf`, `not` and `contains` to `check`. 0.1.15
  adds ignore/exclude globs and upward config discovery (yamllint/yamlfmt/
  Prettier parity), stricter config validation (unknown keys, rules and
  options are errors), and YAML merge-key resolution for `get`, `diff`,
  `check` and `gen`. 0.1.16 adds a linear-time regex engine for Schema
  `pattern`, `patternProperties` and `propertyNames`, practical `format`
  validators, alias-safe array de-duping in `merge`, and bounded CLI numeric
  options / boolean-flag validation. 0.1.17 makes config discovery per target
  file, so a monorepo run applies each package's nearest config
  (Prettier/yamllint-style behavior) with caching. 0.1.18 adds
  `fmt --debug-check`, a runtime semantic guard matching Prettier's
  `--debug-check` contract: re-parse both sides, compare resolved JSON values,
  and refuse to write or print a file if formatting changed it. 0.1.19 fills
  schema gaps: boolean schemas, `if`/`then`/`else`, `dependentRequired`,
  `dependentSchemas`, and `minContains`/`maxContains`. 0.1.20 adds external
  YAML Test Suite and randomized PyYAML validation plus non-small generated
  stress fixtures, fixing parser-triggered crashes/hangs, non-2 indentation
  data loss, and quadratic sort/comment/diff/merge paths; results are in
  `docs/validation.md`.
- **Configuration, testing and CI hygiene** (yamllint + yamlfmt + Prettier):
  `SECURITY.md` states the threat model; `docs/testing.md` maps the test
  groups to the mature projects; CI uses `permissions: contents: read`,
  `persist-credentials: false`, commit-SHA-pinned actions and Dependabot.
  Local `scripts/smoke.sh` covers symlink refusal, control characters,
  per-rule config and invalid config alongside the twelve subcommands.

Not applicable or not copied:

- yq needs `--security-disable-*-ops` because its expression language can
  read files, environment variables and execute commands. `yamlkit` has no
  environment, file-load or system operators, no plugin loader and no
  network client, so there is nothing to disable; its attack surface is the
  parser plus the paths given on the command line.
- yamlfmt's cosign-signed binaries and Docker image solve distribution for a
  standalone Go binary. `yamlkit` is distributed through mooncakes and
  GitHub source; the equivalent hygiene here is pinned CI actions, a clean
  licence record and reproducible local tests.
- yaml-language-server's Kubernetes schema integration needs network access
  to fetch remote schemas. `yamlkit check` stays offline; local schema files
  and local `$ref` are tested instead.

## Next steps if the project continues

- More yamllint rules where a text check is unambiguous: flow punctuation
  spacing (`colons`, `commas`, `braces`, `brackets`) needs token positions
  from the marked event stream to avoid false positives inside quoted
  scalars.
- The Schema regex subset covers common patterns and rejects lookarounds,
  backreferences and inline flags; more formats (for example `duration`,
  `json-pointer`) can be added to `schema_format.mbt` without new dependencies.
- An input-size or node-count guard in the CLI, once MoonBit's file API
  exposes size cheaply across all targets; parser depth and time remain the
  upstream libraries' responsibility.
