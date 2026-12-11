// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
fn has_rule(diagnostics : Array[@yamlkit.Diagnostic], rule : String) -> Bool {
  for d in diagnostics {
    if d.rule == rule {
      return true
    }
  }
  false
}

///|
fn first_of(
  diagnostics : Array[@yamlkit.Diagnostic],
  rule : String,
) -> @yamlkit.Diagnostic? {
  for d in diagnostics {
    if d.rule == rule {
      return Some(d)
    }
  }
  None
}

///|
test "lint: duplicate keys point at the first one" {
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\na: 1\nb: 2\na: 3\n",
  )
  let duplicate = first_of(diagnostics, "duplicate-key")
  assert_true(duplicate is Some(_))
  match duplicate {
    Some(d) => {
      assert_eq(d.line, 4)
      assert_true(d.message.contains("line 2"))
    }
    None => ()
  }
}

///|
test "lint: block scalar content is not linted as YAML" {
  let config = @yamlkit.LintConfig::new()
  let source = "---\nscript: |\n  echo hi   \n  done\n"
  let (diagnostics, _) = @yamlkit.lint_source(config, "t.yaml", source)
  assert_false(has_rule(diagnostics, "trailing-spaces"))
}

///|
test "lint: tabs in indentation are an error" {
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\na:\n\tb: 1\n",
  )
  assert_true(has_rule(diagnostics, "tabs"))
}

///|
test "lint: truthy, octal and sexagesimal words" {
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nflag: yes\nmode: 0755\ntime: 1:30\n",
  )
  assert_true(has_rule(diagnostics, "truthy"))
  assert_true(has_rule(diagnostics, "octal-like"))
  assert_true(has_rule(diagnostics, "sexagesimal"))
}

///|
test "lint: a broken document is reported, not thrown" {
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, _) = @yamlkit.lint_source(config, "t.yaml", "a: [1, 2\n")
  assert_true(has_rule(diagnostics, "parse-error"))
}

///|
test "lint: document start, final newline and CRLF" {
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, _) = @yamlkit.lint_source(config, "t.yaml", "a: 1\r\nb: 2")
  assert_true(has_rule(diagnostics, "document-start"))
  assert_true(has_rule(diagnostics, "final-newline"))
  assert_true(has_rule(diagnostics, "crlf"))
}

///|
test "lint: key order is off by default and can be turned on" {
  let config = @yamlkit.LintConfig::new()
  let source = "---\nb: 2\na: 1\n"
  let (default, _) = @yamlkit.lint_source(config, "t.yaml", source)
  assert_false(has_rule(default, "key-order"))
  let strict = @yamlkit.LintConfig::new()
  strict.set("key-order", @yamlkit.Warning)
  let (ordered, _) = @yamlkit.lint_source(strict, "t.yaml", source)
  assert_true(has_rule(ordered, "key-order"))
}

///|
test "lint: comment spacing and multi documents" {
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, summary) = @yamlkit.lint_source(
    config, "t.yaml", "---\na: 1\n---\n#no space\nb: 2\n",
  )
  assert_true(has_rule(diagnostics, "comment-spacing"))
  assert_true(has_rule(diagnostics, "multi-document"))
  assert_eq(summary.documents, 2)
}

///|
test "lint: an empty document is reported" {
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, _) = @yamlkit.lint_source(config, "t.yaml", "---\n---\n")
  assert_true(has_rule(diagnostics, "empty-document"))
}

///|
test "lint: a rule can be silenced" {
  let config = @yamlkit.LintConfig::new()
  config.set("truthy", @yamlkit.Off)
  config.set("document-start", @yamlkit.Off)
  config.set("final-newline", @yamlkit.Off)
  let (diagnostics, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nflag: yes\n",
  )
  assert_false(has_rule(diagnostics, "truthy"))
}

///|
test "lint: line length uses the configured width" {
  let config = @yamlkit.LintConfig::new()
  config.max_line_length = 10
  config.set("document-start", @yamlkit.Off)
  let (diagnostics, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nkey: aaaaaaaaaaaaaaaa\n",
  )
  assert_true(has_rule(diagnostics, "line-length"))
}

///|
test "config: rules and max-line-length come from YAML" {
  let config = @yamlkit.config_from_yaml(
    "max-line-length: 42\nrules:\n  truthy: off\n  octal-like: error\n",
  )
  assert_eq(config.max_line_length, 42)
  assert_true(config.severity("truthy") == @yamlkit.Off)
  assert_true(config.severity("octal-like") == @yamlkit.Error)
}

///|
test "path: keys, indexes, quoted keys and wildcards" {
  let path = @yamlkit.parse_path("a.b[0].\"x.y\"")
  assert_eq(path.length(), 4)
  assert_true(path[0] is @yamlkit.Key(_))
  assert_true(path[1] is @yamlkit.Key(_))
  assert_true(path[2] is @yamlkit.Index(_))
  let star = @yamlkit.parse_path("items[*].name")
  assert_true(star[1] is @yamlkit.Wildcard)
  let root = @yamlkit.parse_path("$")
  assert_eq(root.length(), 0)
}

///|
test "path: an unclosed bracket is rejected" {
  let mut raised = false
  ignore(@yamlkit.parse_path("a[b")) catch {
    @yamlkit.PathError(_) => raised = true
  }
  assert_true(raised)
}

///|
test "get: nested mapping and sequence" {
  let node = @yaml.parse("a:\n  b:\n    - one\n    - two\n")
  let value = @yamlkit.get_path(node, @yamlkit.parse_path("a.b[1]"))
  assert_true(value is Some(_))
  match value {
    Some(v) => assert_eq(v.text, "two")
    None => ()
  }
  assert_true(@yamlkit.get_path(node, @yamlkit.parse_path("a.missing")) is None)
}

///|
test "get: a wildcard matches every child" {
  let node = @yaml.parse("items:\n  - name: a\n  - name: b\n")
  let hits = @yamlkit.select_path(node, @yamlkit.parse_path("items[*].name"))
  assert_eq(hits.length(), 2)
  assert_eq(hits[0].text, "a")
  assert_eq(hits[1].text, "b")
}

///|
test "set: creates the path that is missing" {
  let node = @yaml.parse("a: 1\n")
  let updated = @yamlkit.set_path(
    node,
    @yamlkit.parse_path("x.y.z"),
    @yaml.Node::scalar("deep"),
  )
  let value = @yamlkit.get_path(updated, @yamlkit.parse_path("x.y.z"))
  assert_true(value is Some(_))
  match value {
    Some(v) => assert_eq(v.text, "deep")
    None => ()
  }
}

///|
test "set: replaces an existing value and keeps siblings" {
  let node = @yaml.parse("a: 1\nb: 2\n")
  let updated = @yamlkit.set_path(
    node,
    @yamlkit.parse_path("a"),
    @yaml.Node::scalar("nine"),
  )
  assert_eq(@yamlkit.to_yaml(updated), "a: nine\nb: 2\n")
}

///|
test "set: indexes into a sequence" {
  let node = @yaml.parse("a:\n  - x\n  - y\n")
  let updated = @yamlkit.set_path(
    node,
    @yamlkit.parse_path("a[1]"),
    @yaml.Node::scalar("z"),
  )
  assert_eq(@yamlkit.to_yaml(updated), "a:\n  - x\n  - z\n")
}

///|
test "unset: removes a key and a sequence item" {
  let node = @yaml.parse("a: 1\nb: 2\nc:\n  - x\n  - y\n")
  let after_key = @yamlkit.unset_path(node, @yamlkit.parse_path("b"))
  assert_eq(@yamlkit.to_yaml(after_key), "a: 1\nc:\n  - x\n  - y\n")
  let after_item = @yamlkit.unset_path(node, @yamlkit.parse_path("c[0]"))
  assert_eq(@yamlkit.to_yaml(after_item), "a: 1\nb: 2\nc:\n  - y\n")
}

///|
test "merge: maps merge deeply and scalars are replaced" {
  let base = @yaml.parse(
    "server:\n  host: a\n  port: 1\n  tls:\n    on: false\n",
  )
  let overlay = @yaml.parse("server:\n  port: 2\n  tls:\n    on: true\n")
  let merged = @yamlkit.merge_nodes(base, overlay, false)
  assert_eq(
    @yamlkit.to_yaml(merged),
    "server:\n  host: a\n  port: 2\n  tls:\n    on: true\n",
  )
}

///|
test "merge: arrays are replaced by default and appended on request" {
  let base = @yaml.parse("list:\n  - a\n  - b\n")
  let overlay = @yaml.parse("list:\n  - b\n  - c\n")
  let replaced = @yamlkit.merge_nodes(base, overlay, false)
  assert_eq(@yamlkit.to_yaml(replaced), "list:\n  - b\n  - c\n")
  let appended = @yamlkit.merge_nodes(base, overlay, true)
  assert_eq(@yamlkit.to_yaml(appended), "list:\n  - a\n  - b\n  - c\n")
}

///|
test "diff: added, removed and changed values" {
  let before = @yaml.parse("a: 1\nb: 2\nc:\n  - x\n")
  let after = @yaml.parse("a: 1\nb: 3\nd: 4\nc:\n  - x\n  - y\n")
  let ops = @yamlkit.diff_nodes(before, after)
  assert_eq(ops.length(), 3)
  let mut added = 0
  let mut removed = 0
  let mut changed = 0
  for op in ops {
    match op {
      @yamlkit.Added(_, _) => added = added + 1
      @yamlkit.Removed(_, _) => removed = removed + 1
      @yamlkit.Changed(_, _, _) => changed = changed + 1
    }
  }
  assert_eq(added, 2)
  assert_eq(removed, 0)
  assert_eq(changed, 1)
}

///|
test "format: sorts keys, quotes strings and stays idempotent" {
  let style = @yamlkit.style_from_options(2, "block", "double", true)
  let first = @yamlkit.format_source("b: 2\na: x\n", style)
  assert_eq(first, "a: \"x\"\nb: 2\n")
  let second = @yamlkit.format_source(first, style)
  assert_eq(second, first)
}

///|
test "format: comments before a node and at the end survive" {
  let style = @yamlkit.style_from_options(2, "auto", "minimal", false)
  let source = "# top\na: 1\nb: 2\n# bottom\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_true(formatted.contains("# top"))
  assert_true(formatted.contains("# bottom"))
}

///|
test "format: flow layout puts the document on one line" {
  let style = @yamlkit.style_from_options(2, "flow", "minimal", false)
  let formatted = @yamlkit.format_source("a: 1\nb:\n  - x\n", style)
  assert_eq(formatted, "{a: 1, b: [x]}\n")
}

///|
test "gen: infers records, arrays and scalar types" {
  let sample = @yaml.parse(
    "name: web\nport: 8080\nratio: 0.5\ndebug: true\ntags:\n  - a\nserver:\n  host: x\n",
  )
  let code = @yamlkit.generate_types(sample, "Config")
  assert_true(code.contains("pub(all) struct Config {"))
  assert_true(code.contains("name : String"))
  assert_true(code.contains("port : Int"))
  assert_true(code.contains("ratio : Double"))
  assert_true(code.contains("debug : Bool"))
  assert_true(code.contains("tags : Array[String]"))
  assert_true(code.contains("server : ConfigServer"))
}

///|
test "gen: keys become usable identifiers" {
  let sample = @yaml.parse("my-key: 1\n2nd: 2\ntype: x\n")
  let code = @yamlkit.generate_types(sample, "T")
  assert_true(code.contains("my_key : Int"))
  assert_true(code.contains("_2nd : Int"))
  assert_true(code.contains("type_ : String"))
}

///|
test "schema: type, range, required and unknown properties" {
  let schema = @yaml.loads(
    "type: object\nrequired: [server]\nproperties:\n  server:\n    type: object\n    required: [port]\n    properties:\n      port:\n        type: integer\n        minimum: 1\n        maximum: 65535\nadditionalProperties: false\n",
  )
  let bad = @yaml.loads("server:\n  port: 70000\nextra: 1\n")
  let issues = @yamlkit.validate_schema(bad, schema)
  assert_eq(issues.length(), 2)
  let good = @yaml.loads("server:\n  port: 8080\n")
  assert_eq(@yamlkit.validate_schema(good, schema).length(), 0)
}

///|
test "schema: a missing required property is reported" {
  let schema = @yaml.loads("type: object\nrequired: [name]\n")
  let value = @yaml.loads("other: 1\n")
  let issues = @yamlkit.validate_schema(value, schema)
  assert_eq(issues.length(), 1)
  assert_true(issues[0].message.contains("name"))
}

///|
test "diagnostics: text, JSON and SARIF render" {
  let d = @yamlkit.Diagnostic::new(
    "a.yaml",
    3,
    5,
    "tabs",
    @yamlkit.Error,
    "tab used for indentation",
  )
  assert_eq(d.to_text(), "a.yaml:3:5: [error] tabs: tab used for indentation")
  let json = @yamlkit.render_json([d])
  assert_true(json.contains("\"rule\":\"tabs\""))
  let sarif = @yamlkit.render_sarif([d], "0.1.0")
  assert_true(sarif.contains("\"ruleId\":\"tabs\""))
  assert_true(sarif.contains("\"startLine\":3"))
}

///|
test "diagnostics: sorting is by file, line and column" {
  let items = [
    @yamlkit.Diagnostic::new("b.yaml", 1, 1, "x", @yamlkit.Warning, ""),
    @yamlkit.Diagnostic::new("a.yaml", 9, 1, "x", @yamlkit.Warning, ""),
    @yamlkit.Diagnostic::new("a.yaml", 2, 3, "x", @yamlkit.Warning, ""),
  ]
  @yamlkit.sort_diagnostics(items)
  assert_eq(items[0].file, "a.yaml")
  assert_eq(items[0].line, 2)
  assert_eq(items[1].line, 9)
  assert_eq(items[2].file, "b.yaml")
}

///|
test "info: node statistics" {
  let node = @yaml.parse("a:\n  - 1\n  - 2\nb: c\n")
  let stats = @yamlkit.node_stats(node)
  assert_eq(stats.mappings, 1)
  assert_eq(stats.sequences, 1)
  assert_eq(stats.max_depth, 3)
}

///|
test "version: matches moon.mod" {
  let manifest = @fs.read_file_to_string("moon.mod")
  assert_true(manifest.contains("version = \"\{@yamlkit.version}\""))
}

///|
test "fix: whitespace, marker, comment and newline are repaired" {
  let config = @yamlkit.LintConfig::new()
  let source = "#note\r\nname: demo   \r\nlist: [1, 2]"
  let (fixed, remaining) = @yamlkit.fix_source(config, "t.yaml", source)
  assert_eq(fixed, "---\n# note\nname: demo\nlist: [1, 2]\n")
  assert_eq(remaining.length(), 0)
}

///|
test "fix: block scalar text is left exactly as written" {
  let config = @yamlkit.LintConfig::new()
  let source = "---\nscript: |\n  echo hi   \n  done\n"
  let (fixed, remaining) = @yamlkit.fix_source(config, "t.yaml", source)
  assert_eq(fixed, source)
  assert_eq(remaining.length(), 0)
}

///|
test "fix: findings that need a human are kept" {
  let config = @yamlkit.LintConfig::new()
  let (fixed, remaining) = @yamlkit.fix_source(
    config, "t.yaml", "---\nflag: yes\nmode: 0755\n",
  )
  assert_eq(fixed, "---\nflag: yes\nmode: 0755\n")
  assert_true(has_rule(remaining, "truthy"))
  assert_true(has_rule(remaining, "octal-like"))
}

///|
test "fix: a clean file is returned untouched" {
  let config = @yamlkit.LintConfig::new()
  let source = "---\nname: demo\n"
  let (fixed, remaining) = @yamlkit.fix_source(config, "t.yaml", source)
  assert_eq(fixed, source)
  assert_eq(remaining.length(), 0)
}
