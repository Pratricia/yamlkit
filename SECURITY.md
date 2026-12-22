# Security

`yamlkit` reads YAML files and rewrites only the files you name with `-w`,
`--write`, `-i` or `--fix`. This page states what it does to stay safe, what
it does not promise, and how to report a problem.

## Reporting a vulnerability

Please report security issues privately through GitHub's private
vulnerability reporting on <https://github.com/Pratricia/yamlkit/security>
rather than in a public issue. Include the version (`yamlkit version`), the
input file or command, and what happened. Supported releases are the latest
`0.1.x` on mooncakes and `main`.

## Design properties

- **No network, no shell, no evaluation.** There is no HTTP client, no
  subprocess call, no expression evaluator, no environment-variable
  interpolation and no plugin loading. Input YAML is data, never code.
- **Local files only.** Commands read the paths given on the command line or
  found by walking the named directories. Directory walks skip `.git`,
  `.hg`, `.svn`, `_build`, `.mooncakes` and `node_modules`, and do not follow
  symbolic links. Explicitly named files are read as given.
- **In-place writes are symlink-safe.** `fmt -w`, `lint --fix`, `set -i`,
  `unset -i` and `merge -i` refuse to write through a symbolic link or to a
  non-regular file (directory, socket, pipe, device), and exit `2` with a
  message instead. This closes the same class of issue yq fixed for
  `--inplace` in 2026.
- **Bounded alias expansion.** YAML anchors can describe exponential growth
  ("billion laughs"). `get --json`, `diff --json`, `gen` and schema checks
  resolve aliases through `resolve_aliases`, which stops after 64 alias hops
  or 10,000 visited nodes, stops cycles by anchor name, and turns aliases it
  could not expand into null placeholders so a later JSON conversion cannot
  expand them unbounded from the anchor map. The formatter and editor keep
  aliases as written and never expand them. `merge --append-arrays` compares
  array items with a structural walk instead of expanding aliases through
  `to_json`, so a chained-anchor item cannot blow up during de-duplication.
- **Regex and numeric work are bounded.** Schema `pattern` /
  `patternProperties` use a Thompson NFA with at most 50,000 instructions and
  quantifier bounds of 1000, simulated as a state set in linear time, so
  catastrophic backtracking and oversized counted repetitions are rejected or
  avoided. CLI integer flags reject values outside Int32 range instead of
  wrapping, and `--indent` is capped at 1000 so a typo cannot allocate an
  enormous padding string.
- **Conservative fixes.** `lint --fix` only repairs rules with one
  unambiguous answer (line endings, trailing whitespace outside block
  scalars, final newline, document start, comment spacing). It never
  requotes `yes`/`no`, `0755` or a timestamp.
- **Configuration is checked.** A `yamlkit.yml` that is not valid YAML, has
  an unknown top-level key, rule, rule option or `format` key, has the wrong
  type or an invalid value (unknown severity, out-of-range option, bad
  layout/quotes, indent below 1, malformed `ignore`/`exclude`), makes `lint`,
  `fmt` and `check` exit `2` and name the field. `--no-config` skips the file.
  Auto-discovery walks up from each target file's directory and only reads
  existing config files; ignore patterns are matched lexically against relative paths
  and never cause files to be opened or skipped for safety checks (symlinks
  and non-regular files are still refused on write).
- **No hidden characters pass silently.** Control characters YAML 1.2 forbids
  (C0 other than tab/LF/CR, DEL, C1 other than NEL) are reported as the
  `non-printable` lint rule even though the underlying parser accepts them.
- **Escaped output.** `--format github` escapes `%`, CR, LF and the workflow
  command separators before printing file names and messages; JSON and SARIF
  are serialized by `moonbitlang/core/json`, not string concatenation.
- **Least-privilege CI.** The GitHub Actions workflow has
  `permissions: contents: read`, disables persisted credentials on checkout,
  pins every action to a commit SHA, and lets Dependabot update those pins.

## Known limits

- `yamlkit` is not a sandbox. A huge input, deeply nested document or very
  long line can still consume CPU and memory in the YAML parser or emitter
  before yamlkit sees it; there is no timeout or input-size limit yet. Run it
  on files you would open in an editor, and use container limits when
  processing untrusted bulk input.
- `fmt` preserves tags and anchors it does not understand rather than
  validating them; `check --schema` does not fetch remote `$ref`.
- `--format sarif` and `--format json` contain the input file path and lint
  messages verbatim (properly serialized); treat them like build logs.
- Writing is direct, not atomic: an interrupted write can leave a truncated
  file. Keep files under version control, as with any formatter.
