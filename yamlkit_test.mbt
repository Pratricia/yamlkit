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

///|
test "format: key order is lexicographic, not by length" {
  let style = @yamlkit.style_from_options(2, "block", "minimal", true)
  let source = "apiVersion: v1\nkind: Deployment\nmetadata:\n  name: web\nspec:\n  replicas: 1\n"
  let formatted = @yamlkit.format_source(source, style)
  let api = formatted.find("apiVersion:")
  let kind = formatted.find("kind:")
  let meta = formatted.find("metadata:")
  let spec = formatted.find("spec:")
  assert_true(
    api is Some(_) && kind is Some(_) && meta is Some(_) && spec is Some(_),
  )
  match (api, kind, meta, spec) {
    (Some(a), Some(k), Some(m), Some(s)) => {
      assert_true(a < k)
      assert_true(k < m)
      assert_true(m < s)
    }
    _ => ()
  }
}

///|
test "format: a comment above a nested key survives the rewrite" {
  let style = @yamlkit.style_from_options(2, "auto", "minimal", false)
  let source = "---\nmetadata:\n  name: web\n  # labels identify the pods\n  labels:\n    app: web\n"
  let formatted = @yamlkit.format_source(source, style)
  assert_true(formatted.contains("# labels identify the pods"))
  assert_true(formatted.contains("labels:"))
}

///|
test "format: a comment stays above its key when keys are sorted" {
  let style = @yamlkit.style_from_options(2, "block", "minimal", true)
  let source = "z: 1\n# about a\na: 2\n"
  let formatted = @yamlkit.format_source(source, style)
  let comment = formatted.find("# about a")
  let key = formatted.find("a: 2")
  match (comment, key) {
    (Some(c), Some(k)) => assert_true(c < k)
    _ => assert_true(false)
  }
}

///|
test "set: keeps the comment above the value being changed" {
  let source = "server:\n  # about port\n  port: 8080\n"
  let documents = @yamlkit.parse_documents(source)
  let updated = @yamlkit.set_path(
    documents[0],
    @yamlkit.parse_path("server.port"),
    @yaml.Node::scalar("9090"),
  )
  let text = @yamlkit.to_yaml(updated)
  assert_true(text.contains("# about port"))
  assert_true(text.contains("port: 9090"))
}

///|
test "set: keeps the anchor when the anchored value is edited" {
  let source = "base: &b\n  x: 1\nref: *b\n"
  let documents = @yamlkit.parse_documents(source)
  let updated = @yamlkit.set_path(
    documents[0],
    @yamlkit.parse_path("base.x"),
    @yaml.Node::scalar("42"),
  )
  let text = @yamlkit.to_yaml(updated)
  assert_true(text.contains("&b"))
  assert_true(text.contains("*b"))
}

///|
test "stream: editing one document keeps the others" {
  let source = "---\nkind: Service\n---\nkind: Deployment\n"
  let documents = @yamlkit.parse_documents(source)
  assert_eq(documents.length(), 2)
  let updated = @yamlkit.set_path(
    documents[1],
    @yamlkit.parse_path("kind"),
    @yaml.Node::scalar("StatefulSet"),
  )
  let text = @yamlkit.emit_stream(
    @yamlkit.replace_document(documents, 1, updated),
  )
  assert_true(text.contains("Service"))
  assert_true(text.contains("StatefulSet"))
  let reread = @yamlkit.parse_documents(text)
  assert_eq(reread.length(), 2)
}

///|
test "stream: a document index is bounds checked" {
  let documents = @yamlkit.parse_documents("a: 1\n")
  assert_true(@yamlkit.document_at(documents, 0) is Some(_))
  assert_true(@yamlkit.document_at(documents, 1) is None)
  assert_true(@yamlkit.document_at(documents, -1) is None)
}

///|
test "alias: resolution reaches the anchored value" {
  let source = "base: &b\n  x: 1\nref: *b\n"
  let root = @yaml.parse(source)
  let reference = @yamlkit.get_path(root, @yamlkit.parse_path("ref"))
  assert_true(reference is Some(_))
  match reference {
    Some(node) =>
      // The raw alias has no value to show...
      assert_true(@yamlkit.to_json_text(node, 2).trim() == "null")
    None => ()
  }
  let resolved = @yamlkit.resolve_aliases(root)
  let value = @yamlkit.get_path(resolved, @yamlkit.parse_path("ref.x"))
  assert_true(value is Some(_))
  match value {
    Some(v) => assert_eq(v.text, "1")
    None => ()
  }
}

///|
test "lint: key order compares text, not length" {
  let config = @yamlkit.LintConfig::new()
  config.set("key-order", @yamlkit.Warning)
  // `b` sorts after `aa` in a dictionary, even though it is shorter.
  let (bad, _) = @yamlkit.lint_source(config, "t.yaml", "---\nb: 1\naa: 2\n")
  assert_true(has_rule(bad, "key-order"))
  let (good, _) = @yamlkit.lint_source(config, "t.yaml", "---\naa: 1\nb: 2\n")
  assert_false(has_rule(good, "key-order"))
}

///|
test "diagnostics: file names sort by text, not length" {
  let items = [
    @yamlkit.Diagnostic::new("b.yaml", 1, 1, "x", @yamlkit.Warning, ""),
    @yamlkit.Diagnostic::new("aa.yaml", 1, 1, "x", @yamlkit.Warning, ""),
  ]
  @yamlkit.sort_diagnostics(items)
  assert_eq(items[0].file, "aa.yaml")
  assert_eq(items[1].file, "b.yaml")
}

///|
test "diff: a stream with several documents compares by position" {
  let before = @yaml.Node::seq([
    @yaml.parse("kind: Service\n"),
    @yaml.parse("kind: Deployment\n"),
  ])
  let after = @yaml.Node::seq([
    @yaml.parse("kind: Ingress\n"),
    @yaml.parse("kind: Deployment\n"),
  ])
  let ops = @yamlkit.diff_nodes(before, after)
  assert_eq(ops.length(), 1)
  match ops[0] {
    @yamlkit.Changed(path, _, _) => assert_eq(path, "[0].kind")
    _ => assert_true(false)
  }
}

///|
test "bom: a UTF-8 BOM is not part of the document" {
  let source = "﻿---\nname: x\n"
  let (diagnostics, summary) = @yamlkit.lint_source(
    @yamlkit.LintConfig::new(),
    "t.yaml",
    source,
  )
  assert_eq(diagnostics.length(), 0)
  assert_eq(summary.documents, 1)
  let formatted = @yamlkit.format_source(source, @yamlkit.default_style())
  assert_false(formatted.has_prefix("\u{FEFF}"))
  assert_true(formatted.contains("name: x"))
}

///|
test "astral: a scalar with an emoji survives a rewrite" {
  let source = "emoji: 🚀\ntext: a🚀b\n"
  let formatted = @yamlkit.format_source(source, @yamlkit.default_style())
  assert_true(formatted.contains("emoji: 🚀"))
  assert_true(formatted.contains("text: a🚀b"))
  let documents = @yamlkit.parse_documents(formatted)
  let value = @yamlkit.get_path(documents[0], @yamlkit.parse_path("text"))
  match value {
    Some(v) => assert_eq(v.text, "a🚀b")
    None => assert_true(false)
  }
}

///|
test "astral: a block scalar with an emoji keeps its line breaks" {
  let source = "script: |\n  one 🚀\n  two\n"
  let formatted = @yamlkit.format_source(source, @yamlkit.default_style())
  let documents = @yamlkit.parse_documents(formatted)
  let value = @yamlkit.get_path(documents[0], @yamlkit.parse_path("script"))
  match value {
    Some(v) => assert_eq(v.text, "one 🚀\ntwo\n")
    None => assert_true(false)
  }
}

///|
test "astral: an emoji key can be addressed" {
  let source = "🚀: 1\n"
  let formatted = @yamlkit.format_source(source, @yamlkit.default_style())
  let documents = @yamlkit.parse_documents(formatted)
  let value = @yamlkit.get_path(documents[0], @yamlkit.parse_path("\"🚀\""))
  match value {
    Some(v) => assert_eq(v.text, "1")
    None => assert_true(false)
  }
}

///|
test "alias: a self reference does not recurse forever" {
  let root = @yaml.parse("a: &x [*x]\n")
  let resolved = @yamlkit.resolve_aliases(root)
  assert_true(@yamlkit.get_path(resolved, @yamlkit.parse_path("a")) is Some(_))
  ignore(@yamlkit.to_json_text(resolved, 2))
}

///|
test "schema: ref, allOf, anyOf, oneOf, const and uniqueItems" {
  let schema = @yaml.loads(
    "$defs:\n  port:\n    type: integer\n    minimum: 1\n    maximum: 65535\ntype: object\nrequired: [server, tags]\nproperties:\n  server:\n    allOf:\n      - type: object\n        required: [port]\n      - properties:\n          port:\n            $ref: \"#/$defs/port\"\n  tags:\n    type: array\n    uniqueItems: true\n    items:\n      type: string\n  mode:\n    oneOf:\n      - const: fast\n      - const: safe\n  note:\n    anyOf:\n      - type: string\n      - type: \"null\"\nminProperties: 2\nmaxProperties: 6\n",
  )
  let good = @yaml.loads(
    "server:\n  port: 8080\ntags: [a, b]\nmode: fast\nnote: hello\n",
  )
  assert_eq(@yamlkit.validate_schema(good, schema).length(), 0)
  let bad = @yaml.loads(
    "server:\n  port: 70000\ntags: [a, a]\nmode: medium\nnote: 12\nextra: 1\n",
  )
  let issues = @yamlkit.validate_schema(bad, schema)
  assert_eq(issues.length(), 4)
  assert_true(issues[0].message.contains("maximum 65535"))
  assert_true(issues[1].message.contains("not unique"))
  assert_true(issues[2].message.contains("oneOf"))
  assert_true(issues[3].message.contains("anyOf"))
}

///|
test "schema: minProperties and maxProperties" {
  let schema = @yaml.loads("type: object\nminProperties: 2\nmaxProperties: 3\n")
  assert_eq(@yamlkit.validate_schema(@yaml.loads("a: 1\n"), schema).length(), 1)
  assert_eq(
    @yamlkit.validate_schema(@yaml.loads("a: 1\nb: 2\nc: 3\nd: 4\n"), schema).length(),
    1,
  )
  assert_eq(
    @yamlkit.validate_schema(@yaml.loads("a: 1\nb: 2\n"), schema).length(),
    0,
  )
}

///|
test "schema: an unresolved ref is reported" {
  let schema = @yaml.loads(
    "type: object\nproperties:\n  a:\n    $ref: \"#/$defs/missing\"\n",
  )
  let issues = @yamlkit.validate_schema(@yaml.loads("a: 1\n"), schema)
  assert_eq(issues.length(), 1)
  assert_true(issues[0].message.contains("cannot resolve"))
}

///|
test "schema: a recursive ref terminates" {
  let schema = @yaml.loads(
    "$defs:\n  node:\n    type: object\n    properties:\n      next:\n        $ref: \"#/$defs/node\"\n$ref: \"#/$defs/node\"\n",
  )
  let value = @yaml.loads("next:\n  next:\n    next:\n      next: 1\n")
  // The innermost value is a number where an object is expected.
  let issues = @yamlkit.validate_schema(value, schema)
  assert_true(issues.length() >= 1)
}

///|
test "lint: empty-lines flags runs, start and end blanks" {
  let config = @yamlkit.LintConfig::new()
  let (body, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\na: 1\n\n\n\nb: 2\n",
  )
  assert_true(has_rule(body, "empty-lines"))
  let (start, _) = @yamlkit.lint_source(config, "t.yaml", "\n---\na: 1\n")
  assert_true(has_rule(start, "empty-lines"))
  let (tail, _) = @yamlkit.lint_source(config, "t.yaml", "---\na: 1\n\n")
  assert_true(has_rule(tail, "empty-lines"))
  let (clean, _) = @yamlkit.lint_source(config, "t.yaml", "---\na: 1\n\nb: 2\n")
  assert_false(has_rule(clean, "empty-lines"))
}

///|
test "lint: blank lines inside a block scalar are content" {
  let config = @yamlkit.LintConfig::new()
  let source = "---\nscript: |\n  one\n\n\n\n  two\n"
  let (diagnostics, _) = @yamlkit.lint_source(config, "t.yaml", source)
  assert_false(has_rule(diagnostics, "empty-lines"))
}

///|
test "lint: hyphens flags extra spaces after a dash" {
  let config = @yamlkit.LintConfig::new()
  let (bad, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nlist:\n  -  one\n",
  )
  assert_true(has_rule(bad, "hyphens"))
  let (good, _) = @yamlkit.lint_source(
    config, "t.yaml", "---\nlist:\n  - one\n  - - 1\n",
  )
  assert_false(has_rule(good, "hyphens"))
}

///|
test "diff: unified output with context and counts" {
  let d = @yamlkit.unified_diff("a\nb\nc\nd\n", "a\nB\nc\nd\n", "f.yaml")
  assert_true(d.contains("--- a/f.yaml"))
  assert_true(d.contains("+++ b/f.yaml"))
  assert_true(d.contains("@@ -1,4 +1,4 @@"))
  assert_true(d.contains("\n-b\n"))
  assert_true(d.contains("\n+B\n"))
  assert_true(d.contains(" c\n"))
  assert_eq(@yamlkit.unified_diff("same\n", "same\n", "f.yaml"), "")
}

///|
test "diff: deletion, insertion and the missing-newline marker" {
  let deleted = @yamlkit.unified_diff("a\nb\nc\n", "a\nc\n", "f")
  assert_true(deleted.contains("@@ -1,3 +1,2 @@"))
  assert_true(deleted.contains("\n-b\n"))
  let inserted = @yamlkit.unified_diff("a\nc\n", "a\nb\nc\n", "f")
  assert_true(inserted.contains("@@ -1,2 +1,3 @@"))
  assert_true(inserted.contains("\n+b\n"))
  let no_newline = @yamlkit.unified_diff("a\nb\n", "a\nb", "f")
  assert_true(no_newline.contains("\\ No newline at end of file"))
}

///|
test "config: format options come from the format section" {
  let options = @yamlkit.format_options_from_yaml(
    "format:\n  indent: 4\n  layout: block\n  quotes: double\n  sort: true\n",
  )
  assert_eq(options.indent, 4)
  assert_eq(options.layout, "block")
  assert_eq(options.quotes, "double")
  assert_true(options.sort)
  let defaults = @yamlkit.format_options_from_yaml("rules:\n  truthy: off\n")
  assert_eq(defaults.indent, 2)
  assert_false(defaults.sort)
}
