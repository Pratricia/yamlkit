// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// YAML 1.2 conformance cases drawn from the shapes yaml-test-suite and
/// yamllint's parser tests exercise: flow and block collections, explicit
/// keys, block-scalar chomping, anchors, directives, non-printable input and
/// alias bombs.  These sit beside the feature tests; each one states the
/// property that must hold, not a pretty-printed snapshot.

///|
test "conformance: formatting preserves the JSON value of a corpus" {
  let style = @yamlkit.default_style()
  let cases = [
    "a: 1\nb:\n  - x\n  - y\n", "flow: {a: [1, 2, 3], b: {c: true}}\n", "quoted: \"hello\\nworld\"\nunicode: \"héllo 🚀\"\n",
    "literal: |\n  line one\n  # not a comment\n  line three\n", "folded: >-\n  one\n  two\n\n  three\n",
    "anchors:\n  base: &b\n    x: 1\n  copy: *b\n", "script: |+\n  keep\n\n\n", "? explicit\n: value\n",
    "nulls: [~, null]\nbooleans: [true, false]\n", "empty_map: {}\nempty_seq: []\n",
  ]
  for source in cases {
    let formatted = @yamlkit.format_source(source, style) catch { _ => "" }
    assert_true(formatted.length() > 0)
    let before = @yaml.parse(source)
    let after = @yaml.parse(formatted)
    assert_eq(@yamlkit.to_json_text(before, 2), @yamlkit.to_json_text(after, 2))
  }
}

///|
test "conformance: formatting is idempotent across layouts and quotes" {
  let styles = [
    @yamlkit.default_style(),
    @yamlkit.style_from_options(2, "block", "double", true),
    @yamlkit.style_from_options(4, "flow", "single", false),
  ]
  let cases = [
    "b: 2\na:\n  - one\n  - two\nnested:\n  z: 1\n  y: 0\n", "flow: {a: [1, 2, 3], b: {c: true}}\n",
    "text: |\n  first\n  second\n# trailing comment\n", "anchors:\n  base: &b\n    x: 1\n  copy: *b\n",
  ]
  for style in styles {
    for source in cases {
      let once = @yamlkit.format_source(source, style) catch { _ => "" }
      let twice = @yamlkit.format_source(once, style) catch { _ => "" }
      assert_true(once.length() > 0)
      assert_eq(once, twice)
    }
  }
}

///|
test "conformance: empty, comment-only and directive inputs" {
  let config = @yamlkit.LintConfig::new()
  let (empty, _) = @yamlkit.lint_source(config, "t.yaml", "")
  assert_eq(empty.length(), 0)
  let (comments, _) = @yamlkit.lint_source(
    config, "t.yaml", "# only a comment\n",
  )
  assert_eq(comments.length(), 0)
  // A directive satisfies document-start and parses cleanly.
  let (directive, _) = @yamlkit.lint_source(
    config, "t.yaml", "%YAML 1.2\n---\na: 1\n",
  )
  assert_false(has_rule(directive, "parse-error"))
  assert_false(has_rule(directive, "document-start"))
  // An explicit key is valid YAML and must not be reported as a parse error.
  let (explicit, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\n? key\n: value\n",
  )
  assert_false(has_rule(explicit, "parse-error"))
  // An alias to an anchor that does not exist is a parse error.
  let (unknown, _) = @yamlkit.lint_source(config, "t.yaml", "---\na: *nope\n")
  assert_true(has_rule(unknown, "parse-error"))
}

///|
test "conformance: control characters are reported as non-printable" {
  let config = @yamlkit.LintConfig::new()
  let (c0, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nkey: val\u{0001}ue\n",
  )
  assert_true(has_rule(c0, "non-printable"))
  let (del, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nkey: a\u{007F}b\n",
  )
  assert_true(has_rule(del, "non-printable"))
  // Tab, LF and CR are allowed; a normal emoji is printable.
  let (clean, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\ntext: \"a\tb\"\nemoji: \"🚀\"\n",
  )
  assert_false(has_rule(clean, "non-printable"))
}

///|
test "conformance: an alias bomb is bounded" {
  let source = "l0: &l0 [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]\n" +
    "l1: &l1 [*l0, *l0, *l0, *l0, *l0, *l0, *l0, *l0, *l0, *l0]\n" +
    "l2: &l2 [*l1, *l1, *l1, *l1, *l1, *l1, *l1, *l1, *l1, *l1]\n" +
    "l3: &l3 [*l2, *l2, *l2, *l2, *l2, *l2, *l2, *l2, *l2, *l2]\n" +
    "l4: &l4 [*l3, *l3, *l3, *l3, *l3, *l3, *l3, *l3, *l3, *l3]\n" +
    "l5: &l5 [*l4, *l4, *l4, *l4, *l4, *l4, *l4, *l4, *l4, *l4]\n" +
    "l6: &l6 [*l5, *l5, *l5, *l5, *l5, *l5, *l5, *l5, *l5, *l5]\n"
  let root = @yaml.parse(source)
  let resolved = @yamlkit.resolve_aliases(root)
  let stats = @yamlkit.node_stats(resolved)
  assert_true(stats.nodes > 0)
  assert_true(stats.nodes < 250_000)
  ignore(@yamlkit.to_json_text(resolved, 2))
}

///|
test "conformance: a deep chain of aliases stops without overflowing" {
  let buf = StringBuilder()
  buf.write_string("a0: &a0 value\n")
  for i in 1..<120 {
    buf.write_string("a\{i}: &a\{i} *a\{i - 1}\n")
  }
  let root = @yaml.parse(buf.to_string())
  let resolved = @yamlkit.resolve_aliases(root)
  let stats = @yamlkit.node_stats(resolved)
  assert_true(stats.nodes > 0)
  assert_true(stats.nodes < 2000)
  let last = @yamlkit.get_path(resolved, @yamlkit.parse_path("a119"))
  assert_true(last is Some(_))
}

///|
test "config: per-rule options tune line length, blank lines and hyphens" {
  let config = @yamlkit.config_from_yaml(
    "rules:\n  line-length:\n    level: error\n    max: 12\n  empty-lines:\n    max: 1\n    max-start: 1\n    max-end: 0\n  hyphens:\n    max-spaces-after: 2\n",
  )
  assert_eq(config.max_line_length, 12)
  assert_true(config.severity("line-length") == @yamlkit.Error)
  assert_eq(config.empty_lines_max, 1)
  assert_eq(config.empty_lines_max_start, 1)
  assert_eq(config.empty_lines_max_end, 0)
  assert_eq(config.hyphens_max_spaces, 2)
  let (long, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nname: 12345678\n",
  )
  assert_true(has_rule(long, "line-length"))
  let (hyphen_ok, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nlist:\n  -  one\n",
  )
  assert_false(has_rule(hyphen_ok, "hyphens"))
  let (hyphen_bad, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nlist:\n  -   one\n",
  )
  assert_true(has_rule(hyphen_bad, "hyphens"))
  let (blank_ok, _) = @yamlkit.lint_source(
    config, "t.yaml", "\n---\na: 1\n\nb: 2\n",
  )
  assert_false(has_rule(blank_ok, "empty-lines"))
  let (blank_bad, _) = @yamlkit.lint_source(
    config, "t.yaml", "\n---\na: 1\n\n\nb: 2\n\n",
  )
  assert_true(has_rule(blank_bad, "empty-lines"))
}

///|
test "config: invalid configuration text is named" {
  assert_true(@yamlkit.config_error("rules: [") is Some(_))
  assert_true(@yamlkit.config_error("rules: 3\n") is Some(_))
  assert_true(@yamlkit.config_error("format:\n  sort: maybe\n") is Some(_))
  assert_true(@yamlkit.config_error("max-line-length: long\n") is Some(_))
  assert_true(@yamlkit.config_error("format: []\n") is Some(_))
  assert_true(
    @yamlkit.config_error("rules:\n  truthy: off\nformat:\n  sort: true\n")
    is None,
  )
  assert_true(@yamlkit.config_error("") is None)
}
