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
  assert_true(stats.nodes < 15_000)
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

///|
test "conformance: flow layout keeps block scalars, comments and commas" {
  let flow = @yamlkit.style_from_options(2, "flow", "minimal", false)
  let source = "literal: |\n  # tail\n  body\n# keep me\ntext: a,b\n"
  let formatted = @yamlkit.format_source(source, flow)
  assert_true(formatted.contains("literal: |"))
  assert_true(formatted.contains("# keep me"))
  assert_true(formatted.contains("text: a,b"))
  assert_eq(
    @yamlkit.to_json_text(@yaml.parse(source), 2),
    @yamlkit.to_json_text(@yaml.parse(formatted), 2),
  )
  assert_eq(@yamlkit.format_source(formatted, flow), formatted)
  // A plain scalar that was fine in block context needs quotes in flow.
  assert_eq(@yamlkit.format_source("- a,b\n- c\n", flow), "[\"a,b\", c]\n")
  // A nested comment keeps the collection in block form instead of being lost.
  let nested = "root:\n  # note\n  a: 1\n  b: 2\n"
  let nested_out = @yamlkit.format_source(nested, flow)
  assert_true(nested_out.contains("# note"))
  assert_eq(
    @yamlkit.to_json_text(@yaml.parse(nested), 2),
    @yamlkit.to_json_text(@yaml.parse(nested_out), 2),
  )
}

///|
test "conformance: trailing comments are not confused with scalar text" {
  let style = @yamlkit.default_style()
  assert_eq(
    @yamlkit.format_source("a: |\n  # tail\n# tail\n", style),
    "a: |\n  # tail\n# tail\n",
  )
  assert_eq(
    @yamlkit.format_source("a: \"# note\"\n# note\n", style),
    "a: \"# note\"\n# note\n",
  )
  assert_eq(
    @yamlkit.format_source("a: 1\n# t1\n# t2\n", style),
    "a: 1\n# t1\n# t2\n",
  )
}

///|
test "conformance: lines after a block scalar are still linted" {
  let config = @yamlkit.LintConfig::new()
  let (after, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\na: |\n  text\nb: 1   \n",
  )
  let trailing = first_of(after, "trailing-spaces")
  assert_true(trailing is Some(_))
  match trailing {
    Some(d) => assert_eq(d.line, 4)
    None => ()
  }
  let (comment, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\na: |\n  text\n#note\n",
  )
  assert_true(has_rule(comment, "comment-spacing"))
  // Folded scalars can span more source lines than their folded value has
  // newlines; every content line must be skipped and the next line linted.
  let (folded, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\na: >\n  one   \n  two  \n  three \nb: 1   \n",
  )
  assert_eq(folded.length(), 1)
  assert_eq(folded[0].line, 6)
}

///|
test "conformance: schema enum rejects null and length counts code points" {
  let null_value = @yaml.loads("null\n")
  let enum_schema = @yaml.loads("enum: [a, b]\n")
  assert_eq(@yamlkit.validate_schema(null_value, enum_schema).length(), 1)
  let nullable_enum = @yaml.loads("enum: [a, null]\n")
  assert_eq(@yamlkit.validate_schema(null_value, nullable_enum).length(), 0)
  let exact_two = @yaml.loads("type: string\nminLength: 2\nmaxLength: 2\n")
  let two_emoji = @yaml.loads("\"🚀🚀\"\n")
  assert_eq(@yamlkit.validate_schema(two_emoji, exact_two).length(), 0)
  let one_emoji = @yaml.loads("\"🚀\"\n")
  assert_eq(@yamlkit.validate_schema(one_emoji, exact_two).length(), 1)
  let max_one = @yaml.loads("type: string\nmaxLength: 1\n")
  assert_eq(@yamlkit.validate_schema(one_emoji, max_one).length(), 0)
}

///|
test "conformance: unified diff marks a shared missing newline once" {
  let diff = @yamlkit.unified_diff("a\nb\nc", "a\nB\nc", "f")
  assert_eq(
    diff, "--- a/f\n+++ b/f\n@@ -1,3 +1,3 @@\n a\n-b\n+B\n c\n\\ No newline at end of file\n",
  )
}

///|
test "conformance: path quoting round-trips awkward keys" {
  let key = "a\"b.c\\d"
  let segments : Array[@yamlkit.Segment] = [@yamlkit.Key(key)]
  let rendered = @yamlkit.path_to_string(segments)
  match @yamlkit.parse_path(rendered) {
    [@yamlkit.Key(k)] => assert_eq(k, key)
    _ => assert_true(false)
  }
  let doc = @yaml.parse("\"a\\\"b.c\\\\d\": ok\n")
  let hits = @yamlkit.select_path(doc, segments)
  assert_eq(hits.length(), 1)
  assert_eq(hits[0].text, "ok")
  match @yamlkit.parse_path("$[\"\"]") {
    [@yamlkit.Key(k)] => assert_eq(k, "")
    _ => assert_true(false)
  }
  match @yamlkit.parse_path("\"\"") {
    [@yamlkit.Key(k)] => assert_eq(k, "")
    _ => assert_true(false)
  }
  match @yamlkit.parse_path("'a''b'") {
    [@yamlkit.Key(k)] => assert_eq(k, "a'b")
    _ => assert_true(false)
  }
  match @yamlkit.parse_path("\"a\\\"b\"") {
    [@yamlkit.Key(k)] => assert_eq(k, "a\"b")
    _ => assert_true(false)
  }
}

///|
test "conformance: gen deduplicates struct names and reads a top-level list" {
  let nested = @yaml.parse("a-b:\n  x: 1\na_b:\n  y: 2\n")
  let generated = @yamlkit.generate_types(nested, "Root")
  assert_true(generated.contains("pub(all) struct RootAB {"))
  assert_true(generated.contains("pub(all) struct RootAB2 {"))
  assert_true(generated.contains("a_b : RootAB"))
  assert_true(generated.contains("a_b_2 : RootAB2"))
  let list = @yaml.parse("- name: a\n  port: 1\n- name: b\n  port: 2\n")
  let from_list = @yamlkit.generate_types(list, "Item")
  assert_true(from_list.contains("pub(all) struct Item {"))
  assert_true(from_list.contains("name : String"))
  assert_true(from_list.contains("port : Int"))
}

///|
test "conformance: wildcard set and unset update every child" {
  let source = "items:\n  - x: 1\n    y: a\n  - x: 2\n    y: b\n"
  let node = @yaml.parse(source)
  let updated = @yamlkit.set_path(
    node,
    @yamlkit.parse_path("items[*].x"),
    @yamlkit.value_from_text("9"),
  )
  assert_eq(
    @yamlkit.to_yaml(updated),
    "items:\n  - x: 9\n    y: a\n  - x: 9\n    y: b\n",
  )
  let removed = @yamlkit.unset_path(node, @yamlkit.parse_path("items[*].x"))
  assert_eq(@yamlkit.to_yaml(removed), "items:\n  - y: a\n  - y: b\n")
  let cleared = @yamlkit.unset_path(node, @yamlkit.parse_path("items[*]"))
  assert_eq(@yamlkit.to_yaml(cleared), "items: []\n")
}

///|
test "conformance: json escaping covers control characters" {
  assert_eq(
    @yamlkit.json_escape("\u{0001}\u{001F}\u{0008}\u{000C}\n\t\"\\"),
    "\\u0001\\u001f\\b\\f\\n\\t\\\"\\\\",
  )
  let d = @yamlkit.Diagnostic::new(
    "t.yaml",
    1,
    1,
    "r",
    @yamlkit.Warning,
    "bad\u{0001}value",
  )
  let rendered = @yamlkit.render_json([d])
  assert_false(rendered.contains("\u{0001}"))
  assert_true(rendered.contains("bad\\u0001value"))
}

///|
test "config: value ranges and choices are validated" {
  assert_true(@yamlkit.config_error("rules:\n  truthy: errorr\n") is Some(_))
  assert_true(
    @yamlkit.config_error("rules:\n  line-length:\n    max: nope\n") is Some(_),
  )
  assert_true(
    @yamlkit.config_error("rules:\n  empty-lines:\n    max: -1\n") is Some(_),
  )
  assert_true(@yamlkit.config_error("format:\n  layout: bogus\n") is Some(_))
  assert_true(@yamlkit.config_error("format:\n  quotes: bogus\n") is Some(_))
  assert_true(@yamlkit.config_error("format:\n  indent: 0\n") is Some(_))
  assert_true(@yamlkit.config_error("max-line-length: 0\n") is Some(_))
  assert_true(
    @yamlkit.config_error(
      "rules:\n  line-length:\n    level: warning\n    max: 80\nformat:\n  indent: 2\n  layout: block\n  quotes: double\n  sort: true\n",
    )
    is None,
  )
}

///|
test "config: style options fall back safely for indent zero" {
  let source = "root:\n  child:\n    - a\n    - b\n"
  let style = @yamlkit.style_from_options(0, "block", "minimal", false)
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(
    @yamlkit.to_json_text(@yaml.parse(source), 2),
    @yamlkit.to_json_text(@yaml.parse(formatted), 2),
  )
}

///|
test "conformance: multi-document leading comments do not add empty docs" {
  let style = @yamlkit.default_style()
  let source = "---\n# before a\na: 1\n---\n# before b\nb: 2\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(formatted, "---\n# before a\na: 1\n---\n# before b\nb: 2\n")
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
  let (diagnostics, _) = @yamlkit.lint_source(
    @yamlkit.LintConfig::new(),
    "t.yaml",
    formatted,
  )
  assert_false(has_rule(diagnostics, "empty-document"))
}

///|
test "conformance: comments after a document marker follow sorted keys" {
  let style = @yamlkit.style_from_options(2, "block", "minimal", true)
  let source = "---\n# zed\nz: 1\n# alpha\na: 2\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(formatted, "---\n# alpha\na: 2\n# zed\nz: 1\n")
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
  // A comment before `---` is still a document header and stays there.
  let with_header = "# header\n---\n# zed\nz: 1\n# alpha\na: 2\n"
  let formatted_header = @yamlkit.format_source(with_header, style)
  assert_eq(formatted_header, "# header\n---\n# alpha\na: 2\n# zed\nz: 1\n")
  assert_eq(@yamlkit.format_source(formatted_header, style), formatted_header)
}

///|
test "conformance: edits detect anchors removed while aliases remain" {
  let node = @yaml.parse("base: &b\n  x: 1\nref: *b\n")
  assert_eq(@yamlkit.dangling_aliases(node).length(), 0)
  let removed = @yamlkit.unset_path(node, @yamlkit.parse_path("base"))
  let dangling = @yamlkit.dangling_aliases(removed)
  assert_eq(dangling.length(), 1)
  assert_eq(dangling[0], "b")
  let nested = @yaml.parse("base: &b\n  x: &c 1\nref: *c\n")
  let replaced = @yamlkit.set_path(
    nested,
    @yamlkit.parse_path("base"),
    @yamlkit.value_from_text("5"),
  )
  let inner = @yamlkit.dangling_aliases(replaced)
  assert_eq(inner.length(), 1)
  assert_eq(inner[0], "c")
}

///|
test "lint: key-order includes quoted keys" {
  let config = @yamlkit.LintConfig::new()
  config.set("key-order", @yamlkit.Warning)
  let (bad, _) = @yamlkit.lint_source(config, "t.yaml", "---\n\"b\": 1\na: 2\n")
  let diagnostic = first_of(bad, "key-order")
  assert_true(diagnostic is Some(_))
  match diagnostic {
    Some(d) => assert_eq(d.line, 3)
    None => ()
  }
  let (good, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\n\"a\": 1\nb: 2\n",
  )
  assert_false(has_rule(good, "key-order"))
}

///|
test "conformance: created keys are quoted and root edits keep metadata" {
  let base = @yaml.parse("---\nbase: 1\n")
  let keys = [
    "a: b", "a#b", "*star", "true", "1", "", "a b", "a,b", "a:b", "k-1", "x.y",
  ]
  for key in keys {
    let updated = @yamlkit.set_path(
      base,
      [@yamlkit.Key("root"), @yamlkit.Key(key)],
      @yamlkit.value_from_text("v"),
    )
    let text = @yamlkit.to_yaml(updated)
    let reparsed = @yaml.parse(text) catch { _ => @yaml.Node::map([]) }
    let found = @yamlkit.get_path(reparsed, [
      @yamlkit.Key("root"),
      @yamlkit.Key(key),
    ])
    assert_true(found is Some(_))
  }
  let docs = @yamlkit.parse_documents("# top comment\n---\na: 1\n")
  assert_eq(docs.length(), 1)
  let updated = @yamlkit.set_path(
    docs[0],
    [],
    @yamlkit.value_from_text("{b: 2}"),
  )
  let text = @yamlkit.to_yaml(updated)
  assert_true(text.contains("# top comment"))
  assert_true(text.contains("---"))
  assert_eq(
    @yamlkit.to_json_text(@yaml.parse(text), 2).trim(),
    "{\n  \"b\": 2\n}",
  )
}

///|
test "conformance: comments inside multi-line flow collections survive" {
  let style = @yamlkit.default_style()
  let source = "flow: {\n  # before a\n  a: 1, # after a\n  # before b\n  b: 2\n}\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(
    formatted, "# before a\n# after a\n# before b\nflow: {a: 1, b: 2}\n",
  )
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
  assert_eq(
    @yamlkit.to_json_text(@yaml.parse(source), 2),
    @yamlkit.to_json_text(@yaml.parse(formatted), 2),
  )
  let quoted = @yamlkit.format_source(
    "flow: [\n  \"# not comment\", # real note\n  x\n]\n", style,
  )
  assert_true(quoted.contains("# not comment"))
  assert_true(quoted.contains("# real note"))
  assert_eq(@yamlkit.format_source(quoted, style), quoted)
  let root = @yamlkit.format_source("{\n  # root note\n  a: 1\n}\n", style)
  assert_true(root.contains("# root note"))
  assert_true(root.contains("{a: 1}"))
  let seq_source = "- {\n    a: 1 # inline\n  }\n- 2\n"
  let seq = @yamlkit.format_source(seq_source, style)
  assert_true(seq.contains("# inline"))
  assert_eq(
    @yamlkit.to_json_text(@yaml.parse(seq_source), 2),
    @yamlkit.to_json_text(@yaml.parse(seq), 2),
  )
  assert_eq(@yamlkit.format_source(seq, style), seq)
}

///|
test "lint: truthy checks keys by default and check-keys disables it" {
  let config = @yamlkit.LintConfig::new()
  let source = "---\nyes: 1\nflag: yes\n"
  let (all, _) = @yamlkit.lint_source(config, "t.yaml", source)
  let mut count = 0
  for diagnostic in all {
    if diagnostic.rule == "truthy" {
      count = count + 1
    }
  }
  assert_eq(count, 2)
  let relaxed = @yamlkit.config_from_yaml(
    "rules:\n  truthy:\n    check-keys: false\n",
  )
  let (values_only, _) = @yamlkit.lint_source(relaxed, "t.yaml", source)
  count = 0
  for diagnostic in values_only {
    if diagnostic.rule == "truthy" {
      count = count + 1
    }
  }
  assert_eq(count, 1)
  assert_true(
    @yamlkit.config_error("rules:\n  truthy:\n    check-keys: false\n") is None,
  )
  assert_true(
    @yamlkit.config_error("rules:\n  truthy:\n    check-keys: maybe\n")
    is Some(_),
  )
}

///|
test "schema: exclusive bounds, multipleOf, not and contains" {
  let schema = @yaml.loads(
    "type: object\nproperties:\n  port:\n    type: integer\n    exclusiveMinimum: 0\n    exclusiveMaximum: 65536\n    multipleOf: 2\n  name:\n    type: string\n    not:\n      const: forbidden\n  tags:\n    type: array\n    contains:\n      const: ok\n",
  )
  let good = @yaml.loads("port: 8080\nname: allowed\ntags: [a, ok, b]\n")
  assert_eq(@yamlkit.validate_schema(good, schema).length(), 0)
  let bad = @yaml.loads("port: 3\nname: forbidden\ntags: [a, b]\n")
  let issues = @yamlkit.validate_schema(bad, schema)
  assert_eq(issues.length(), 3)
  let upper = @yaml.loads("port: 65536\nname: ok\ntags: [ok]\n")
  let more = @yamlkit.validate_schema(upper, schema)
  assert_eq(more.length(), 1)
  assert_true(more[0].message.contains("exclusiveMaximum"))
  let lower = @yaml.loads("port: 0\nname: ok\ntags: [ok]\n")
  assert_eq(@yamlkit.validate_schema(lower, schema).length(), 1)
}

///|
test "format: non-2 indent keeps nested block semantics and is idempotent" {
  let cases = [
    "- - a\n  - b\n", "- a: 1\n  b: 2\n", "- - - a\n    - b\n", "a:\n  - b: 1\n    c: 2\n",
    "- a: 1 # note\n  b: 2\n", "- name: one\n  tags: [a, b]\n- name: two\n  tags: []\n",
  ]
  for indent in [3, 4] {
    let style = @yamlkit.style_from_options(indent, "auto", "minimal", false)
    for source in cases {
      let before = @yamlkit.parse_documents(source) catch {
        _ => abort("parse failed")
      }
      let formatted = @yamlkit.format_source(source, style) catch {
        _ => abort("format failed")
      }
      let after = @yamlkit.parse_documents(formatted) catch {
        _ => abort("formatted output did not parse")
      }
      assert_eq(
        @yamlkit.to_json_text(@yamlkit.resolve_aliases(before[0]), 2),
        @yamlkit.to_json_text(@yamlkit.resolve_aliases(after[0]), 2),
      )
      let again = @yamlkit.format_source(formatted, style) catch {
        _ => abort("second format failed")
      }
      assert_eq(again, formatted)
      assert_false(formatted.contains("__yamlkit_compact_break"))
      if source.contains("# note") {
        assert_true(formatted.contains("# note"))
      }
    }
  }
}

///|
test "schema: format validators and unknown formats" {
  let cases : Array[(String, String, Bool)] = [
    ("email", "user+tag@example.co.uk", true),
    ("email", "a@b", false),
    ("email", "a..b@example.com", false),
    ("date", "2024-02-29", true),
    ("date", "2023-02-29", false),
    ("date", "2024-13-01", false),
    ("time", "23:59:60Z", true),
    ("time", "24:00:00Z", false),
    ("time", "12:00:00", false),
    ("time", "12:00:00-05:30", true),
    ("date-time", "2024-02-29T12:30:45.123+08:00", true),
    ("date-time", "2024-02-29 12:30:45Z", true),
    ("date-time", "2024-02-30T12:30:45Z", false),
    ("ipv4", "0.0.0.0", true),
    ("ipv4", "255.255.255.255", true),
    ("ipv4", "256.1.1.1", false),
    ("ipv4", "01.2.3.4", false),
    ("ipv6", "::1", true),
    ("ipv6", "2001:db8::1", true),
    ("ipv6", "::ffff:192.0.2.128", true),
    ("ipv6", "2001:db8:::1", false),
    ("ipv6", "1:2:3:4:5:6:7:8:9", false),
    ("ipv6", "1:2:3:4:5:6:7", false),
    ("ipv6", "é::1", false),
    ("hostname", "api.example.com", true),
    ("hostname", "-bad.example.com", false),
    ("uuid", "123e4567-e89b-12d3-a456-426614174000", true),
    ("uuid", "123e4567-e89b-12d3-a456-42661417400g", false),
    ("uri", "https://example.com/a?b=1#c", true),
    ("uri", "urn:isbn:0451450523", true),
    ("uri", "not a uri", false),
    ("uri", "1http://x", false),
  ]
  for entry in cases {
    let (format, value, valid) = entry
    let schema = @yaml.loads(
      "type: object\nproperties:\n  v:\n    type: string\n    format: " + format,
    )
    let document = @yaml.loads("v: '" + value + "'")
    let issues = @yamlkit.validate_schema(document, schema)
    if valid {
      assert_eq(issues.length(), 0)
    } else {
      assert_eq(issues.length(), 1)
      assert_true(issues[0].message.contains(format))
    }
  }
  // Unknown formats are annotations, not failures.
  let unknown = @yaml.loads("type: string\nformat: made-up")
  assert_eq(
    @yamlkit.validate_schema(@yaml.loads("'anything'"), unknown).length(),
    0,
  )
}

///|
test "schema: boolean schemas, if/then/else and dependencies" {
  let doc = @yaml.loads("{a: 1}")
  assert_eq(@yamlkit.validate_schema(doc, @yaml.loads("true")).length(), 0)
  let denied = @yamlkit.validate_schema(doc, @yaml.loads("false"))
  assert_eq(denied.length(), 1)
  assert_true(denied[0].message.contains("not allowed"))
  // Boolean subschemas: `not: false` accepts everything, `items: false`
  // rejects a non-empty array.
  assert_eq(
    @yamlkit.validate_schema(doc, @yaml.loads("not: false")).length(),
    0,
  )
  assert_eq(@yamlkit.validate_schema(doc, @yaml.loads("not: true")).length(), 1)
  let closed = @yaml.loads("type: array\nitems: false\n")
  assert_eq(@yamlkit.validate_schema(@yaml.loads("[]"), closed).length(), 0)
  let nonempty = @yamlkit.validate_schema(@yaml.loads("[1]"), closed)
  assert_eq(nonempty.length(), 1)
  assert_true(nonempty[0].path.contains("[0]"))
  let conditional = @yaml.loads(
    "type: object\nproperties:\n  mode:\n    type: string\nif:\n  properties:\n    mode:\n      const: strict\n  required: [mode]\nthen:\n  required: [token]\nelse:\n  properties:\n    debug:\n      const: true\n",
  )
  let cases : Array[(String, Int32)] = [
    ("{mode: strict, token: x}", 0),
    ("{mode: strict}", 1),
    ("{mode: dev, debug: true}", 0),
    ("{mode: dev, debug: false}", 1),
    ("{mode: dev}", 0),
    ("{debug: false}", 1),
  ]
  for entry in cases {
    let (source, expected) = entry
    assert_eq(
      @yamlkit.validate_schema(@yaml.loads(source), conditional).length(),
      expected,
    )
  }
  let dependent = @yaml.loads(
    "type: object\ndependentRequired:\n  credit_card: [billing_address]\ndependentSchemas:\n  billing_address:\n    required: [zip]\n",
  )
  assert_eq(
    @yamlkit.validate_schema(
      @yaml.loads("{credit_card: 1, billing_address: x, zip: 12345}"),
      dependent,
    ).length(),
    0,
  )
  let missing_card = @yamlkit.validate_schema(
    @yaml.loads("{credit_card: 1}"),
    dependent,
  )
  assert_eq(missing_card.length(), 1)
  assert_true(missing_card[0].message.contains("requires property"))
  let missing_zip = @yamlkit.validate_schema(
    @yaml.loads("{billing_address: x}"),
    dependent,
  )
  assert_eq(missing_zip.length(), 1)
  assert_true(missing_zip[0].message.contains("required property 'zip'"))
  let bounded = @yaml.loads(
    "type: array\ncontains:\n  type: integer\nminContains: 2\nmaxContains: 3\n",
  )
  assert_eq(
    @yamlkit.validate_schema(@yaml.loads("[1, 2, a]"), bounded).length(),
    0,
  )
  let few = @yamlkit.validate_schema(@yaml.loads("[1, a]"), bounded)
  assert_eq(few.length(), 1)
  assert_true(few[0].message.contains("minContains"))
  let many = @yamlkit.validate_schema(@yaml.loads("[1, 2, 3, 4]"), bounded)
  assert_eq(many.length(), 1)
  assert_true(many[0].message.contains("maxContains"))
  let optional = @yaml.loads(
    "type: array\ncontains:\n  const: ok\nminContains: 0\n",
  )
  assert_eq(@yamlkit.validate_schema(@yaml.loads("[]"), optional).length(), 0)
  assert_eq(
    @yamlkit.validate_schema(@yaml.loads("[other]"), optional).length(),
    0,
  )
}

///|
test "schema: pattern, patternProperties and propertyNames" {
  let schema = @yaml.loads(
    "type: object\npropertyNames:\n  pattern: '^[a-z][a-z0-9-]*$'\npatternProperties:\n  '^x-':\n    type: string\n    pattern: '^[a-z]+$'\n  '^n-':\n    type: integer\nadditionalProperties: false\nproperties:\n  name:\n    type: string\n    format: email\n  site:\n    type: string\n    format: uri\n  day:\n    type: string\n    format: date\n  stamp:\n    type: string\n    format: date-time\n  ip:\n    type: string\n    format: ipv4\n  ip6:\n    type: string\n    format: ipv6\n  host:\n    type: string\n    format: hostname\n  id:\n    type: string\n    format: uuid\n  clock:\n    type: string\n    format: time\n",
  )
  let good = @yaml.loads(
    "name: 'user@example.com'\nsite: 'https://example.com/a?b=1'\nday: '2024-02-29'\nstamp: '2024-02-29T12:30:45Z'\nip: '192.168.0.1'\nip6: '2001:db8::1'\nhost: 'api.example.com'\nid: '123e4567-e89b-12d3-a456-426614174000'\nclock: '12:30:45.5+08:00'\nx-env: 'production'\nn-retries: 3\n",
  )
  assert_eq(@yamlkit.validate_schema(good, schema).length(), 0)
  let bad = @yaml.loads(
    "name: 'not-an-email'\nsite: 'not a uri'\nday: '2023-02-29'\nstamp: '2024-02-29 12:30:45'\nip: '256.1.1.1'\nip6: '2001:db8:::1'\nhost: '-bad-.example.com'\nid: 'not-a-uuid'\nclock: '25:00:00Z'\nx-env: 'Bad123'\nn-retries: 'nope'\n",
  )
  let issues = @yamlkit.validate_schema(bad, schema)
  assert_eq(issues.length(), 11)
  let joined = StringBuilder()
  for issue in issues {
    joined.write_string(issue.message)
    joined.write_char('\n')
  }
  let text = joined.to_string()
  assert_true(text.contains("not a valid email"))
  assert_true(text.contains("not a valid date-time"))
  assert_true(text.contains("string does not match pattern '^[a-z]+$'"))
  assert_true(text.contains("expected integer"))
  // propertyNames checks every key, independently of additionalProperties.
  let names_schema = @yaml.loads(
    "type: object\npropertyNames:\n  pattern: '^[a-z]+$'\n",
  )
  let bad_name = @yamlkit.validate_schema(
    @yaml.loads("Good: 1\n"),
    names_schema,
  )
  assert_eq(bad_name.length(), 1)
  assert_true(bad_name[0].message.contains("does not match pattern"))
  // An invalid regex in the schema is reported instead of silently ignored.
  let invalid = @yaml.loads("type: string\npattern: '['\n")
  let invalid_issues = @yamlkit.validate_schema(@yaml.loads("'abc'"), invalid)
  assert_eq(invalid_issues.length(), 1)
  assert_true(
    invalid_issues[0].message.contains("not a valid regular expression"),
  )
}

///|
test "merge: append arrays compares structurally without expanding aliases" {
  let base = @yamlkit.parse_documents(
      "items:\n  - {a: 1, b: 2}\n  - {a: 3}\n  - &x [1, 2]\n",
    )[0]
  let overlay = @yamlkit.parse_documents(
      "items:\n  - {b: 2, a: 1}\n  - {a: 4}\n  - [1, 2]\n",
    )[0]
  let merged = @yamlkit.merge_nodes(base, overlay, true)
  match @yamlkit.get_path(merged, @yamlkit.parse_path("items")) {
    Some(items) =>
      match items.kind {
        @yaml.Kind::Sequence(values) => assert_eq(values.length(), 4)
        _ => abort("items is not a sequence")
      }
    None => abort("items missing")
  }
  // An item with chained anchors is compared by structure, not by expanding
  // every alias through the anchor map.
  let bomb_source = "items:\n  - a: &a [x, x, x, x, x, x, x, x, x, x]\n    b: &b [*a, *a, *a, *a, *a, *a, *a, *a, *a, *a]\n    c: &c [*b, *b, *b, *b, *b, *b, *b, *b, *b, *b]\n    d: &d [*c, *c, *c, *c, *c, *c, *c, *c, *c, *c]\n"
  let bomb_a = @yamlkit.parse_documents(bomb_source)[0]
  let bomb_b = @yamlkit.parse_documents(bomb_source)[0]
  let merged_bomb = @yamlkit.merge_nodes(
    @yamlkit.parse_documents("items: []\n")[0],
    bomb_a,
    true,
  )
  let merged_bomb = @yamlkit.merge_nodes(merged_bomb, bomb_b, true)
  match @yamlkit.get_path(merged_bomb, @yamlkit.parse_path("items")) {
    Some(items) =>
      match items.kind {
        @yaml.Kind::Sequence(values) => assert_eq(values.length(), 1)
        _ => abort("items is not a sequence")
      }
    None => abort("items missing")
  }
}

///|
test "yaml: merge keys resolve for get, diff and check" {
  let source = "defaults: &defaults\n  host: localhost\n  port: 1\nextra: &extra\n  port: 9\n  tls: true\ndev:\n  <<: *defaults\n  port: 2\nprod:\n  port: 3\n  <<: [*defaults, *extra]\nliteral:\n  \"<<\": kept\n"
  let documents = @yamlkit.parse_documents(source)
  let root = @yamlkit.resolve_aliases(documents[0])
  assert_eq(
    @yamlkit.get_path(root, @yamlkit.parse_path("dev.host")).unwrap().text,
    "localhost",
  )
  assert_eq(
    @yamlkit.get_path(root, @yamlkit.parse_path("dev.port")).unwrap().text,
    "2",
  )
  // An explicit key wins even when it appears before the merge key.
  assert_eq(
    @yamlkit.get_path(root, @yamlkit.parse_path("prod.port")).unwrap().text,
    "3",
  )
  // In a merge sequence, earlier sources win over later ones.
  assert_eq(
    @yamlkit.get_path(root, @yamlkit.parse_path("prod.host")).unwrap().text,
    "localhost",
  )
  assert_eq(
    @yamlkit.get_path(root, @yamlkit.parse_path("prod.tls")).unwrap().text,
    "true",
  )
  // A quoted "<<" is an ordinary key.
  assert_eq(
    @yamlkit.get_path(root, @yamlkit.parse_path("literal.'<<'")).unwrap().text,
    "kept",
  )
  let dev_json = @yamlkit.get_path(root, @yamlkit.parse_path("dev"))
    .unwrap()
    .to_json()
    .stringify()
  assert_true(dev_json.contains("\"host\":\"localhost\""))
  assert_true(dev_json.contains("\"port\":2"))
  assert_false(dev_json.contains("<<"))
  // Formatting still writes the merge key and anchors as written.
  let style = @yamlkit.default_style()
  let formatted = @yamlkit.format_source(source, style)
  assert_true(formatted.contains("<<: *defaults"))
  assert_true(formatted.contains("\"<<\": kept"))
  let resolved_before = @yamlkit.resolve_aliases(
    @yamlkit.parse_documents(formatted)[0],
  )
  assert_eq(
    @yamlkit.to_json_text(resolved_before, 2),
    @yamlkit.to_json_text(root, 2),
  )
  // A non-mapping merge value is preserved instead of being dropped.
  let odd = @yamlkit.resolve_aliases(
    @yamlkit.parse_documents("m:\n  <<: 3\n  a: 1\n")[0],
  )
  assert_eq(
    @yamlkit.get_path(odd, @yamlkit.parse_path("m.'<<'")).unwrap().text,
    "3",
  )
}

///|
test "conformance: single quotes fall back for line-break controls" {
  let style = @yamlkit.style_from_options(2, "block", "single", false)
  let sources = [
    "---\na: \"x\\ry\"\n", "---\na: \"x\u{85}y\"\n", "---\na: \"x\u{2028}y\"\n",
    "---\na: \"x\u{2029}y\"\n",
  ]
  for source in sources {
    let before = @yamlkit.resolve_aliases(@yamlkit.parse_documents(source)[0])
    let formatted = @yamlkit.format_source(source, style)
    let after = @yamlkit.resolve_aliases(@yamlkit.parse_documents(formatted)[0])
    assert_eq(@yamlkit.to_json_text(after, 2), @yamlkit.to_json_text(before, 2))
    assert_eq(@yamlkit.format_source(formatted, style), formatted)
  }
}

///|
test "conformance: comments on sorted first keys in sequence items" {
  let style = @yamlkit.style_from_options(2, "block", "minimal", true)
  let source = "---\n# first item\n- z: 1\n  # inner y\n  y: 3\n  # inner a\n  a: 2\n# second item\n- b: 1\n  a: 2\n"
  let expected = "---\n# first item\n-\n  # inner a\n  a: 2\n  # inner y\n  y: 3\n  z: 1\n# second item\n- a: 2\n  b: 1\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(formatted, expected)
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
}

///|
test "conformance: hash lines inside multi-line quoted scalars stay data" {
  let style = @yamlkit.default_style()
  let source = "---\ntext: \"line1\n  # not a comment\n  line3\"\nafter: 1\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(formatted, "---\ntext: \"line1 # not a comment line3\"\nafter: 1\n")
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
  let node = @yamlkit.parse_documents(formatted)[0]
  assert_eq(
    @yamlkit.get_path(node, @yamlkit.parse_path("text")).unwrap().text,
    "line1 # not a comment line3",
  )
}

///|
test "conformance: bracketed path segments decode quote escapes" {
  let node = @yamlkit.parse_documents("---\n\"a\\\"b\": 1\n'it''s': 2\n")[0]
  assert_eq(
    @yamlkit.get_path(node, @yamlkit.parse_path("$[\"a\\\"b\"]")).unwrap().text,
    "1",
  )
  assert_eq(
    @yamlkit.get_path(node, @yamlkit.parse_path("$['it''s']")).unwrap().text,
    "2",
  )
}

///|
test "conformance: root replacement keeps only compatible tags" {
  let docs = @yamlkit.parse_documents("---\n&root !!map\na: 1\n")
  let scalar = @yamlkit.set_path(docs[0], [], @yamlkit.value_from_text("5"))
  let scalar_text = @yamlkit.to_yaml(scalar)
  assert_true(scalar_text.contains("&root"))
  assert_false(scalar_text.contains("!!map"))
  let parsed_scalar = @yamlkit.resolve_aliases(
    @yamlkit.parse_documents(scalar_text)[0],
  )
  assert_eq(@yamlkit.to_json_text(parsed_scalar, 2).trim(), "5")
  let mapped = @yamlkit.set_path(
    docs[0],
    [],
    @yamlkit.value_from_text("{z: 2}"),
  )
  let mapped_text = @yamlkit.to_yaml(mapped)
  assert_true(mapped_text.contains("&root"))
  assert_true(mapped_text.contains("!!map"))
  let parsed_map = @yamlkit.resolve_aliases(
    @yamlkit.parse_documents(mapped_text)[0],
  )
  assert_eq(@yamlkit.to_json_text(parsed_map, 2).trim(), "{\n  \"z\": 2\n}")
}

///|
test "conformance: fractional sexagesimal is reported" {
  let (diagnostics, _) = @yamlkit.lint_source(
    @yamlkit.LintConfig::new(),
    "t.yaml",
    "---\ntime: 1:30.5\n",
  )
  assert_true(has_rule(diagnostics, "sexagesimal"))
}

///|
test "conformance: NaN compares equal to NaN in diff and debug-check" {
  let node = @yamlkit.parse_documents("---\na: .nan\n")[0]
  assert_eq(@yamlkit.diff_nodes(node, node).length(), 0)
  let style = @yamlkit.default_style()
  let formatted = @yamlkit.format_source("---\na: .nan\n", style)
  assert_eq(formatted, "---\na: .nan\n")
  let before = @yamlkit.resolve_aliases(node)
  let after = @yamlkit.resolve_aliases(@yamlkit.parse_documents(formatted)[0])
  assert_true(@yamlkit.json_equal(before.to_json(), after.to_json()))
}

///|
test "conformance: sort never moves an alias before its anchor" {
  let style = @yamlkit.style_from_options(2, "block", "minimal", true)
  let source = "---\nseq: [&a one, *a]\nnested: [[*a]]\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_true(formatted.find("seq:") < formatted.find("nested:"))
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
  let node = @yamlkit.resolve_aliases(@yamlkit.parse_documents(formatted)[0])
  assert_eq(
    @yamlkit.get_path(node, @yamlkit.parse_path("nested[0][0]")).unwrap().text,
    "one",
  )
}

///|
test "conformance: output escapes control and line-separator characters" {
  let source = "---\na: \"x\\x7fy\\u0085z\\u2028w\\u2029v\"\n"
  let style = @yamlkit.default_style()
  let before = @yamlkit.resolve_aliases(@yamlkit.parse_documents(source)[0])
  let formatted = @yamlkit.format_source(source, style)
  for needle in ["\\x7f", "\\x85", "\\u2028", "\\u2029"] {
    assert_true(formatted.contains(needle))
  }
  let after = @yamlkit.resolve_aliases(@yamlkit.parse_documents(formatted)[0])
  assert_eq(@yamlkit.to_json_text(after, 2), @yamlkit.to_json_text(before, 2))
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
}

///|
test "conformance: empty document comments are owned once" {
  let source = "---\n# first\n---\n# second\na: 1\n"
  let style = @yamlkit.default_style()
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(formatted, "---\n# first\n---\n# second\na: 1\n")
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
  assert_eq(@yamlkit.parse_documents(formatted).length(), 2)
}

///|
test "conformance: duplicate-key comments stay once under sort" {
  let source = "---\n# top\ndup: 1\n# mid\nother: 2\n# dup note\ndup: 3\n"
  let style = @yamlkit.style_from_options(2, "block", "minimal", true)
  let formatted = @yamlkit.format_source(source, style)
  assert_eq(
    formatted, "---\n# top\ndup: 1\n# dup note\ndup: 3\n# mid\nother: 2\n",
  )
  assert_eq(@yamlkit.format_source(formatted, style), formatted)
}

///|
test "conformance: set_path quotes case variants of YAML keywords" {
  let node = @yaml.parse("---\na: 1\n")
  for key in ["Null", "TRUE", "FALSE", "Yes", "No", "On", "Off"] {
    let updated = @yamlkit.set_path(
      node,
      [@yamlkit.Key(key)],
      @yamlkit.value_from_text("x"),
    )
    let text = @yamlkit.to_yaml(updated)
    let reparsed = @yaml.parse(text) catch { _ => @yaml.Node::map([]) }
    assert_true(@yamlkit.get_path(reparsed, [@yamlkit.Key(key)]) is Some(_))
  }
}

///|
test "conformance: comment-spacing column ignores trailing whitespace" {
  let (diagnostics, _) = @yamlkit.lint_source(
    @yamlkit.LintConfig::new(),
    "t.yaml",
    "---\n#bad  \n",
  )
  let mut column = 0
  for d in diagnostics {
    if d.rule == "comment-spacing" {
      column = d.column
    }
  }
  assert_eq(column, 1)
}

///|
test "conformance: to_yaml escapes control characters from any command" {
  let node = @yaml.parse("---\na: \"x\\x7fy\\u0085z\\u2028w\"\n") catch {
    _ => abort("parse failed")
  }
  let text = @yamlkit.to_yaml(node)
  for needle in ["\\x7f", "\\x85", "\\u2028"] {
    assert_true(text.contains(needle))
  }
  let reparsed = @yaml.parse(text) catch { _ => abort("output did not parse") }
  assert_eq(@yamlkit.to_json_text(reparsed, 2), @yamlkit.to_json_text(node, 2))
}

///|
test "conformance: compact-break marker text in data is not stripped" {
  let marker = "!__yamlkit_compact_break_9f3c__"
  let source = "---\na: 'x " + marker + " y'\nlist:\n  - k: 1\n    j: 2\n"
  let style = @yamlkit.style_from_options(4, "block", "minimal", false)
  let formatted = @yamlkit.format_source(source, style) catch {
    _ => abort("format failed")
  }
  assert_true(formatted.contains(marker))
  let before = @yaml.parse(source) catch { _ => abort("parse failed") }
  let after = @yaml.parse(formatted) catch { _ => abort("output failed") }
  assert_eq(@yamlkit.to_json_text(before, 2), @yamlkit.to_json_text(after, 2))
  let again = @yamlkit.format_source(formatted, style) catch {
    _ => abort("second format failed")
  }
  assert_eq(formatted, again)
}

///|
test "conformance: lint treats quoted empty scalar as content and catches ---word" {
  let config = @yamlkit.LintConfig::new()
  let (empty, _) = @yamlkit.lint_source(config, "t.yaml", "---\n\"\"\n")
  assert_false(has_rule(empty, "empty-document"))
  let (dashed, _) = @yamlkit.lint_source(config, "t.yaml", "---foo: 1\n")
  assert_true(has_rule(dashed, "document-start"))
}

///|
test "conformance: lint ignores content inside multi-line quoted scalars" {
  let (diagnostics, _) = @yamlkit.lint_source(
    @yamlkit.LintConfig::new(),
    "t.yaml",
    "---\na: \"first\n\t#bad\n  -  x\"\n",
  )
  for rule in ["tabs", "comment-spacing", "hyphens", "parse-error"] {
    assert_false(has_rule(diagnostics, rule))
  }
}

///|
test "conformance: lint --fix trims only ASCII trailing space and keeps NBSP" {
  let (fixed, remaining) = @yamlkit.fix_source(
    @yamlkit.LintConfig::new(),
    "t.yaml",
    "---\na: x\u{00A0} \n",
  )
  assert_eq(remaining.length(), 0)
  assert_eq(fixed, "---\na: x\u{00A0}\n")
}

///|
test "conformance: partial non-mapping merge sequence is kept whole" {
  let node = @yaml.parse("---\nbase: &b {x: 1}\nobj:\n  <<: [*b, 2]\n") catch {
    _ => abort("parse failed")
  }
  let resolved = @yamlkit.resolve_aliases(node)
  match @yamlkit.get_path(resolved, @yamlkit.parse_path("obj.\"<<\"")) {
    Some(value) =>
      match value.kind {
        @yaml.Kind::Sequence(items) => assert_eq(items.length(), 2)
        _ => abort("merge value was not kept as a sequence")
      }
    None => abort("merge key disappeared")
  }
}

///|
test "conformance: malformed and empty set values stay quoted strings" {
  let base = @yaml.parse("---\na: 1\n") catch { _ => abort("parse failed") }
  let bad = @yamlkit.set_path(
    base,
    [@yamlkit.Key("b")],
    @yamlkit.value_from_text("[unclosed"),
  )
  let text = @yamlkit.to_yaml(bad)
  let reparsed = @yaml.parse(text) catch {
    _ => abort("fallback output failed")
  }
  assert_eq(
    @yamlkit.get_path(reparsed, [@yamlkit.Key("b")]).unwrap().text,
    "[unclosed",
  )
  let empty = @yamlkit.set_path(
    base,
    [@yamlkit.Key("c")],
    @yamlkit.value_from_text(""),
  )
  let text2 = @yamlkit.to_yaml(empty)
  let reparsed2 = @yaml.parse(text2) catch { _ => abort("empty output failed") }
  match @yamlkit.get_path(reparsed2, [@yamlkit.Key("c")]) {
    Some(node) =>
      match node.kind {
        @yaml.Kind::Str(value) => assert_eq(value, "")
        _ => abort("empty value became non-string")
      }
    None => abort("empty value disappeared")
  }
}

///|
test "conformance: set pads sequence gaps with null" {
  let node = @yaml.parse("---\na: [1]\n") catch { _ => abort("parse failed") }
  let updated = @yamlkit.set_path(
    node,
    @yamlkit.parse_path("a[2]"),
    @yamlkit.value_from_text("9"),
  )
  match @yamlkit.get_path(updated, @yamlkit.parse_path("a[1]")) {
    Some(value) =>
      match value.kind {
        @yaml.Kind::Null => ()
        _ => abort("gap was not padded with null")
      }
    None => abort("gap entry missing")
  }
  assert_eq(
    @yamlkit.get_path(updated, @yamlkit.parse_path("a[2]")).unwrap().text,
    "9",
  )
}

///|
test "conformance: comments on headers, empty values and dashes survive" {
  let style = @yamlkit.default_style()
  let sources = [
    "---\na: | # header\n  body\n", "---\na: # after colon\n  b: 1\n", "---\nlist:\n  - # item\n    k: 1\n",
    "---\na: &a # anchor note\n  x: 1\n", "---\n# head\n!!map {a: 1}\n", "---\n# c\n---\n# d\na: 1\n",
  ]
  let needles = [
    "# header", "# after colon", "# item", "# anchor note", "# head", "# d",
  ]
  for i in 0..<sources.length() {
    let out = @yamlkit.format_source(sources[i], style) catch {
      _ => abort("format failed")
    }
    assert_true(out.contains(needles[i]))
    let again = @yamlkit.format_source(out, style) catch {
      _ => abort("second format failed")
    }
    assert_eq(out, again)
  }
}

///|
test "conformance: shebang is preserved by formatting" {
  let source = "#!/usr/bin/env yamlkit\n---\na: 1\n"
  let out = @yamlkit.format_source(source, @yamlkit.default_style()) catch {
    _ => abort("format failed")
  }
  assert_eq(out, source)
  let again = @yamlkit.format_source(out, @yamlkit.default_style()) catch {
    _ => abort("second format failed")
  }
  assert_eq(out, again)
}

///|
test "conformance: replacing a tagged flow root keeps its leading comment" {
  let node = @yaml.parse("---\n# leading\n!!map {a: 1}\n") catch {
    _ => abort("parse failed")
  }
  let updated = @yamlkit.set_path(node, [], @yamlkit.value_from_text("hello"))
  let text = @yamlkit.to_yaml(updated)
  assert_true(text.contains("# leading"))
  assert_false(text.contains("!!map"))
}

///|
test "conformance: gen escapes reserved keywords and type names" {
  let node = @yaml.parse("---\nloop: 1\nimport: 2\nbreak: 3\n") catch {
    _ => abort("parse failed")
  }
  let code = @yamlkit.generate_types(node, "Array")
  assert_true(code.contains("struct Array_ {"))
  assert_true(code.contains("loop_ : Int"))
  assert_true(code.contains("import_ : Int"))
  assert_true(code.contains("break_ : Int"))
}

///|
test "conformance: schema uses total NaN equality and rejects non-finite integers" {
  let nan = @yaml.loads(".nan\n")
  assert_eq(
    @yamlkit.validate_schema(nan, @yaml.loads("const: .nan\n")).length(),
    0,
  )
  assert_eq(
    @yamlkit.validate_schema(nan, @yaml.loads("enum: [.nan]\n")).length(),
    0,
  )
  assert_eq(
    @yamlkit.validate_schema(
      @yaml.loads("[.nan, .nan]\n"),
      @yaml.loads("type: array\nuniqueItems: true\n"),
    ).length(),
    1,
  )
  let int_schema = @yaml.loads("type: integer\n")
  assert_eq(
    @yamlkit.validate_schema(@yaml.loads(".inf\n"), int_schema).length(),
    1,
  )
  assert_eq(@yamlkit.validate_schema(nan, int_schema).length(), 1)
}

///|
test "conformance: marker-less multi-document flow formatting is idempotent" {
  let style = @yamlkit.style_from_options(2, "flow", "minimal", false)
  let source = "# lead\nroot: '0755'\n---\nroot:\n  k: [1, 2]\n"
  let once = @yamlkit.format_source(source, style) catch {
    _ => abort("format failed")
  }
  let twice = @yamlkit.format_source(once, style) catch {
    _ => abort("second format failed")
  }
  assert_eq(once, twice)
  assert_true(once.contains("# lead"))
}
