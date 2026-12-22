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

## 5. Honest limits

- `yamlkit` does not vendor a parser; parser-level conformance is bounded by
  `moonyaml` and `community/yaml`. The suite numbers above state exactly where
  they are lenient (29 invalid cases accepted by `fmt`) or strict (21 valid
  cases rejected by `moonyaml`).
- Non-2 indentation emits nested block collections under `-` on their own line
  (`-\n    key: value`) rather than compact `- key: value`, because the
  upstream emitter's compact form is unsafe when the indent step is not 2.
- Timings are from a debug wasm build on one Windows machine; use them for
  regression watching, not cross-language benchmark claims.
