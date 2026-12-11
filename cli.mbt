// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// The version printed by `yamlkit version`.  Kept in step with `moon.mod` by
/// a test.
pub let version : String = "0.1.1"

///|
/// The name the tool answers to.
pub let program_name : String = "yamlkit"

///|
let usage_text : String = "yamlkit - a YAML toolkit for MoonBit\n\nUsage:\n  yamlkit <command> [options] <file...>\n\nCommands:\n  lint     check YAML for problems (--fix repairs the safe ones)\n  fmt      reformat YAML, keeping comments\n  get      print the value at a path\n  set      set the value at a path\n  unset    remove the value at a path\n  merge    deep-merge documents, later files winning\n  diff     show what changed between two documents\n  check    validate a document against a schema\n  gen      generate MoonBit types from a sample\n  info     print shape statistics\n  rules    list the lint rules\n  version  print the version\n\nRun `yamlkit <command> --help` for the options of one command.\n"

///|
fn print_out(text : String) -> Unit {
  let chars = chars_of(text)
  if chars.length() > 0 && chars[chars.length() - 1] == '\n' {
    println(text[0:chars.length() - 1].to_owned())
  } else {
    println(text)
  }
}

///|
fn read_source(path : String) -> String? {
  Some(@fs.read_file_to_string(path)) catch {
    @fs.IOError(message) => {
      eprintln("\{program_name}: cannot read \{path}: \{message}")
      None
    }
  }
}

///|
fn write_source(path : String, text : String) -> Bool {
  try {
    @fs.write_string_to_file(path, text)
    true
  } catch {
    @fs.IOError(message) => {
      eprintln("\{program_name}: cannot write \{path}: \{message}")
      false
    }
  }
}

///|
fn to_int(text : StringView, fallback : Int32) -> Int32 {
  let chars = chars_of(text)
  if chars.length() == 0 {
    return fallback
  }
  let mut value = 0
  for c in chars {
    match digit_value(c) {
      Some(d) => value = value * 10 + d
      None => return fallback
    }
  }
  value
}

///|
/// The result of reading one command's arguments.
priv struct Opts {
  flags : Map[String, String]
  positional : Array[String]
  problem : String?
}

///|
fn split_flag(arg : String) -> (String, String?) {
  let chars = chars_of(arg)
  for i in 0..<chars.length() {
    if chars[i] == '=' {
      return (arg[0:i].to_owned(), Some(arg[i + 1:].to_owned()))
    }
  }
  (arg, None)
}

///|
fn parse_opts(
  args : Array[String],
  valued : Array[String],
  known : Array[String],
) -> Opts {
  let flags : Map[String, String] = Map([])
  let positional : Array[String] = []
  let mut problem : String? = None
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a.has_prefix("-") && a != "-" {
      let (name, inline_value) = split_flag(a)
      if valued.contains(name) {
        match inline_value {
          Some(value) => flags[name] = value
          None =>
            if i + 1 < args.length() {
              i = i + 1
              flags[name] = args[i]
            } else {
              problem = Some("flag \{name} needs a value")
            }
        }
      } else if known.contains(name) {
        flags[name] = ""
      } else {
        problem = Some("unknown flag \{name}")
      }
    } else {
      positional.push(a)
    }
    i = i + 1
  }
  { flags, positional, problem, }
}

///|
fn Opts::has(self : Opts, name : String) -> Bool {
  self.flags.contains(name)
}

///|
fn Opts::get(self : Opts, name : String) -> String {
  self.flags.get_or_default(name, "")
}

///|
fn Opts::int(self : Opts, name : String, fallback : Int32) -> Int32 {
  to_int(self.get(name), fallback)
}

///|
fn fails(command : String, problem : String) -> Int32 {
  eprintln("\{program_name} \{command}: \{problem}")
  2
}

///|
fn wants_help(opts : Opts) -> Bool {
  opts.has("-h") || opts.has("--help")
}

///|
/// Read `rules:` and `max-line-length:` from a YAML configuration file.
pub fn config_from_yaml(text : String) -> LintConfig {
  let config = LintConfig::new()
  let value = @yaml.loads(text) catch { _ => return config }
  match value {
    @json.Json::Object(fields) => {
      match fields.get("max-line-length") {
        Some(@json.Json::Number(n, ..)) => config.max_line_length = n.to_int()
        _ => ()
      }
      match fields.get("rules") {
        Some(@json.Json::Object(rules)) => {
          let entries = rules.to_array()
          for entry in entries {
            let (name, value) = entry
            match value {
              @json.Json::String(severity) =>
                config.rules[name] = Severity::from_string(severity)
              @json.Json::False => config.rules[name] = Off
              @json.Json::True => ()
              _ => ()
            }
          }
        }
        _ => ()
      }
    }
    _ => ()
  }
  config
}

///|
fn load_config(opts : Opts) -> LintConfig? {
  let path = opts.get("--config")
  if path.length() == 0 {
    return Some(LintConfig::new())
  }
  match read_source(path) {
    Some(text) => Some(config_from_yaml(text))
    None => None
  }
}

///|
fn cmd_lint(args : Array[String]) -> Int32 {
  let opts = parse_opts(
    args,
    ["--config", "--format", "--max-severity", "--min-severity"],
    ["-q", "--quiet", "--strict", "--fix", "-h", "--help"],
  )
  match opts.problem {
    Some(p) => return fails("lint", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit lint [--config FILE] [--format text|json|sarif] [--min-severity LEVEL] [--fix] [-q] FILE...",
    )
    return 0
  }
  if opts.positional.length() == 0 {
    return fails("lint", "no files given")
  }
  let config = match load_config(opts) {
    Some(config) => config
    None => return 2
  }
  if opts.has("-q") || opts.has("--quiet") {
    config.keep(Error)
  }
  if opts.has("--strict") {
    config.keep(Info)
  }
  let threshold = if opts.has("--min-severity") {
    opts.get("--min-severity")
  } else {
    opts.get("--max-severity")
  }
  if threshold.length() > 0 {
    config.keep(Severity::from_string(threshold))
  }
  let output = if opts.has("--format") { opts.get("--format") } else { "text" }
  let fix = opts.has("--fix")
  let all : Array[Diagnostic] = []
  for path in opts.positional {
    match read_source(path) {
      Some(source) =>
        if fix {
          let (fixed, remaining) = fix_source(config, path, source)
          if fixed != source {
            if !write_source(path, fixed) {
              return 2
            }
            if output == "text" {
              println("\{path}: fixed")
            }
          }
          for d in remaining {
            all.push(d)
          }
        } else {
          let (diagnostics, _) = lint_source(config, path, source)
          for d in diagnostics {
            all.push(d)
          }
        }
      None => return 2
    }
  }
  match output {
    "json" => print_out(render_json(all))
    "sarif" => print_out(render_sarif(all, version))
    _ =>
      for d in all {
        println(d.to_text())
      }
  }
  if all.length() == 0 {
    if output == "text" {
      println("All files are clean.")
    }
    0
  } else {
    1
  }
}

///|
fn cmd_fmt(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, ["--indent", "--layout", "--quotes"], [
    "--sort", "--check", "-w", "--write", "-h", "--help",
  ])
  match opts.problem {
    Some(p) => return fails("fmt", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit fmt [--indent N] [--layout block|flow|auto] [--quotes minimal|single|double] [--sort] [--check] [-w] FILE...",
    )
    return 0
  }
  if opts.positional.length() == 0 {
    return fails("fmt", "no files given")
  }
  let style = style_from_options(
    opts.int("--indent", 2),
    opts.get("--layout"),
    opts.get("--quotes"),
    opts.has("--sort"),
  )
  let check = opts.has("--check")
  let write = opts.has("-w") || opts.has("--write")
  let mut changed = false
  let mut failed = false
  for path in opts.positional {
    match read_source(path) {
      Some(source) => {
        let formatted = format_source(source, style) catch {
          _ => {
            eprintln("\{program_name}: \{path}: cannot parse YAML")
            failed = true
            ""
          }
        }
        if formatted.length() > 0 || source.length() == 0 {
          if formatted != source {
            changed = true
            if check {
              println("\{path}: would be reformatted")
            } else if write {
              if !write_source(path, formatted) {
                failed = true
              }
            } else {
              print_out(formatted)
            }
          } else if !check && !write {
            print_out(formatted)
          }
        }
      }
      None => failed = true
    }
  }
  if failed {
    2
  } else if check && changed {
    1
  } else {
    0
  }
}

///|
fn first_document(source : String) -> @yaml.Node? {
  try {
    let documents = @yaml.parse_all(source)
    if documents.length() == 0 {
      None
    } else {
      Some(documents[0])
    }
  } catch {
    _ => None
  }
}

///|
fn value_output(node : @yaml.Node, format : String, indent : Int32) -> String {
  match format {
    "json" => to_json_text(node, indent)
    "raw" =>
      match node.kind {
        @yaml.Kind::Str(s) => s
        _ => node.text
      }
    _ => to_yaml(node)
  }
}

///|
fn cmd_get(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, ["--format", "--indent"], [
    "--json", "--yaml", "--raw", "--all", "-h", "--help",
  ])
  match opts.problem {
    Some(p) => return fails("get", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit get <path> <file> [--json|--yaml|--raw] [--all] [--indent N]",
    )
    return 0
  }
  if opts.positional.length() < 2 {
    return fails("get", "usage: yamlkit get <path> <file>")
  }
  let path = opts.positional[0]
  let file = opts.positional[opts.positional.length() - 1]
  let source = match read_source(file) {
    Some(source) => source
    None => return 2
  }
  let root = match first_document(source) {
    Some(root) => root
    None => return fails("get", "\{file}: cannot parse YAML")
  }
  let segments = parse_path(path) catch {
    PathError(message) => return fails("get", message)
  }
  let format = if opts.has("--json") {
    "json"
  } else if opts.has("--raw") {
    "raw"
  } else if opts.has("--format") {
    opts.get("--format")
  } else {
    "yaml"
  }
  let indent = opts.int("--indent", 2)
  if opts.has("--all") {
    let hits = select_path(root, segments)
    if hits.length() == 0 {
      eprintln("\{program_name} get: no value at \{path}")
      return 1
    }
    for hit in hits {
      print_out(value_output(hit, format, indent))
    }
    0
  } else {
    match get_path(root, segments) {
      Some(value) => {
        print_out(value_output(value, format, indent))
        0
      }
      None => {
        eprintln("\{program_name} get: no value at \{path}")
        1
      }
    }
  }
}

///|
fn cmd_set(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, [], ["-i", "--in-place", "-h", "--help"])
  match opts.problem {
    Some(p) => return fails("set", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit set <path> <value> <file> [-i]")
    return 0
  }
  if opts.positional.length() < 3 {
    return fails("set", "usage: yamlkit set <path> <value> <file>")
  }
  let path = opts.positional[0]
  let value_text = opts.positional[1]
  let file = opts.positional[2]
  let source = match read_source(file) {
    Some(source) => source
    None => return 2
  }
  let root = match first_document(source) {
    Some(root) => root
    None => return fails("set", "\{file}: cannot parse YAML")
  }
  let segments = parse_path(path) catch {
    PathError(message) => return fails("set", message)
  }
  let updated = set_path(root, segments, value_from_text(value_text))
  let text = to_yaml(updated)
  if opts.has("-i") || opts.has("--in-place") {
    if write_source(file, text) {
      0
    } else {
      2
    }
  } else {
    print_out(text)
    0
  }
}

///|
fn cmd_unset(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, [], ["-i", "--in-place", "-h", "--help"])
  match opts.problem {
    Some(p) => return fails("unset", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit unset <path> <file> [-i]")
    return 0
  }
  if opts.positional.length() < 2 {
    return fails("unset", "usage: yamlkit unset <path> <file>")
  }
  let path = opts.positional[0]
  let file = opts.positional[1]
  let source = match read_source(file) {
    Some(source) => source
    None => return 2
  }
  let root = match first_document(source) {
    Some(root) => root
    None => return fails("unset", "\{file}: cannot parse YAML")
  }
  let segments = parse_path(path) catch {
    PathError(message) => return fails("unset", message)
  }
  let text = to_yaml(unset_path(root, segments))
  if opts.has("-i") || opts.has("--in-place") {
    if write_source(file, text) {
      0
    } else {
      2
    }
  } else {
    print_out(text)
    0
  }
}

///|
fn cmd_merge(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, [], [
    "-i", "--in-place", "--append-arrays", "-h", "--help",
  ])
  match opts.problem {
    Some(p) => return fails("merge", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit merge [--append-arrays] [-i] <base> <overlay...>")
    return 0
  }
  if opts.positional.length() < 2 {
    return fails("merge", "need a base and at least one overlay")
  }
  let base_path = opts.positional[0]
  let base_source = match read_source(base_path) {
    Some(source) => source
    None => return 2
  }
  let mut merged = match first_document(base_source) {
    Some(root) => root
    None => return fails("merge", "\{base_path}: cannot parse YAML")
  }
  for i in 1..<opts.positional.length() {
    let path = opts.positional[i]
    let source = match read_source(path) {
      Some(source) => source
      None => return 2
    }
    match first_document(source) {
      Some(root) =>
        merged = merge_nodes(merged, root, opts.has("--append-arrays"))
      None => return fails("merge", "\{path}: cannot parse YAML")
    }
  }
  let text = to_yaml(merged)
  if opts.has("-i") || opts.has("--in-place") {
    if write_source(base_path, text) {
      0
    } else {
      2
    }
  } else {
    print_out(text)
    0
  }
}

///|
fn cmd_diff(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, [], ["--json", "-h", "--help"])
  match opts.problem {
    Some(p) => return fails("diff", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit diff <before> <after> [--json]")
    return 0
  }
  if opts.positional.length() < 2 {
    return fails("diff", "usage: yamlkit diff <before> <after>")
  }
  let before_source = match read_source(opts.positional[0]) {
    Some(source) => source
    None => return 2
  }
  let after_source = match read_source(opts.positional[1]) {
    Some(source) => source
    None => return 2
  }
  let before = match first_document(before_source) {
    Some(root) => root
    None => return fails("diff", "cannot parse the first file")
  }
  let after = match first_document(after_source) {
    Some(root) => root
    None => return fails("diff", "cannot parse the second file")
  }
  let ops = diff_nodes(before, after)
  if opts.has("--json") {
    let buf = StringBuilder()
    buf.write_string("[")
    for i in 0..<ops.length() {
      if i > 0 {
        buf.write_string(",")
      }
      match ops[i] {
        Added(path, value) => {
          buf.write_string("{\"op\":\"add\",\"path\":")
          buf.write_string("\"" + json_escape(path) + "\"")
          buf.write_string(",\"value\":")
          buf.write_string(value.to_json().stringify())
          buf.write_string("}")
        }
        Removed(path, value) => {
          buf.write_string("{\"op\":\"remove\",\"path\":")
          buf.write_string("\"" + json_escape(path) + "\"")
          buf.write_string(",\"value\":")
          buf.write_string(value.to_json().stringify())
          buf.write_string("}")
        }
        Changed(path, old, new) => {
          buf.write_string("{\"op\":\"replace\",\"path\":")
          buf.write_string("\"" + json_escape(path) + "\"")
          buf.write_string(",\"before\":")
          buf.write_string(old.to_json().stringify())
          buf.write_string(",\"after\":")
          buf.write_string(new.to_json().stringify())
          buf.write_string("}")
        }
      }
    }
    buf.write_string("]")
    print_out(buf.to_string())
  } else {
    for op in ops {
      match op {
        Added(path, value) =>
          println("+ \{path}: \{value.to_json().stringify()}")
        Removed(path, value) =>
          println("- \{path}: \{value.to_json().stringify()}")
        Changed(path, old, new) =>
          println(
            "~ \{path}: \{old.to_json().stringify()} -> \{new.to_json().stringify()}",
          )
      }
    }
    if ops.length() == 0 {
      println("No structural changes.")
    }
  }
  if ops.length() == 0 {
    0
  } else {
    1
  }
}

///|
fn cmd_check(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, ["--schema"], ["-h", "--help"])
  match opts.problem {
    Some(p) => return fails("check", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit check --schema <schema.yaml> <file...>")
    return 0
  }
  if opts.has("--schema") == false || opts.positional.length() == 0 {
    return fails("check", "--schema and at least one file are required")
  }
  let schema_source = match read_source(opts.get("--schema")) {
    Some(source) => source
    None => return 2
  }
  let schema = @yaml.loads(schema_source) catch {
    _ => return fails("check", "cannot parse the schema")
  }
  let mut errors = 0
  for path in opts.positional {
    let source = match read_source(path) {
      Some(source) => source
      None => return 2
    }
    let value = @yaml.loads(source) catch {
      _ => {
        println("\{path}: cannot parse YAML")
        errors = errors + 1
        continue
      }
    }
    let issues = validate_schema(value, schema)
    for issue in issues {
      println("\{path}: \{issue.path}: \{issue.message}")
    }
    errors = errors + issues.length()
  }
  if errors == 0 {
    0
  } else {
    1
  }
}

///|
fn cmd_gen(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, ["--name"], ["-h", "--help"])
  match opts.problem {
    Some(p) => return fails("gen", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit gen [--name Root] <sample.yaml>")
    return 0
  }
  if opts.positional.length() < 1 {
    return fails("gen", "no sample file given")
  }
  let source = match read_source(opts.positional[0]) {
    Some(source) => source
    None => return 2
  }
  let root = match first_document(source) {
    Some(root) => root
    None => return fails("gen", "cannot parse the sample")
  }
  let name = if opts.has("--name") { opts.get("--name") } else { "Config" }
  print_out(generate_types(root, name))
  0
}

///|
fn cmd_info(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, [], ["-h", "--help"])
  match opts.problem {
    Some(p) => return fails("info", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit info <file...>")
    return 0
  }
  if opts.positional.length() == 0 {
    return fails("info", "no files given")
  }
  for path in opts.positional {
    let source = match read_source(path) {
      Some(source) => source
      None => return 2
    }
    let documents = @yaml.parse_all(source) catch {
      _ => return fails("info", "\{path}: cannot parse YAML")
    }
    let mut nodes = 0
    let mut mappings = 0
    let mut sequences = 0
    let mut scalars = 0
    let mut depth = 0
    for document in documents {
      let stats = node_stats(document)
      nodes = nodes + stats.nodes
      mappings = mappings + stats.mappings
      sequences = sequences + stats.sequences
      scalars = scalars + stats.scalars
      if stats.max_depth > depth {
        depth = stats.max_depth
      }
    }
    println(
      "\{path}: documents=\{documents.length()} nodes=\{nodes} mappings=\{mappings} sequences=\{sequences} scalars=\{scalars} depth=\{depth}",
    )
  }
  0
}

///|
fn cmd_rules(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, [], ["-h", "--help"])
  match opts.problem {
    Some(p) => return fails("rules", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit rules")
    return 0
  }
  for i in 0..<rule_catalog.length() {
    let (name, severity, description) = rule_catalog[i]
    println("\{name} (\{severity.label()}) — \{description}")
  }
  0
}

///|
/// Dispatch one command line.  `argv` is the arguments after the program name.
pub fn run(argv : Array[String]) -> Int32 {
  if argv.length() == 0 {
    print_out(usage_text)
    return 0
  }
  let command = argv[0]
  let rest = argv[1:].to_owned()
  match command {
    "lint" => cmd_lint(rest)
    "fmt" => cmd_fmt(rest)
    "get" => cmd_get(rest)
    "set" => cmd_set(rest)
    "unset" => cmd_unset(rest)
    "merge" => cmd_merge(rest)
    "diff" => cmd_diff(rest)
    "check" => cmd_check(rest)
    "gen" => cmd_gen(rest)
    "info" => cmd_info(rest)
    "rules" => cmd_rules(rest)
    "version" | "-V" | "--version" => {
      println(version)
      0
    }
    "help" | "-h" | "--help" => {
      print_out(usage_text)
      0
    }
    _ => {
      eprintln("\{program_name}: unknown command '\{command}'")
      print_out(usage_text)
      2
    }
  }
}
