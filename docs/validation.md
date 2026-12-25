# External validation and non-small tests

Small hand-written examples are not enough to judge a YAML tool. This page
records the external suites, randomized corpus and non-small stress workloads
used to check `yamlkit`, what they found, and where the remaining limits are.
Everything here is reproducible from the commands below; no test data from an
external project is vendored into this repository.

## 1. YAML Test Suite (external)

Source: <https://github.com/yaml/yaml-test-suite> (MIT), `main` at commit
`da267a5c` (2025-12-25). The suite's `src/*.yaml` files define 406 cases:
332 valid documents and 74 cases tagged `error`. The temporary audit script
decoded the suite's special characters (`␣`, `»`, `↵`, `∎`, ...) and ran the
built wasm CLI on every case on 2026-12-22.

| Check | Result |
|---|---|
| Valid cases formatted by `fmt --debug-check` | 311 / 332 (21 rejected by the upstream `moonyaml` parser) |
| Crashes / hangs in `fmt` on valid cases | 0 (after the fixes below) |
| Formatted output parsed by PyYAML | 267 / 311 |
| Formatted output equal to the suite JSON under PyYAML | 226 / 231 single-document cases |
| `yamlkit get $ --json` equal to the suite JSON | **231 / 231** single-document cases |
| `lint` finds no parse error on valid cases | 305 / 332 (27 upstream `community/yaml` rejections) |
| `lint` rejects `error`-tagged cases | **74 / 74** |
| `fmt` rejects `error`-tagged cases | 45 / 74 (the `moonyaml` parser is lenient on the other 29) |
| Crashes / hangs in `lint` on valid cases | 0 |

The five cases where PyYAML's interpretation of the formatted text differed
from the suite JSON were checked directly with `yamlkit get $ --json`; all five
matched the expected JSON (PyYAML maps `!!set` to a Python set, `!!binary` to
bytes, `!!omap` to tuples, and treats `! 12` differently). The 21 valid cases
rejected by `moonyaml` are parser-feature limits (directives, tabs in some
contexts, `-` in flow sequences, multi-line unindented quoted keys, ...), not
failures in the formatting/tool layer. The 29 invalid cases accepted by `fmt`
are the same parser's leniency; `lint` still rejects all 74 because it uses
the marked event parser.

### Bugs this suite found (and fixed)

1. **Verbatim tags crashed the tool.** `community/yaml` 0.0.10 loops and
   exhausts memory on any non-empty `!<...>` tag (even `!<x>`). Every command
   that built a document tree called that parser for block-scalar detection,
   and `lint` used it for events, so files containing valid verbatim tags
   crashed `fmt`, `get`, `gen` and `lint`. `comment.mbt` now has a pure lexical
   block-scalar scanner (no parser call), and lint prepares a parser-safe copy
   that masks `!<...>` tags to same-width `!x` padding. Column/line positions
   and node boundaries are preserved.
2. **`? # comment` hung the linter.** A comment after a bare explicit-key
   indicator (`? # comment`) made `community/yaml` loop forever. The
   parser-safe copy blanks only that comment placement to spaces (same width);
   other comments stay in the copy so invalid comment placements are still
   rejected. All 74 `error` cases remain rejected by `lint`.
3. **`--indent` other than 2 could change data.** The upstream `moonyaml`
   emitter writes a nested block mapping/sequence under `-` inline and pads
   continuation lines with the indent step, which only works when the step is
   2. With `--indent 3` or `4`, `- a: 1\n  b: 2` came out misaligned and
   reparsed to a different value. `emit_stream` now gives such items a
   temporary tag so the emitter uses its valid non-compact branch (dash on its
   own line), then strips the tag. Output is valid, semantic-preserving and
   idempotent for every indent from 1 to 1000.
4. **Quadratic paths on large inputs.** Insertion sort made sorting 20,000
   keys take minutes (replaced by stable merge sort); attaching comments one
   path at a time was quadratic on thousands of commented keys (replaced by a
   trie and one document walk); `diff`/`merge` mappings used linear lookups per
   key (replaced by index maps). Numbers are in section 3.

## 2. Randomized PyYAML corpus

A temporary Python script generated 120 random documents (seeded `20261222`,
about 4,381 nodes and 48,863 bytes total) mixing nested mappings/sequences,
block and flow scalars, multi-document streams, Unicode, empty strings,
strings with commas/colons/`#`/quotes/newlines, booleans, nulls and numbers.
Each document was formatted under three profiles:

- defaults
- `--layout flow --quotes double --sort`
- `--indent 4 --quotes single --sort`

Result: **360 / 360 runs succeeded** with `fmt --debug-check`; every output
was loaded again by PyYAML and compared as JSON-sorted data, with **0
mismatches** and **0 timeouts/crashes**. (The earlier 0.1.10 audit covered 40
documents × 6 profiles; this corpus is larger and includes the indent-4
configuration that exposed bug 3 above.)

## 3. Non-small benchmark and stress results

The MoonBit `bench/` package generates the workloads in memory and writes the
same fixtures for CLI stress testing. `scripts/stress.sh` runs 24 end-to-end
checks on them; it is part of the native CI smoke job.

Fixtures: 20,000-key mappings (437,784 bytes), a 30,000-item sequence
(378,894 bytes), 10,000 commented keys (296,674 bytes), a 10,000-item flow
sequence (68,902 bytes), 1,000 documents (28,780 bytes), 150 nested levels
(24,206 bytes), a 5,000-line block scalar (163,904 bytes), and 4,000
sequence-of-mapping records (320,674 bytes).

Local Windows debug-wasm timings (`moon run bench --target wasm`, 2026-12-22):

| Operation | Input | Time |
|---|---|---|
| format mapping | 437,784 bytes | 473 ms |
| lint mapping | 437,784 bytes | 396 ms |
| get + set + emit mapping | 437,784 bytes | 269 ms |
| diff two mappings | 915,568 bytes | 671 ms |
| merge two mappings | 915,568 bytes | 603 ms |
| format 10k comments | 296,674 bytes | 313 ms |
| format 30k sequence | 378,894 bytes | 361 ms |
| format 10k flow sequence | 68,902 bytes | 68 ms |
| format 1,000 documents | 28,780 bytes | 52 ms |
| format 150 nested levels | 24,206 bytes | 11 ms |
| format 5,000-line block scalar | 163,904 bytes | 83 ms |
| format 4,000 records | 320,674 bytes | 397 ms |
| format 4,000 records, indent 4 + sort | 320,674 bytes | 316 ms |
| schema check 20k keys (propertyNames regex) | 437,784 bytes | 348 ms |

`scripts/stress.sh` passed all 24 checks on 2026-12-22 (`stress: all checks
passed`): format/debug-check/idempotency, lint, get/set, diff (20,000 changes
in 1.5 s), merge, schema check, indent-4 records, and info on the fixtures
above. The script
reports timings per step and treats any wrong exit code, missing marker or
semantic mismatch as a failure; it is intentionally not a micro-benchmark with
absolute latency thresholds.

## 4. Reproduce

```bash
moon build --target wasm
moon run bench --target wasm                       # in-memory timings
moon run bench --target wasm -- --write /tmp/yk    # write CLI fixtures
bash scripts/stress.sh                             # end-to-end stress checks
bash scripts/smoke.sh                              # normal end-to-end smoke
```

The YAML Test Suite and randomized PyYAML audits are audit-time scripts kept
outside the repository (using PyYAML only to check outputs); the repository
itself remains pure MoonBit plus shell wrappers and uses no Python runtime.

## 5. Claim-vs-behaviour adversarial audit (0.1.21)

A temporary Python harness ran 30 groups / 592 assertions against the built
CLI, each derived from a written contract in `README.md`, `docs/cli.md`,
`docs/rules.md`, `docs/design.md` or the tests, on 2026-12-24. Groups covered:

- CLI usage, exit codes, `--flag=value`, `--`, option bounds and every
  command's `--help`;
- path quoting/escapes/empty keys/wildcards, `get` modes and documents,
  merge keys, alias limits and dangling aliases;
- `set` typing, unsafe-key quoting, root replacement, wildcards, empty
  collections, stream edits, alias-preserving edits and index bounds;
- `fmt` read-only modes, unified-diff context, flow safety, quotes, sort
  order/comments/config override, indents 1–1000 (sampled), `--debug-check`,
  and YAML 1.2 edge scalars;
- all 18 lint rules, severity filters, JSON/SARIF/GitHub output, `--fix`
  safety, CRLF/block-scalar line numbers, directory walking, CLI excludes and
  config ignore patterns;
- nearest-config discovery in a monorepo, CLI overrides, 15 malformed-config
  classes, and `--config`/`--no-config`;
- `merge` deep/array/alias semantics and stream/anchor refusal, `diff`
  text/JSON/streams/type changes, schema core/advanced keywords, regex
  patterns including a hostile one, format validators, multi-document
  findings, `gen`, `info`, `rules` and `version`.

Two real defects and two documentation mismatches were found:

1. **Comment after `---` did not follow its key under `fmt --sort`.** The
   upstream tree parser stores a comment after `---` in the document leading
   block. Sorting could leave the comment at the top while its key moved to
   the end, and a second `fmt` moved the first sorted key's comment above
   `---`, so formatting was not idempotent. `attach_comments` now separates
   pre-marker headers from post-marker comments; comments after `---` attach
   to the first key and follow it. `set $` keeps such leading comments by
   taking them from the old first child in `keep_root_meta`.
2. **Multi-document "untouched" wording was stronger than the code.** Edits
   re-emit the stream from the parsed trees: other documents keep their
   content, comments and markers, but whitespace normalises. `docs/cli.md`,
   `docs/design.md` and the proposal notes now state this, and the external
   "逐字节保留" claim was removed.
3. **Unresolved aliases resolve to `null`.** This was already documented in
   `docs/design.md` (cycle, missing anchor, depth or node budget) but not in
   `docs/cli.md`; the CLI reference now states it.
4. **Test expectations corrected** for alias-safe `set` (an anchor is kept when
   its value is replaced, so the alias stays valid), `fmt --diff` context line
   numbers (change on line 6 gives `@@ -3,7 +3,7 @@`), `check` schema/config
   file exclusion, and `diff` clean output ("No structural changes.").

After the fixes all 30 groups / 592 checks pass, together with the 162 MoonBit
tests, `scripts/smoke.sh`, `scripts/stress.sh` and the 360-run PyYAML audit.

## 6. Second adversarial audit: 100 groups (0.1.22)

A second temporary Python harness ran **100 groups / 1,348 assertions** on
2026-12-24, focused on areas the first 30 groups did not cover:

| Groups | Area |
|---|---|
| 1–20 | Block/folded scalars, flow nesting, special/control/Unicode strings, quoted-key sorting with comments, sequence-item comments, trailing/empty docs, directives/BOM, explicit/complex keys, anchors/tags, indent/quote profiles, multi-file checks |
| 21–35 | Every lint rule at its boundaries: spaces/tabs, 120/121 line length, final newline, CRLF block line numbers, directives, empty/comment-only docs, nested/quoted/flow duplicates, key-order nesting, truthy variants, octal/sexagesimal forms, comment spacing, empty-lines/hyphens options, DEL/C0/C1/NEL, parse-error text passes, multi-doc severity and `--fix` |
| 36–50 | Path quoting/escapes/indexes/wildcards, typed scalars, JSON escaping, deep merge keys, documents/empty docs, typed `set`, unsafe new keys, sequence/wildcard edits, compatible root tags, BOM/CRLF `-i`, unset shifts/no-ops, stream comments/markers, invalid paths, anchor-preserving edits, deep paths and index caps |
| 51–60 | Scalar/sequence/mapping merges, recursive `--append-arrays` de-duping, merge keys/anchors, multi-overlay `-i`, empty mappings, stream refusal; array/nested/type-change/stream diff operations, quoted paths and Unicode keys |
| 61–75 | All schema types (including integer 1.0), deep enum/const equality, property/pattern/additional interplay, numeric bounds and multipleOf, Unicode lengths, arrays/uniqueItems, bounded contains, allOf/anyOf/oneOf/not, conditionals, dependencies, regex subset rejection/linear hostile input, all formats, local `$ref` (missing/remote), multi-doc and ignore handling, malformed/oversized schemas |
| 76–90 | `gen` nested types/naming/collisions/flags, `info` counts/dirs, `rules`/`version`/help flags, config forms/precedence/excludes/14 error classes, CLI argument edges, multi-file exits, BOM/Unicode/control JSON, directory walking extensions, alias-bomb commands, deep nesting, symlink refusal when available, verbatim tags/`? #` parser edges |
| 91–100 | Repository examples end to end, aliases (`-q`, `-d`, `-l`, `-i`, `--in-place`, `--ignore`, `--max-severity`), default rule boundaries, full exit-code matrix, JSON validity on tricky content, fmt/lint-fix/roundtrip matrices across all examples, merge associativity and diff properties, and 45 PyYAML roundtrips across edge documents and profiles |

Real defects found and fixed:

1. **`--quotes single` corrupted line-break controls.** CR, NEL, U+2028 and
   U+2029 were emitted as raw line breaks in single-quoted scalars and
   normalised by parsing; `--debug-check` refused, but plain `fmt` would
   write changed data. Strings containing them now use double quotes.
2. **A leading comment on the sorted first key of a sequence item produced
   invalid YAML.** The compact form emitted `-   # comment` followed by an
   unindented key. Such items now use the `-`-on-its-own-line branch; the
   comment scanner also tracks bare `-` items so the non-compact output is
   idempotent.
3. **Lines starting with `#` inside multi-line quoted scalars became
   standalone comments.** The comment pass now tracks block-context quote
   state across physical lines, so such lines stay scalar data and are not
   duplicated.
4. **Bracketed path segments did not decode escaped quotes.**
   `$["a\"b"]` and `$['it''s']` failed with "unclosed `[`"; bracket scanning
   now skips backslash escapes and doubled single quotes just like plain
   quoted segments.
5. **Fractional sexagesimals were missed.** `1:30.5` is a YAML 1.1
   sexagesimal float; the lint rule now accepts an optional fractional part.
6. **`set $` could write incompatible root tags.** Replacing `&root !!map`
   with a scalar produced `!!map &root 5` (invalid). Anchors are always kept;
   a tag is kept only when the new root has the same kind.
7. **`diff` single document vs stream used whole-root replacement.** When
   either side had several documents it now compares document sequences
   positionally, so adding document 2 is `+ [1]`.
8. **Config BOM broke discovery.** A UTF-8 BOM on `yamlkit.yml` made the
   first key `\ufeffrules`, an unknown config key; config text is stripped of
   a BOM before validation.
9. **`version --help` printed the version** and stray arguments were ignored;
   `version` now parses help and rejects extra arguments. Help text for set,
   unset and merge now names the documented `--in-place` alias.
10. **Docs aligned:** `--quotes minimal` keeps existing quotes (adding only
    where required), `--quotes single` fallback, `comment-spacing` is
    standalone-comment scope, and compatible root tags on `set $`.

After fixes, all 100 groups / 1,348 checks pass, together with the 592
checks of the first audit, 170 MoonBit tests, `scripts/smoke.sh`,
`scripts/stress.sh` and the 360-run PyYAML corpus.

## 7. Third adversarial audit: 100 groups (0.1.23)

A third temporary Python harness ran **100 groups / 1,455 assertions** on
2026-12-24 over deeper edges not exercised before:

| Groups | Area |
|---|---|
| 1–20 | Block scalar headers/chomping/explicit indent, empty/folded blocks, all YAML double-quote escapes, single-quoted folding, multiline plain scalars, YAML 1.1/1.2 scalar spellings, flow trailing commas/anchors/tags, block indentation shapes, explicit/complex keys, multi-doc markers, directives, anchor redefinition and merge keys, cycles/dangling aliases, empty/comment-only documents, BOM/CR/CRLF/Unicode, weird keys, parser-risk inputs |
| 21–40 | Duplicate-key comments and sorting, Unicode key order, EOF/comments between docs, flow anchors/merge keys, flow fallback, block-from-flow, quote matrix with controls, indent 999/1000, debug-check profile matrix, read-only directory modes, write failures/read-only/symlink, relative `--config`, README example output, trailing comments without newline, BOM/CRLF, empty docs, deep comment sorting, root tags/anchors |
| 41–55 | Config severity/precedence, diagnostic columns/order, multi-file `--fix`, block-scalar `--fix`, trailing spaces inside quoted/flow/comments, Unicode line length, document start/empty docs, duplicate variants, nested key-order, truthy in keys/flow, comment/hyphen/empty-line edges, non-printable columns/code points, parse-error text passes, config ignore lists, all output formats on clean/multi-file |
| 56–70 | `get --all` JSON/YAML/raw, path escapes/brackets/wildcards, scalar rendering and JSON indent, alias/merge/custom tags, `set` value parser (block/stream/collection/comment), 36 special new keys, wildcards/indexes, `set $` root tags/anchors/streams, `unset` sequence/map/anchor edges, stream comments/empty doc, `-i` BOM/CRLF/errors/symlink, malformed paths, alias/merge values, anchored edits, diff-path roundtrips |
| 71–80 | Merge null/scalar/array roots, recursive append de-dupe, overlay anchors/dangling/cycles, `-i` BOM/CRLF/multiple overlays, dash filenames and config independence, mapping/array/stream diff edges, NaN/type/alias/merge/tag semantics, special-key diff paths |
| 81–90 | `$ref` chains/siblings/root recursion/pointer escapes, type arrays/nullable/integer edges, multipleOf/Unicode/regex patterns, RFC 3339 lowercase/leap/space times, all formats, conditionals/dependencies/contains, schema BOM/CLI paths, alias/merge/cycle check, message paths and multi-doc JSON paths, regex subset rejection |
| 91–100 | Generated MoonBit code compiled in fresh projects with `@json`, gen type/shape edge cases, info counts, global CLI/help/flag ordering, config discovery precedence + CRLF/BOM/exclude strings, 18 malformed config classes, file I/O/security/symlinks, resource limits (alias bombs, 300 levels, hostile regex), docs/rules/help/link contract matrix, and 100 new-seed random documents × 3 profiles (300 PyYAML roundtrips) |

Real defects found and fixed:

1. **Raw control/line-separator output.** `moonyaml` writes DEL, C1, CR and
   NEL/LS/PS raw inside double quotes; DEL/C1 made invalid YAML and NEL/LS/PS
   were line-wrapped with indentation spaces. Scalars with these characters
   are now forced double-quoted, NEL/LS/PS use document-unique private-use
   placeholders through emission, and all are emitted as `\xNN`/`\uNNNN`.
2. **`--sort` could move an alias above its anchor.** A pair using `*a` could
   be sorted before the sibling pair defining `&a`, breaking other readers.
   A mapping whose sorted order would do that now keeps its input key order.
3. **NaN compared unequal to itself.** `diff` on `.nan` vs itself reported a
   change and `fmt --debug-check` rejected `.nan`; JSON comparisons now use
   `json_equal`, treating NaN as equal to NaN.
4. **Empty-doc comments were duplicated across documents.** The upstream
   parser copies leading comments of an empty document into both neighbours;
   comment ownership is now reconstructed by the lexical scan, with empty-doc
   comments kept once.
5. **Duplicate-key comments were copied to every pair and grew per format.**
   A path now applies its comments once (first occurrence), respecting
   comments the parser already kept on later duplicates.
6. **`comment-spacing` column/fix corruption on trailing whitespace.** `#bad
   \t` reported the trailing offset as the column and `--fix` inserted a space
   inside the word (`#ba d`). The column is now leading indent + 1.
7. **`set` left `Null`, `TRUE`, `FALSE`, `Yes`, `No`, `On`, `Off` unquoted
   as new keys**, so they parsed as null/boolean keys. Keyword check is now
   case-insensitive.
8. **Schema files with a UTF-8 BOM were rejected** (`cannot parse the
   schema`); the schema loader now strips a BOM like configs and data files.
9. **`rules` ignored stray arguments** and help text omitted documented
   `--ignore`, `--max-severity`, `--quiet`, `--strict` aliases; both fixed.
10. Known upstream limit recorded: `lint` reports `parse-error` on a document
    with multiple `%TAG` directives even though YAML allows them; `fmt`/`get`
    still handle such documents. This comes from `community/yaml` 0.0.10.

After fixes, all 100 groups / 1,455 checks pass, together with the earlier
592- and 1,348-check audits, 179 MoonBit tests, `scripts/smoke.sh`,
`scripts/stress.sh`, the 360-run PyYAML corpus and two compiled generated-code
projects.

## 8. Fourth adversarial audit: 1,000 groups (0.1.24)

A fourth temporary Python harness ran **1,000 independent groups / 3,380
assertions** on 2026-12-25 (deterministic randomized seeds included), after
the first three audits:

| Groups | Area |
|---|---|
| 1–100 | Formatter scalars, keys, block scalars, flow/block layout, BOM/CRLF, tags/directives, internal marker collisions |
| 101–200 | Comment placement, sorting/flow/indent interactions, lexical `#` lookalikes, duplicate/empty-doc regression, shebang, marker-line comments |
| 201–300 | Every lint rule at boundaries, config severities/options, fix behavior/idempotence, JSON/SARIF/GitHub/text output shapes |
| 301–400 | Path syntax/escapes/wildcards/malformed suffix, get/alias/merge/cycle, set/unset values/padding/documents/in-place/symlink, root metadata |
| 401–500 | Merge types/anchors/dangling refusal/comments/append de-dupe, diff roots/streams/arrays/special paths/NaN/tags/exit codes |
| 501–700 | Full schema subset (booleans, types, enum/const, numbers, strings, arrays, objects, dependencies, conditionals, combinators), refs/pointers/cycles, regex subset + escapes, all format validators, check CLI |
| 701–800 | gen types/names/reserved keywords/reserved type names/compiled projects, info counts/directories/symlinks, config discovery/precedence/validation/ignore globs/CLI overrides |
| 801–900 | Global/command flags, option forms/bounds/choices, missing/directory/invalid UTF-8/BOM/CRLF/symlink/read-only I/O, resource limits, docs/help/rules/README links and examples |
| 901–1000 | 50 randomized docs × profiles (PyYAML data, idempotence, lint/info/self-diff), 25 randomized get→set→diff→unset workflows, 25 randomized merge/append-merge reference comparisons |

Real defects found and fixed in this round:

1. **`to_yaml` raw controls** (`get --yaml`/`merge`/library) — routed through
   safe stream emission.
2. **Compact-break tag stripped user data** — marker now chosen absent from
   the document.
3. **Unsupported regex escapes accepted as literals** — `\1`, `\b`, `\xNN`,
   `\uNNNN`, `\p{...}`, `\k<...>` now rejected.
4. **Lint `empty-document` on explicit empty string root** — only plain empty
   scalar counts as empty.
5. **Lint `document-start` accepted `---foo`** — real marker required.
6. **Lint quote/plain continuation false positives** — `tabs`,
   `comment-spacing`, `hyphens` use quote/flow/node context; tabs in quoted
   separation masked for the event parser; text rules still run after
   `parse-error`.
7. **`lint --fix` removed NBSP** — trims only ASCII space/tab.
8. **Partial merge sequence dropped non-mapping items** — kept whole as an
   ordinary key.
9. **`gen` emitted some reserved keywords / built-in type names** — full
   keyword list plus `_` suffix for reserved types; generated projects compile.
10. **Mixed CLI `--ignore`/`--exclude` lost order** — argument order preserved.
11. **Schema NaN/non-finite equality** — `const`/`enum`/`uniqueItems` use
    `json_equal`; `integer` rejects `.inf`/`-.inf`/`.nan`.
12. **`set` sequence gap copied the value into gaps** — gaps are `null`.
13. **`set` malformed YAML / empty values** — fallback and empty strings are
    double-quoted.
14. **Comment preservation gaps** — block-scalar headers, empty `key:` values,
    sequence dashes/empty items, property-only lines, `---` markers, shebang
    `#!`, empty-document markers, marker-less multi-doc idempotence and
    colons inside root flow braces.
15. **Path trailing junk** — `"a"b`, `["a"b]`, `a[0]b` now exit 2.

After the fixes all 1,000 groups / 3,380 checks pass. Together with the first
three audits the cumulative claim-vs-behaviour evidence is **1,230 groups /
6,775 checks** (592 + 1,348 + 1,455 + 3,380), alongside 196 MoonBit tests,
`scripts/smoke.sh`, `scripts/stress.sh`, the 360-run PyYAML corpus and the
generated-code projects compiled by the audit.

## 9. Honest limits

- `yamlkit` does not vendor a parser; parser-level conformance is bounded by
  `moonyaml` and `community/yaml`. The suite numbers above state exactly where
  they are lenient (29 invalid cases accepted by `fmt`) or strict (21 valid
  cases rejected by `moonyaml`).
- Non-2 indentation emits nested block collections under `-` on their own line
  (`-\n    key: value`) rather than compact `- key: value`, because the
  upstream emitter's compact form is unsafe when the indent step is not 2.
- Timings are from a debug wasm build on one Windows machine; use them for
  regression watching, not cross-language benchmark claims.
