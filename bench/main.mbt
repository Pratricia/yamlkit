// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Non-small benchmarks and fixture generation for `yamlkit`.
///
///   moon run bench --target wasm                     # in-memory timings
///   moon run bench --target wasm -- --write DIR      # write CLI fixtures
///
/// The timings are milliseconds measured with `@env.now()`; they are intended
/// for regression watching and honest reporting, not for micro-benchmark
/// comparisons across machines.

///|
fn gen_mapping(count : Int32, value_prefix : String) -> String {
  let buf = StringBuilder()
  buf.write_string("---\n")
  for i in 0..<count {
    buf.write_string("key_")
    buf.write_string(i.to_string())
    buf.write_string(": ")
    buf.write_string(value_prefix)
    buf.write_string("_")
    buf.write_string(i.to_string())
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
fn gen_sequence(count : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string("---\n")
  for i in 0..<count {
    buf.write_string("- item_")
    buf.write_string(i.to_string())
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
fn gen_comments(count : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string("---\n")
  for i in 0..<count {
    buf.write_string("# comment ")
    buf.write_string(i.to_string())
    buf.write_string("\nkey_")
    buf.write_string(i.to_string())
    buf.write_string(": ")
    buf.write_string(i.to_string())
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
fn gen_records(count : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string("---\n")
  for i in 0..<count {
    buf.write_string("- name: item_")
    buf.write_string(i.to_string())
    buf.write_string("\n  value: ")
    buf.write_string(i.to_string())
    buf.write_string("\n  enabled: true\n  tags: [alpha, beta, item_")
    buf.write_string(i.to_string())
    buf.write_string("]\n")
  }
  buf.to_string()
}

///|
fn gen_flow(count : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string("---\nitems: [")
  for i in 0..<count {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string("v")
    buf.write_string(i.to_string())
  }
  buf.write_string("]\n")
  buf.to_string()
}

///|
fn gen_multidoc(count : Int32) -> String {
  let buf = StringBuilder()
  for i in 0..<count {
    buf.write_string("---\nname: doc_")
    buf.write_string(i.to_string())
    buf.write_string("\nvalue: ")
    buf.write_string(i.to_string())
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
fn gen_deep(depth : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string("---\n")
  for i in 0..<depth {
    for _j in 0..<i {
      buf.write_string("  ")
    }
    buf.write_string("level_")
    buf.write_string(i.to_string())
    buf.write_string(":\n")
  }
  for _j in 0..<depth {
    buf.write_string("  ")
  }
  buf.write_string("leaf: value\n")
  buf.to_string()
}

///|
fn gen_block(lines : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string("---\nscript: |\n")
  for i in 0..<lines {
    buf.write_string("  echo line_")
    buf.write_string(i.to_string())
    buf.write_string(" # not a comment\n")
  }
  buf.to_string()
}

///|
fn schema_source() -> String {
  "type: object\nrequired: [key_0, key_19999]\nminProperties: 1000\npropertyNames:\n  pattern: '^key_[0-9]+$'\n"
}

///|
fn join(dir : String, name : String) -> String {
  if dir.has_suffix("/") || dir.has_suffix("\\") {
    dir + name
  } else {
    dir + "/" + name
  }
}

///|
fn write_fixtures(dir : String) -> Unit {
  @fs.create_dir(dir) catch {
    _ => ()
  }
  let files : Array[(String, String)] = [
    ("map20k.yaml", gen_mapping(20000, "value")),
    ("map20k-b.yaml", gen_mapping(20000, "changed")),
    ("seq30k.yaml", gen_sequence(30000)),
    ("comments10k.yaml", gen_comments(10000)),
    ("flow10k.yaml", gen_flow(10000)),
    ("multidoc1k.yaml", gen_multidoc(1000)),
    ("deep150.yaml", gen_deep(150)),
    ("block5k.yaml", gen_block(5000)),
    ("records4k.yaml", gen_records(4000)),
    ("schema.yaml", schema_source()),
  ]
  for entry in files {
    let (name, text) = entry
    let path = join(dir, name)
    @fs.write_string_to_file(path, text) catch {
      @fs.IOError(message) => {
        eprintln("bench: cannot write \{path}: \{message}")
        @env.exit(2)
      }
    }
    println("wrote \{path} (\{text.length()} bytes)")
  }
}

///|
fn report(label : String, bytes : Int32, start : UInt64) -> Unit {
  let elapsed = @env.now() - start
  println("\{label}: \{bytes} bytes in \{elapsed} ms")
}

///|
fn run_benchmarks() -> Unit {
  let style = @yamlkit.style_from_options(2, "auto", "minimal", false)
  let map = gen_mapping(20000, "value")
  let map_b = gen_mapping(20000, "changed")
  let seq = gen_sequence(30000)
  let comments = gen_comments(10000)
  let flow = gen_flow(10000)
  let multidoc = gen_multidoc(1000)
  let deep = gen_deep(150)
  let block = gen_block(5000)
  let records = gen_records(4000)
  let style4 = @yamlkit.style_from_options(4, "auto", "minimal", true)

  let t = @env.now()
  let out = @yamlkit.format_source(map, style) catch {
    _ => abort("format map failed")
  }
  if out.length() == 0 {
    abort("empty formatted map")
  }
  report("format map20k", map.length(), t)

  let t = @env.now()
  let (diagnostics, _) = @yamlkit.lint_source(
    @yamlkit.LintConfig::new(),
    "bench.yaml",
    map,
  )
  if diagnostics.length() < 0 {
    abort("unreachable")
  }
  report("lint map20k", map.length(), t)

  let t = @env.now()
  let docs = @yamlkit.parse_documents(map) catch {
    _ => abort("parse map failed")
  }
  let root = docs[0]
  let path = @yamlkit.parse_path("key_12345") catch {
    _ => abort("parse path failed")
  }
  let hit = @yamlkit.get_path(root, path)
  if hit is None {
    abort("get failed")
  }
  let updated = @yamlkit.set_path(root, path, @yaml.Node::scalar("updated"))
  let text = @yamlkit.to_yaml(updated)
  if text.length() == 0 {
    abort("set produced empty output")
  }
  report("get+set map20k", map.length(), t)

  let t = @env.now()
  let left = @yamlkit.parse_documents(map) catch {
    _ => abort("parse left failed")
  }
  let right = @yamlkit.parse_documents(map_b) catch {
    _ => abort("parse right failed")
  }
  let changes = @yamlkit.diff_nodes(left[0], right[0])
  if changes.length() != 20000 {
    abort("diff count mismatch")
  }
  report("diff map20k", map.length() + map_b.length(), t)

  let t = @env.now()
  let base = @yamlkit.parse_documents(map) catch {
    _ => abort("parse base failed")
  }
  let overlay = @yamlkit.parse_documents(map_b) catch {
    _ => abort("parse overlay failed")
  }
  let merged = @yamlkit.merge_nodes(base[0], overlay[0], false)
  match merged.kind {
    @yaml.Kind::Mapping(_) => ()
    _ => abort("merge result is not a mapping")
  }
  report("merge map20k", map.length() + map_b.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(comments, style) catch {
    _ => abort("format comments failed")
  }
  if out.length() == 0 {
    abort("empty formatted comments")
  }
  report("format comments10k", comments.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(seq, style) catch {
    _ => abort("format sequence failed")
  }
  if out.length() == 0 {
    abort("empty formatted sequence")
  }
  report("format seq30k", seq.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(flow, style) catch {
    _ => abort("format flow failed")
  }
  if out.length() == 0 {
    abort("empty formatted flow")
  }
  report("format flow10k", flow.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(multidoc, style) catch {
    _ => abort("format multidoc failed")
  }
  if out.length() == 0 {
    abort("empty formatted multidoc")
  }
  report("format multidoc1k", multidoc.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(deep, style) catch {
    _ => abort("format deep failed")
  }
  if out.length() == 0 {
    abort("empty formatted deep")
  }
  report("format deep150", deep.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(block, style) catch {
    _ => abort("format block failed")
  }
  if out.length() == 0 {
    abort("empty formatted block")
  }
  report("format block5k", block.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(records, style) catch {
    _ => abort("format records failed")
  }
  if out.length() == 0 {
    abort("empty formatted records")
  }
  report("format records4k", records.length(), t)

  let t = @env.now()
  let out = @yamlkit.format_source(records, style4) catch {
    _ => abort("format records indent4 failed")
  }
  if out.length() == 0 {
    abort("empty formatted records indent4")
  }
  report("format records4k indent4+sort", records.length(), t)

  let t = @env.now()
  let value = @yaml.loads(map) catch { _ => abort("loads map failed") }
  let schema = @yaml.loads(schema_source()) catch {
    _ => abort("loads schema failed")
  }
  let issues = @yamlkit.validate_schema(value, schema)
  if issues.length() != 0 {
    abort("schema found unexpected issues")
  }
  report("schema map20k", map.length(), t)
}

///|
fn main {
  let args = @env.args()
  let rest = if args.length() > 0 { args[1:].to_owned() } else { [] }
  if rest.length() >= 2 && rest[0] == "--write" {
    write_fixtures(rest[1])
  } else {
    run_benchmarks()
  }
}
