# Third-party software

yamlkit is Apache-2.0. It uses the following published packages as libraries.
No source code from them is copied into this repository; they are resolved by
`moon` from mooncakes.io and called through their public APIs.

| Package | Version | Licence | How yamlkit uses it |
|---|---|---|---|
| [`moonbitstack/moonyaml`](https://github.com/moonbitstack/moonyaml) | 0.2.2 | Apache-2.0 | Parses YAML into its `Node` tree (preserving anchors, tags, quoting and line-end comments) and emits the tree back. Used by `fmt`, `get`, `set`, `unset`, `merge`, `diff`, `info`, `gen` and the stream helpers. |
| [`moonbit-community/yaml`](https://github.com/moonbit-community/yaml.mbt) | 0.0.10 | MIT | Provides the marked event stream (line and column per token) that `lint` walks, and the block-scalar line ranges used by the comment pass. |
| [`moonbitlang/x`](https://github.com/moonbitlang/x) | 0.5.10 | Apache-2.0 | File-system access (`@fs.read_file_to_string`, `write_string_to_file`, `read_dir`, `is_dir`) in the CLI. |

Upstream licence texts are in the respective repositories and in the
`.mooncakes/` cache created by `moon update`:

- `moonbitstack/moonyaml` — Apache License 2.0
- `moonbit-community/yaml` — MIT License
- `moonbitlang/x` — Apache License 2.0

## What is original here

The tool layer is original work: the 18 lint rules and their documentation,
the path grammar and tree mutations, the formatting profiles, the comment
reattachment pass, multi-document stream handling, the JSON Schema subset
validator, the MoonBit type generator, the diagnostic renderers, the CLI, and
the test suite.

The project deliberately uses the existing YAML parsers instead of writing
another one. The ecosystem already contains several; the gap this project fills
is the tooling above them (see the ecosystem audit in `README.mbt.md`).
