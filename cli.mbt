// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// The version printed by `yamlkit version`.  Kept in step with `moon.mod` by
/// a test.
pub let version : String = "0.1.24"

///|
/// The name the tool answers to.
pub let program_name : String = "yamlkit"

///|
fn ends_with(text : StringView, suffix : StringView) -> Bool {
  let chars = chars_of(text)
  let tail = chars_of(suffix)
  if tail.length() > chars.length() {
    return false
  }
  let offset = chars.length() - tail.length()
  for i in 0..<tail.length() {
    if chars[offset + i] != tail[i] {
      return false
    }
  }
  true
}

///|
fn is_directory(path : String) -> Bool {
  @fs.is_dir(path) catch {
    _ => false
  }
}

///|
/// Directory trees that are never interesting to a YAML linter.
fn skipped_directory(name : String) -> Bool {
  match name {
    ".git" | ".hg" | ".svn" | "_build" | ".mooncakes" | "node_modules" => true
    _ => false
  }
}

///|
fn collect_yaml(path : String, out : Array[String]) -> Unit {
  let entries = @fs.read_dir(path) catch { _ => return }
  for name in entries {
    if name == "." || name == ".." || skipped_directory(name) {
      continue
    }
    let full = if ends_with(path, "/") {
      path + name
    } else {
      path + "/" + name
    }
    // Do not follow symbolic links while walking a directory: a link can
    // point outside the tree or loop forever.  Explicitly named arguments are
    // still honoured, and `write_source` refuses to rewrite a link.
    let kind = @fs.kind(full, follow_symlink=false) catch {
      _ => @fs.FileKind::Unknown
    }
    match kind {
      @fs.FileKind::SymLink => continue
      @fs.FileKind::Directory => collect_yaml(full, out)
      _ =>
        if is_directory(full) {
          collect_yaml(full, out)
        } else if ends_with(name, ".yaml") || ends_with(name, ".yml") {
          out.push(full)
        }
    }
  }
}

///|
/// Turn a mix of files and directories into a file list.  A directory means
/// every `*.yaml` / `*.yml` below it, sorted, so `yamlkit lint config/` does
/// what a CI job expects.  Anything that is not a directory is passed through
/// untouched, so an explicitly named file of any extension still works.
fn expand_targets(paths : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for path in paths {
    if is_directory(path) {
      collect_yaml(path, out)
    } else {
      out.push(path)
    }
  }
  for i in 1..<out.length() {
    let item = out[i]
    let mut j = i - 1
    while j >= 0 {
      if text_leq(out[j], item) {
        break
      }
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = item
  }
  out
}

///|
let usage_text : String = "yamlkit - a YAML toolkit for MoonBit\n\nUsage:\n  yamlkit <command> [options] <file...>\n\nCommands:\n  lint     check YAML for problems (--fix repairs the safe ones)\n  fmt      reformat YAML, keeping comments\n  get      print the value at a path\n  set      set the value at a path\n  unset    remove the value at a path\n  merge    deep-merge documents, later files winning\n  diff     show what changed between two documents\n  check    validate a document against a schema\n  gen      generate MoonBit types from a sample\n  info     print shape statistics\n  rules    list the lint rules\n  version  print the version\n\nRun `yamlkit <command> --help` for the options of one command.\n"

///|
fn print_out(text : String) -> Unit {
  // String indices count UTF-16 units, while `chars_of` counts code points;
  // slicing by the latter cuts astral characters in half.  `\n` is ASCII, so
  // the unit-based length is the right one here.
  if text.has_suffix("\n") {
    println(text[0:text.length() - 1].to_owned())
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
  // An in-place write follows the path it was given.  Following a symlink
  // would let a link in a checkout redirect the rewrite to another file (the
  // same class of issue yq fixed for --inplace), and opening a device or pipe
  // is never what a YAML formatter should do.  Only regular files are written.
  let kind = @fs.kind(path, follow_symlink=false) catch {
    _ => @fs.FileKind::Unknown
  }
  match kind {
    @fs.FileKind::SymLink => {
      eprintln("\{program_name}: refusing to write through a symlink: \{path}")
      return false
    }
    @fs.FileKind::Directory
    | @fs.FileKind::Socket
    | @fs.FileKind::Pipe
    | @fs.FileKind::BlockDevice
    | @fs.FileKind::CharDevice
    | @fs.FileKind::Console => {
      eprintln(
        "\{program_name}: refusing to write to a non-regular file: \{path}",
      )
      return false
    }
    _ => ()
  }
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
/// The result of reading one command's arguments.
priv struct Opts {
  flags : Map[String, String]
  multi : Map[String, Array[String]]
  positional : Array[String]
  problem : String?
  /// `--exclude` and `--ignore` values in the order they appeared on the
  /// command line, so a later negation can override an earlier ignore (and
  /// vice versa) even when the two spellings are mixed.
  ignore_order : Array[String]
}

///|
/// Remember one occurrence of a valued option.  Single-valued options use the
/// last occurrence; `--exclude` / `--ignore` read the full list via `values`.
fn record_option(
  flags : Map[String, String],
  multi : Map[String, Array[String]],
  name : String,
  value : String,
) -> Unit {
  flags[name] = value
  match multi.get(name) {
    Some(list) => list.push(value)
    None => multi[name] = [value]
  }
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
  let multi : Map[String, Array[String]] = Map([])
  let positional : Array[String] = []
  let mut problem : String? = None
  let ignore_order : Array[String] = []
  let mut literal = false
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if !literal && a == "--" {
      literal = true
      i = i + 1
      continue
    }
    if !literal && a.has_prefix("-") && a != "-" {
      let (name, inline_value) = split_flag(a)
      if valued.contains(name) {
        match inline_value {
          Some(value) => {
            record_option(flags, multi, name, value)
            if name == "--exclude" || name == "--ignore" {
              ignore_order.push(value)
            }
          }
          None =>
            if i + 1 < args.length() {
              i = i + 1
              record_option(flags, multi, name, args[i])
              if name == "--exclude" || name == "--ignore" {
                ignore_order.push(args[i])
              }
            } else {
              problem = Some("flag \{name} needs a value")
            }
        }
      } else if known.contains(name) {
        match inline_value {
          Some(_) => problem = Some("flag \{name} does not take a value")
          None => flags[name] = ""
        }
      } else {
        problem = Some("unknown flag \{name}")
      }
    } else {
      positional.push(a)
    }
    i = i + 1
  }
  { flags, multi, positional, problem, ignore_order, }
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
fn parse_int_strict(text : StringView) -> Int32? {
  let chars = chars_of(text)
  if chars.length() == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1
  if chars[0] == '-' {
    sign = -1
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= chars.length() {
    return None
  }
  let mut value = 0
  for j in i..<chars.length() {
    match digit_value(chars[j]) {
      Some(d) => {
        // Reject magnitudes that would wrap Int32 before they are used as a
        // size or index (for example an enormous --indent).
        if value > 214_748_364 || (value == 214_748_364 && d > 7) {
          return None
        }
        value = value * 10 + d
      }
      None => return None
    }
  }
  Some(value * sign)
}

///|
fn checked_int_option(
  opts : Opts,
  name : String,
  fallback : Int32,
  minimum : Int32,
  maximum : Int32,
) -> (Int32, String?) {
  if !opts.has(name) {
    return (fallback, None)
  }
  match parse_int_strict(opts.get(name)) {
    Some(value) =>
      if value < minimum {
        (fallback, Some("\{name} must be at least \{minimum}"))
      } else if value > maximum {
        (fallback, Some("\{name} must be at most \{maximum}"))
      } else {
        (value, None)
      }
    None => (fallback, Some("\{name} must be an integer"))
  }
}

///|
fn checked_choice_option(
  opts : Opts,
  name : String,
  allowed : Array[String],
) -> String? {
  if !opts.has(name) {
    return None
  }
  let value = opts.get(name)
  if allowed.contains(value) {
    return None
  }
  let mut list = ""
  for i in 0..<allowed.length() {
    if i > 0 {
      list = list + "|"
    }
    list = list + allowed[i]
  }
  Some("\{name} must be one of \{list}")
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
fn apply_rule_config(
  config : LintConfig,
  name : String,
  value : @json.Json,
) -> Unit {
  match value {
    @json.Json::String(severity) =>
      config.rules[name] = Severity::from_string(severity)
    @json.Json::False => config.rules[name] = Off
    @json.Json::True => ()
    @json.Json::Object(options) => {
      match options.get("level") {
        Some(@json.Json::String(severity)) =>
          config.rules[name] = Severity::from_string(severity)
        Some(@json.Json::False) => config.rules[name] = Off
        _ => ()
      }
      if name == "line-length" {
        match options.get("max") {
          Some(@json.Json::Number(n, ..)) => config.max_line_length = n.to_int()
          _ => ()
        }
      }
      if name == "empty-lines" {
        match options.get("max") {
          Some(@json.Json::Number(n, ..)) => config.empty_lines_max = n.to_int()
          _ => ()
        }
        match options.get("max-start") {
          Some(@json.Json::Number(n, ..)) =>
            config.empty_lines_max_start = n.to_int()
          _ => ()
        }
        match options.get("max-end") {
          Some(@json.Json::Number(n, ..)) =>
            config.empty_lines_max_end = n.to_int()
          _ => ()
        }
      }
      if name == "hyphens" {
        match options.get("max-spaces-after") {
          Some(@json.Json::Number(n, ..)) =>
            config.hyphens_max_spaces = n.to_int()
          _ => ()
        }
      }
      if name == "truthy" {
        match options.get("check-keys") {
          Some(@json.Json::True) => config.truthy_check_keys = true
          Some(@json.Json::False) => config.truthy_check_keys = false
          _ => ()
        }
      }
    }
    _ => ()
  }
}

///|
/// Collect option keys that a rule accepts besides `level`.
fn rule_accepts_option(rule : String, option : String) -> Bool {
  if option == "level" {
    return true
  }
  if rule == "line-length" {
    return option == "max"
  }
  if rule == "empty-lines" {
    return option == "max" || option == "max-start" || option == "max-end"
  }
  if rule == "hyphens" {
    return option == "max-spaces-after"
  }
  if rule == "truthy" {
    return option == "check-keys"
  }
  false
}

///|
fn append_ignore_value(out : Array[String], value : @json.Json) -> Unit {
  match value {
    @json.Json::String(text) =>
      for line in split_lines(text) {
        let trimmed = line.trim()
        if trimmed.length() > 0 {
          out.push(trimmed.to_owned())
        }
      }
    @json.Json::Array(items) =>
      for item in items {
        match item {
          @json.Json::String(text) =>
            if text.trim().length() > 0 {
              out.push(text.trim().to_owned())
            }
          _ => ()
        }
      }
    _ => ()
  }
}

///|
fn ignore_patterns_from_fields(
  fields : Map[String, @json.Json],
) -> Array[String] {
  let out : Array[String] = []
  match fields.get("ignore") {
    Some(value) => append_ignore_value(out, value)
    None => ()
  }
  match fields.get("exclude") {
    Some(value) => append_ignore_value(out, value)
    None => ()
  }
  out
}

///|
/// Ignore patterns declared under top-level `ignore:` / `exclude:` in a
/// configuration file.  `ignore` may be a newline-separated string (as in
/// yamllint) or a list; `exclude` accepts either form too.
pub fn ignore_patterns_from_yaml(text : String) -> Array[String] {
  let value = @yaml.loads(text) catch { _ => return [] }
  match value {
    @json.Json::Object(fields) => ignore_patterns_from_fields(fields)
    _ => []
  }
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
            apply_rule_config(config, name, value)
          }
        }
        _ => ()
      }
      config.ignore_patterns = ignore_patterns_from_fields(fields)
    }
    _ => ()
  }
  config
}

///|
fn known_rule_name(name : String) -> Bool {
  for i in 0..<rule_catalog.length() {
    if rule_catalog[i].0 == name {
      return true
    }
  }
  false
}

///|
fn valid_config_severity(s : String) -> Bool {
  match s {
    "off" | "info" | "warning" | "error" => true
    _ => false
  }
}

///|
fn checked_integer_option(
  options : Map[String, @json.Json],
  key : String,
  rule : String,
  minimum : Int32,
) -> String? {
  match options.get(key) {
    None | Some(@json.Json::Null) => None
    Some(@json.Json::Number(n, ..)) =>
      if n > 2_147_483_647.0 {
        Some("rule '\{rule}'.\{key} is out of range")
      } else if n.floor() != n || n < minimum.to_double() {
        Some("rule '\{rule}'.\{key} must be an integer of at least \{minimum}")
      } else {
        None
      }
    Some(_) => Some("rule '\{rule}'.\{key} must be a number")
  }
}

///|
/// Check a `yamlkit.yml` before using it.  Configuration mistakes used to be
/// ignored silently (a typo in `rules:` or `format:` just did nothing); a
/// lint or fmt run now fails with exit 2 and names the bad field instead.
pub fn config_error(text : String) -> String? {
  if text.trim().length() == 0 {
    return None
  }
  let value = @yaml.loads(text) catch {
    _ => return Some("config is not valid YAML")
  }
  match value {
    @json.Json::Null => None
    @json.Json::Object(fields) => {
      let allowed_top : Array[String] = [
        "rules", "max-line-length", "format", "ignore", "exclude",
      ]
      for entry in fields.to_array() {
        let (key, _) = entry
        if !allowed_top.contains(key) {
          return Some("unknown config key '\{key}'")
        }
      }
      for key in ["ignore", "exclude"] {
        match fields.get(key) {
          None | Some(@json.Json::Null) | Some(@json.Json::String(_)) => ()
          Some(@json.Json::Array(items)) => {
            let mut i = 0
            while i < items.length() {
              match items[i] {
                @json.Json::String(text) =>
                  if text.trim().length() == 0 {
                    return Some("\{key}[\{i}] must be a non-empty pattern")
                  }
                _ => return Some("\{key} must be a list of strings")
              }
              i = i + 1
            }
          }
          Some(_) => return Some("\{key} must be a list of strings or a string")
        }
      }
      match fields.get("max-line-length") {
        None | Some(@json.Json::Null) => ()
        Some(@json.Json::Number(n, ..)) =>
          if n > 2_147_483_647.0 {
            return Some("max-line-length is out of range")
          } else if n.floor() != n || n < 1.0 {
            return Some("max-line-length must be a positive integer")
          }
        Some(_) => return Some("max-line-length must be a number")
      }
      match fields.get("rules") {
        Some(@json.Json::Object(rules)) => {
          let entries = rules.to_array()
          for entry in entries {
            let (name, rule_value) = entry
            if !known_rule_name(name) {
              return Some("unknown rule '\{name}'")
            }
            match rule_value {
              @json.Json::String(severity) =>
                if !valid_config_severity(severity) {
                  return Some("rule '\{name}' has unknown level '\{severity}'")
                }
              @json.Json::True | @json.Json::False => ()
              @json.Json::Object(options) => {
                match options.get("level") {
                  None | Some(@json.Json::Null) => ()
                  Some(@json.Json::String(severity)) =>
                    if !valid_config_severity(severity) {
                      return Some(
                        "rule '\{name}' has unknown level '\{severity}'",
                      )
                    }
                  Some(@json.Json::False) => ()
                  Some(_) =>
                    return Some(
                      "rule '\{name}'.level must be a severity string",
                    )
                }
                for option_entry in options.to_array() {
                  let (option, _) = option_entry
                  if !rule_accepts_option(name, option) {
                    return Some("rule '\{name}' has unknown option '\{option}'")
                  }
                }
                if name == "line-length" {
                  match checked_integer_option(options, "max", name, 1) {
                    Some(message) => return Some(message)
                    None => ()
                  }
                } else if name == "empty-lines" {
                  match checked_integer_option(options, "max", name, 0) {
                    Some(message) => return Some(message)
                    None => ()
                  }
                  match checked_integer_option(options, "max-start", name, 0) {
                    Some(message) => return Some(message)
                    None => ()
                  }
                  match checked_integer_option(options, "max-end", name, 0) {
                    Some(message) => return Some(message)
                    None => ()
                  }
                } else if name == "hyphens" {
                  match
                    checked_integer_option(options, "max-spaces-after", name, 0) {
                    Some(message) => return Some(message)
                    None => ()
                  }
                } else if name == "truthy" {
                  match options.get("check-keys") {
                    None
                    | Some(@json.Json::Null)
                    | Some(@json.Json::True)
                    | Some(@json.Json::False) => ()
                    Some(_) =>
                      return Some("rule 'truthy'.check-keys must be a boolean")
                  }
                }
              }
              _ =>
                return Some(
                  "rule '\{name}' must be a severity or a mapping of options",
                )
            }
          }
        }
        Some(@json.Json::Null) | None => ()
        _ => return Some("rules must be a mapping")
      }
      match fields.get("format") {
        Some(@json.Json::Object(format)) => {
          let allowed_format : Array[String] = [
            "indent", "layout", "quotes", "sort",
          ]
          for entry in format.to_array() {
            let (key, _) = entry
            if !allowed_format.contains(key) {
              return Some("format has unknown key '\{key}'")
            }
          }
          match format.get("indent") {
            None | Some(@json.Json::Null) => ()
            Some(@json.Json::Number(n, ..)) =>
              if n.floor() != n || n < 1.0 || n > 1000.0 {
                return Some("format.indent must be a positive integer")
              }
            Some(_) => return Some("format.indent must be a number")
          }
          match format.get("layout") {
            None | Some(@json.Json::Null) => ()
            Some(@json.Json::String(s)) =>
              if s != "auto" && s != "block" && s != "flow" {
                return Some("format.layout must be auto, block or flow")
              }
            Some(_) => return Some("format.layout must be a string")
          }
          match format.get("quotes") {
            None | Some(@json.Json::Null) => ()
            Some(@json.Json::String(s)) =>
              if s != "minimal" && s != "single" && s != "double" {
                return Some("format.quotes must be minimal, single or double")
              }
            Some(_) => return Some("format.quotes must be a string")
          }
          match format.get("sort") {
            Some(@json.Json::True)
            | Some(@json.Json::False)
            | Some(@json.Json::Null)
            | None => ()
            _ => return Some("format.sort must be a boolean")
          }
        }
        Some(@json.Json::Null) | None => ()
        _ => return Some("format must be a mapping")
      }
      None
    }
    _ => Some("config must be a mapping")
  }
}

///|
/// Formatting preferences under `format:` in `yamlkit.yml`.
pub(all) struct FormatOptions {
  mut indent : Int32
  mut layout : String
  mut quotes : String
  mut sort : Bool
}

///|
pub fn FormatOptions::new() -> FormatOptions {
  { indent: 2, layout: "", quotes: "", sort: false, }
}

///|
pub fn format_options_from_yaml(text : String) -> FormatOptions {
  let options = FormatOptions::new()
  let value = @yaml.loads(text) catch { _ => return options }
  match value {
    @json.Json::Object(fields) =>
      match fields.get("format") {
        Some(@json.Json::Object(format)) => {
          match format.get("indent") {
            Some(@json.Json::Number(n, ..)) => options.indent = n.to_int()
            _ => ()
          }
          match format.get("layout") {
            Some(@json.Json::String(s)) => options.layout = s
            _ => ()
          }
          match format.get("quotes") {
            Some(@json.Json::String(s)) => options.quotes = s
            _ => ()
          }
          match format.get("sort") {
            Some(@json.Json::True) => options.sort = true
            Some(@json.Json::False) => options.sort = false
            _ => ()
          }
        }
        _ => ()
      }
    _ => ()
  }
  options
}

///|

///|
fn current_cwd() -> String {
  match @env.current_dir() {
    Some(dir) => normalize_path(dir)
    None => "."
  }
}

///|
/// The loaded configuration text plus the path it came from (`None` when no
/// config file was found, which is valid and means defaults) and its ignore
/// patterns.
priv struct ConfigText {
  path : String?
  text : String
  ignore_patterns : Array[String]
}

///|
/// Cache of loaded config files keyed by absolute path, so a monorepo with
/// one config per package reads each file once per run.
priv struct ConfigCache {
  texts : Map[String, ConfigText]
}

///|
/// Which config applies to one target file: `--config FILE` when given,
/// otherwise the nearest `yamlkit.yml` (or `.yaml` / dot-prefixed variant)
/// walking up from the file's directory.  `--no-config` disables discovery.
fn config_for_target(opts : Opts, file : String) -> String? {
  if opts.has("--no-config") {
    None
  } else if opts.has("--config") {
    Some(opts.get("--config"))
  } else {
    let cwd = current_cwd()
    let abs = absolute_path(file, cwd)
    let start = match parent_dir(abs) {
      Some(dir) => dir
      None => cwd
    }
    discover_config_from(start)
  }
}

///|
fn resolve_config_text(
  opts : Opts,
  file : String,
  cache : ConfigCache,
) -> ConfigText? {
  match config_for_target(opts, file) {
    None => Some({ path: None, text: "", ignore_patterns: [], })
    Some(path) => {
      let cwd = current_cwd()
      let key = absolute_path(path, cwd)
      match cache.texts.get(key) {
        Some(data) => Some(data)
        None =>
          match read_source(path) {
            Some(text) => {
              let clean = strip_bom(text)
              match config_error(clean) {
                Some(message) => {
                  eprintln("\{program_name}: \{path}: \{message}")
                  None
                }
                None => {
                  let data : ConfigText = {
                    path: Some(path),
                    text: clean,
                    ignore_patterns: ignore_patterns_from_yaml(clean),
                  }
                  cache.texts[key] = data
                  Some(data)
                }
              }
            }
            None => None
          }
      }
    }
  }
}

///|
/// Patterns supplied on the command line, in their original order across
/// both `--exclude` and its alias `--ignore`, so last-match-wins negation
/// works when the two spellings are mixed.
fn Opts::values(self : Opts, name : String) -> Array[String] {
  match self.multi.get(name) {
    Some(list) => list
    None => []
  }
}

///|
fn cli_ignore_patterns(opts : Opts) -> Array[String] {
  let out : Array[String] = []
  if opts.ignore_order.length() > 0 {
    for pattern in opts.ignore_order {
      out.push(pattern)
    }
  } else {
    for pattern in opts.values("--exclude") {
      out.push(pattern)
    }
    for pattern in opts.values("--ignore") {
      out.push(pattern)
    }
  }
  out
}

///|
/// Whether one target file is skipped: it is the active config file, it
/// matches a config `ignore` / `exclude` pattern (relative to the config
/// file's directory), or it matches a CLI `--exclude` / `--ignore` pattern
/// (relative to the working directory).  Config patterns run first, so a CLI
/// `!pattern` can re-include a config-ignored file.
fn is_file_ignored(
  file : String,
  config_file : String?,
  config_patterns : Array[String],
  cli_patterns : Array[String],
) -> Bool {
  let cwd = current_cwd()
  let abs = absolute_path(file, cwd)
  // The project's own `yamlkit.yml` is configuration, not a target: walking
  // a directory should not lint or reformat the tool's config file.
  match config_file {
    Some(path) => if abs == absolute_path(path, cwd) { return true }
    None => ()
  }
  if config_patterns.length() == 0 && cli_patterns.length() == 0 {
    return false
  }
  let config_base = match config_file {
    Some(path) =>
      match parent_dir(absolute_path(path, cwd)) {
        Some(dir) => dir
        None => cwd
      }
    None => cwd
  }
  let rel_config = relative_to(config_base, abs)
  let rel_cwd = relative_to(cwd, abs)
  let mut ignored = is_ignored(rel_config, config_patterns)
  ignored = apply_ignore_patterns(ignored, rel_cwd, cli_patterns)
  ignored
}

///|
/// Build a lint config for one file and apply the CLI severity filters.
fn lint_config_from(text : String, opts : Opts) -> LintConfig {
  let config = config_from_yaml(text)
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
  config
}

///|
/// Whether formatting preserved the semantic value of every document: both
/// inputs parse, have the same document count, and after alias / merge-key
/// resolution every document has the same JSON projection.  Used by
/// `fmt --debug-check` as a runtime guard against a formatter regression.
fn format_preserves_value(before : String, after : String) -> Bool {
  let left_docs = parse_documents(before) catch { _ => return false }
  let right_docs = parse_documents(after) catch { _ => return false }
  if left_docs.length() != right_docs.length() {
    return false
  }
  for i in 0..<left_docs.length() {
    let left = resolve_aliases(left_docs[i]).to_json()
    let right = resolve_aliases(right_docs[i]).to_json()
    if !json_equal(left, right) {
      return false
    }
  }
  true
}

///|
/// Build a format style for one file: its config defaults overridden by any
/// command-line flags.
fn format_style_for(text : String, opts : Opts) -> @yaml.Style {
  let configured = format_options_from_yaml(text)
  let (indent, _) = checked_int_option(
    opts,
    "--indent",
    configured.indent,
    1,
    1000,
  )
  let layout = if opts.has("--layout") {
    opts.get("--layout")
  } else {
    configured.layout
  }
  let quotes = if opts.has("--quotes") {
    opts.get("--quotes")
  } else {
    configured.quotes
  }
  let sort = if opts.has("--no-sort") {
    false
  } else if opts.has("--sort") {
    true
  } else {
    configured.sort
  }
  style_from_options(indent, layout, quotes, sort)
}

///|
fn github_escape_data(text : String) -> String {
  let out = text.replace_all(old="%", new="%25")
  let out = out.replace_all(old="\r", new="%0D")
  out.replace_all(old="\n", new="%0A")
}

///|
fn github_escape_property(text : String) -> String {
  let out = github_escape_data(text)
  let out = out.replace_all(old=":", new="%3A")
  out.replace_all(old=",", new="%2C")
}

///|
/// A GitHub Actions workflow command, the same shape yamllint's `github`
/// output has: `::warning file=...,line=...,col=...::message`.
fn github_annotation(d : Diagnostic) -> String {
  let level = match d.severity {
    Error => "error"
    Warning => "warning"
    Info => "notice"
    Off => "notice"
  }
  "::" +
  level +
  " file=" +
  github_escape_property(d.file) +
  ",line=" +
  d.line.to_string() +
  ",col=" +
  d.column.to_string() +
  "::[" +
  d.rule +
  "] " +
  github_escape_data(d.message)
}

///|
fn cmd_lint(args : Array[String]) -> Int32 {
  let opts = parse_opts(
    args,
    [
      "--config", "--format", "--max-severity", "--min-severity", "--exclude", "--ignore",
    ],
    [
      "-q", "--quiet", "--strict", "--fix", "--list-files", "--no-config", "-h",
      "--help",
    ],
  )
  match opts.problem {
    Some(p) => return fails("lint", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit lint [--config FILE] [--no-config] [--exclude GLOB|--ignore GLOB]... [--format text|json|sarif|github] [--min-severity LEVEL] [--max-severity LEVEL] [--fix] [--list-files] [-q|--quiet] [--strict] FILE...",
    )
    return 0
  }
  match
    checked_choice_option(opts, "--format", ["text", "json", "sarif", "github"]) {
    Some(message) => return fails("lint", message)
    None => ()
  }
  match
    checked_choice_option(opts, "--min-severity", ["info", "warning", "error"]) {
    Some(message) => return fails("lint", message)
    None => ()
  }
  match
    checked_choice_option(opts, "--max-severity", ["info", "warning", "error"]) {
    Some(message) => return fails("lint", message)
    None => ()
  }
  if opts.positional.length() == 0 {
    return fails("lint", "no files given")
  }
  let expanded = expand_targets(opts.positional)
  if expanded.length() == 0 {
    return fails("lint", "no YAML files found")
  }
  let cache : ConfigCache = { texts: Map([]), }
  let cli_patterns = cli_ignore_patterns(opts)
  let lint_cache : Map[String, LintConfig] = Map([])
  let selected : Array[(String, LintConfig)] = []
  for path in expanded {
    let data = match resolve_config_text(opts, path, cache) {
      Some(data) => data
      None => return 2
    }
    if !is_file_ignored(path, data.path, data.ignore_patterns, cli_patterns) {
      let key = match data.path {
        Some(path) => path
        None => ""
      }
      let config = match lint_cache.get(key) {
        Some(config) => config
        None => {
          let built = lint_config_from(data.text, opts)
          lint_cache[key] = built
          built
        }
      }
      selected.push((path, config))
    }
  }
  if opts.has("--list-files") {
    for item in selected {
      let (path, _) = item
      if !@fs.path_exists(path) {
        eprintln("\{program_name}: \{path}: no such file")
        return 2
      }
      println(path)
    }
    return 0
  }
  let output = if opts.has("--format") { opts.get("--format") } else { "text" }
  let fix = opts.has("--fix")
  let all : Array[Diagnostic] = []
  for item in selected {
    let (path, config) = item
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
    "github" =>
      for d in all {
        println(github_annotation(d))
      }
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
  let opts = parse_opts(
    args,
    ["--indent", "--layout", "--quotes", "--config", "--exclude", "--ignore"],
    [
      "--sort", "--no-sort", "--check", "-d", "--diff", "-l", "--list-different",
      "--no-config", "-w", "--write", "--debug-check", "-h", "--help",
    ],
  )
  match opts.problem {
    Some(p) => return fails("fmt", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit fmt [--indent N] [--layout block|flow|auto] [--quotes minimal|single|double] [--sort|--no-sort] [--config FILE] [--no-config] [--exclude GLOB|--ignore GLOB]... [--check] [--diff|-d] [--list-different|-l] [--debug-check] [-w|--write] FILE...",
    )
    return 0
  }
  match checked_choice_option(opts, "--layout", ["auto", "block", "flow"]) {
    Some(message) => return fails("fmt", message)
    None => ()
  }
  match
    checked_choice_option(opts, "--quotes", ["minimal", "single", "double"]) {
    Some(message) => return fails("fmt", message)
    None => ()
  }
  let (_, indent_error) = checked_int_option(opts, "--indent", 1, 1, 1000)
  match indent_error {
    Some(message) => return fails("fmt", message)
    None => ()
  }
  if opts.positional.length() == 0 {
    return fails("fmt", "no files given")
  }
  let expanded = expand_targets(opts.positional)
  if expanded.length() == 0 {
    return fails("fmt", "no YAML files found")
  }
  let cache : ConfigCache = { texts: Map([]), }
  let cli_patterns = cli_ignore_patterns(opts)
  let style_cache : Map[String, @yaml.Style] = Map([])
  let selected : Array[(String, @yaml.Style)] = []
  for path in expanded {
    let data = match resolve_config_text(opts, path, cache) {
      Some(data) => data
      None => return 2
    }
    if !is_file_ignored(path, data.path, data.ignore_patterns, cli_patterns) {
      let key = match data.path {
        Some(path) => path
        None => ""
      }
      let style = match style_cache.get(key) {
        Some(style) => style
        None => {
          let built = format_style_for(data.text, opts)
          style_cache[key] = built
          built
        }
      }
      selected.push((path, style))
    }
  }
  let check = opts.has("--check")
  let diff = opts.has("-d") || opts.has("--diff")
  let list = opts.has("-l") || opts.has("--list-different")
  let write = opts.has("-w") || opts.has("--write")
  let debug_check = opts.has("--debug-check")
  let report_only = check || diff || list
  let mut changed = false
  let mut failed = false
  for item in selected {
    let (path, style) = item
    match read_source(path) {
      Some(source) => {
        let formatted = format_source(source, style) catch {
          _ => {
            eprintln("\{program_name}: \{path}: cannot parse or format YAML")
            failed = true
            ""
          }
        }
        let mut safe = true
        if debug_check &&
          (formatted.length() > 0 || source.length() == 0) &&
          !format_preserves_value(source, formatted) {
          eprintln(
            "\{program_name}: \{path}: formatting changed the document value; file left untouched",
          )
          failed = true
          safe = false
        }
        if safe && (formatted.length() > 0 || source.length() == 0) {
          if formatted != source {
            changed = true
            if list {
              println(path)
            }
            if diff {
              print_out(unified_diff(source, formatted, path))
            }
            if check && !list && !diff {
              println("\{path}: would be reformatted")
            }
            if !report_only {
              if write {
                if !write_source(path, formatted) {
                  failed = true
                }
              } else {
                print_out(formatted)
              }
            }
          } else if !report_only && !write {
            print_out(formatted)
          }
        }
      }
      None => failed = true
    }
  }
  if failed {
    2
  } else if report_only && changed {
    1
  } else {
    0
  }
}

///|
/// Every document in one file, or `None` after printing why it could not be
/// read.  Commands that edit must see the whole stream, or they would silently
/// drop every document after the first.
fn load_stream(file : String, source : String) -> Array[@yaml.Node]? {
  Some(parse_documents(source)) catch {
    _ => {
      eprintln("\{program_name}: \{file}: cannot parse YAML")
      None
    }
  }
}

///|
/// The document a command should act on.  `--document N` picks one; the first
/// is the default.  An out-of-range index is a usage error, not an empty
/// result, so a typo cannot look like "nothing to do".
fn chosen_document(
  command : String,
  opts : Opts,
  documents : Array[@yaml.Node],
) -> Int32? {
  let index = if !opts.has("--document") {
    0
  } else {
    match parse_int_strict(opts.get("--document")) {
      Some(value) => {
        if value < 0 {
          eprintln(
            "\{program_name} \{command}: --document must be a non-negative integer",
          )
          return None
        }
        value
      }
      None => {
        eprintln(
          "\{program_name} \{command}: --document must be a non-negative integer",
        )
        return None
      }
    }
  }
  if index < 0 || index >= documents.length() {
    eprintln(
      "\{program_name} \{command}: document \{index} does not exist; the stream has \{documents.length()}",
    )
    None
  } else {
    Some(index)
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
fn raw_is_collection(node : @yaml.Node) -> Bool {
  match node.kind {
    @yaml.Kind::Mapping(_) | @yaml.Kind::Sequence(_) => true
    _ => false
  }
}

///|
fn huge_path_index(segments : Array[Segment], limit : Int32) -> Int32? {
  for segment in segments {
    match segment {
      Index(index) => if index > limit { return Some(index) }
      _ => ()
    }
  }
  None
}

///|
fn dangling_alias_problem(node : @yaml.Node) -> String? {
  let dangling = dangling_aliases(node)
  if dangling.length() == 0 {
    return None
  }
  let mut names = ""
  for i in 0..<dangling.length() {
    if i > 0 {
      names = names + ", "
    }
    names = names + "*" + dangling[i]
  }
  Some("result leaves \{names} without an anchor")
}

///|
fn cmd_get(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, ["--format", "--indent", "--document"], [
    "--json", "--yaml", "--raw", "--all", "-h", "--help",
  ])
  match opts.problem {
    Some(p) => return fails("get", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit get <path> <file> [--json|--yaml|--raw] [--all] [--document N] [--indent N]",
    )
    return 0
  }
  match checked_choice_option(opts, "--format", ["yaml", "json", "raw"]) {
    Some(message) => return fails("get", message)
    None => ()
  }
  if opts.positional.length() != 2 {
    return fails("get", "usage: yamlkit get <path> <file>")
  }
  let path = opts.positional[0]
  let file = opts.positional[1]
  let source = match read_source(file) {
    Some(source) => source
    None => return 2
  }
  let documents = match load_stream(file, source) {
    Some(documents) => documents
    None => return 2
  }
  let index = match chosen_document("get", opts, documents) {
    Some(index) => index
    None => return 2
  }
  // Aliases carry no value of their own; resolve them so a path that goes
  // through one still finds the value a reader sees.
  let root = resolve_aliases(documents[index])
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
  let (indent, indent_error) = checked_int_option(opts, "--indent", 2, 0, 1000)
  match indent_error {
    Some(message) => return fails("get", message)
    None => ()
  }
  if opts.has("--all") {
    let hits = select_path(root, segments)
    if hits.length() == 0 {
      eprintln("\{program_name} get: no value at \{path}")
      return 1
    }
    if format == "raw" {
      for hit in hits {
        if raw_is_collection(hit) {
          return fails(
            "get", "--raw needs a scalar; use --yaml or --json for a collection",
          )
        }
      }
    }
    for hit in hits {
      print_out(value_output(hit, format, indent))
    }
    0
  } else {
    match get_path(root, segments) {
      Some(value) => {
        if format == "raw" && raw_is_collection(value) {
          return fails(
            "get", "--raw needs a scalar; use --yaml or --json for a collection",
          )
        }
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
  let opts = parse_opts(args, ["--document"], [
    "-i", "--in-place", "-h", "--help",
  ])
  match opts.problem {
    Some(p) => return fails("set", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit set <path> <value> <file> [-i|--in-place] [--document N]",
    )
    return 0
  }
  if opts.positional.length() != 3 {
    return fails("set", "usage: yamlkit set <path> <value> <file>")
  }
  let path = opts.positional[0]
  let value_text = opts.positional[1]
  let file = opts.positional[2]
  let source = match read_source(file) {
    Some(source) => source
    None => return 2
  }
  let documents = match load_stream(file, source) {
    Some(documents) => documents
    None => return 2
  }
  let index = match chosen_document("set", opts, documents) {
    Some(index) => index
    None => return 2
  }
  let segments = parse_path(path) catch {
    PathError(message) => return fails("set", message)
  }
  match huge_path_index(segments, 100_000) {
    Some(index) =>
      return fails(
        "set",
        "sequence index \{index} is too large (maximum 100000)",
      )
    None => ()
  }
  let updated = set_path(
    documents[index],
    segments,
    value_from_text(value_text),
  )
  match dangling_alias_problem(updated) {
    Some(message) => return fails("set", message)
    None => ()
  }
  // Every other document is written back untouched.
  let text = restore_shebang_lines(
    source,
    emit_stream(replace_document(documents, index, updated)),
  )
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
  let opts = parse_opts(args, ["--document"], [
    "-i", "--in-place", "-h", "--help",
  ])
  match opts.problem {
    Some(p) => return fails("unset", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit unset <path> <file> [-i|--in-place] [--document N]",
    )
    return 0
  }
  if opts.positional.length() != 2 {
    return fails("unset", "usage: yamlkit unset <path> <file>")
  }
  let path = opts.positional[0]
  let file = opts.positional[1]
  let source = match read_source(file) {
    Some(source) => source
    None => return 2
  }
  let documents = match load_stream(file, source) {
    Some(documents) => documents
    None => return 2
  }
  let index = match chosen_document("unset", opts, documents) {
    Some(index) => index
    None => return 2
  }
  let segments = parse_path(path) catch {
    PathError(message) => return fails("unset", message)
  }
  let updated = unset_path(documents[index], segments)
  match dangling_alias_problem(updated) {
    Some(message) => return fails("unset", message)
    None => ()
  }
  let text = restore_shebang_lines(
    source,
    emit_stream(replace_document(documents, index, updated)),
  )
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
    print_out(
      "Usage: yamlkit merge [--append-arrays] [-i|--in-place] <base> <overlay...>",
    )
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
  let base_documents = match load_stream(base_path, base_source) {
    Some(documents) => documents
    None => return 2
  }
  if base_documents.length() != 1 {
    return fails(
      "merge",
      "\{base_path} holds \{base_documents.length()} documents; merge works on single-document files",
    )
  }
  let mut merged = base_documents[0]
  for i in 1..<opts.positional.length() {
    let path = opts.positional[i]
    let source = match read_source(path) {
      Some(source) => source
      None => return 2
    }
    let documents = match load_stream(path, source) {
      Some(documents) => documents
      None => return 2
    }
    if documents.length() != 1 {
      return fails(
        "merge",
        "\{path} holds \{documents.length()} documents; merge works on single-document files",
      )
    }
    merged = merge_nodes(merged, documents[0], opts.has("--append-arrays"))
  }
  match dangling_alias_problem(merged) {
    Some(message) => return fails("merge", message)
    None => ()
  }
  let text = restore_shebang_lines(base_source, to_yaml(merged))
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
/// What `diff` compares.  A one-document file on both sides is that document;
/// when either side holds several documents both sides are compared as a
/// sequence, so `[1].kind` reads naturally in the output and a document added
/// at the end of a stream shows up as an addition.
fn diff_root(documents : Array[@yaml.Node], as_stream : Bool) -> @yaml.Node {
  if !as_stream && documents.length() == 1 {
    return resolve_aliases(documents[0])
  }
  let items : Array[@yaml.Node] = []
  for document in documents {
    items.push(resolve_aliases(document))
  }
  @yaml.Node::seq(items)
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
  if opts.positional.length() != 2 {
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
  let before_documents = match load_stream(opts.positional[0], before_source) {
    Some(documents) => documents
    None => return 2
  }
  let after_documents = match load_stream(opts.positional[1], after_source) {
    Some(documents) => documents
    None => return 2
  }
  let as_stream = before_documents.length() != 1 ||
    after_documents.length() != 1
  let before = diff_root(before_documents, as_stream)
  let after = diff_root(after_documents, as_stream)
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
  let opts = parse_opts(
    args,
    ["--schema", "--format", "--config", "--exclude", "--ignore"],
    ["--no-config", "-h", "--help"],
  )
  match opts.problem {
    Some(p) => return fails("check", p)
    None => ()
  }
  if wants_help(opts) {
    print_out(
      "Usage: yamlkit check --schema <schema.yaml> [--format text|json] [--config FILE] [--no-config] [--exclude GLOB|--ignore GLOB]... <file...>",
    )
    return 0
  }
  match checked_choice_option(opts, "--format", ["text", "json"]) {
    Some(message) => return fails("check", message)
    None => ()
  }
  if opts.has("--schema") == false || opts.positional.length() == 0 {
    return fails("check", "--schema and at least one file are required")
  }
  let expanded = expand_targets(opts.positional)
  if expanded.length() == 0 {
    return fails("check", "no YAML files found")
  }
  let schema_source = match read_source(opts.get("--schema")) {
    Some(source) => source
    None => return 2
  }
  let schema = @yaml.loads(strip_bom(schema_source)) catch {
    _ => return fails("check", "cannot parse the schema")
  }
  let cache : ConfigCache = { texts: Map([]), }
  let cli_patterns = cli_ignore_patterns(opts)
  // The schema named by --schema is a reference, not a document to validate.
  let cwd = current_cwd()
  let schema_file = absolute_path(opts.get("--schema"), cwd)
  let files : Array[String] = []
  for path in expanded {
    if absolute_path(path, cwd) == schema_file {
      continue
    }
    let data = match resolve_config_text(opts, path, cache) {
      Some(data) => data
      None => return 2
    }
    if !is_file_ignored(path, data.path, data.ignore_patterns, cli_patterns) {
      files.push(path)
    }
  }
  let format = if opts.has("--format") { opts.get("--format") } else { "text" }
  let findings : Array[(String, String, String)] = []
  let mut errors = 0
  for path in files {
    let source = match read_source(path) {
      Some(source) => source
      None => return 2
    }
    // Validate every document and resolve anchors / merge keys first, so a
    // schema sees the same values a reader does.
    let documents = @yaml.parse_all(strip_bom(source)) catch {
      _ => {
        findings.push((path, "$", "cannot parse YAML"))
        errors = errors + 1
        continue
      }
    }
    for i in 0..<documents.length() {
      let value = resolve_aliases(documents[i]).to_json()
      let issues = validate_schema(value, schema)
      for issue in issues {
        let shown = if documents.length() > 1 {
          "document[\{i}]: \{issue.path}"
        } else {
          issue.path
        }
        findings.push((path, shown, issue.message))
      }
      errors = errors + issues.length()
    }
  }
  if format == "json" {
    let buf = StringBuilder()
    buf.write_string("[")
    for i in 0..<findings.length() {
      if i > 0 {
        buf.write_string(",")
      }
      let (file, path, message) = findings[i]
      buf.write_string("{\"file\":\"")
      buf.write_string(json_escape(file))
      buf.write_string("\",\"path\":\"")
      buf.write_string(json_escape(path))
      buf.write_string("\",\"message\":\"")
      buf.write_string(json_escape(message))
      buf.write_string("\"}")
    }
    buf.write_string("]")
    print_out(buf.to_string())
  } else {
    for finding in findings {
      let (file, path, message) = finding
      println("\{file}: \{path}: \{message}")
    }
  }
  if errors == 0 {
    0
  } else {
    1
  }
}

///|
fn cmd_gen(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, ["--name", "--document"], ["-h", "--help"])
  match opts.problem {
    Some(p) => return fails("gen", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit gen [--name Root] [--document N] <sample.yaml>")
    return 0
  }
  if opts.positional.length() != 1 {
    return fails(
      "gen", "usage: yamlkit gen [--name Root] [--document N] <sample.yaml>",
    )
  }
  let file = opts.positional[0]
  let source = match read_source(file) {
    Some(source) => source
    None => return 2
  }
  let documents = match load_stream(file, source) {
    Some(documents) => documents
    None => return 2
  }
  let index = match chosen_document("gen", opts, documents) {
    Some(index) => index
    None => return 2
  }
  let name = if opts.has("--name") { opts.get("--name") } else { "Config" }
  print_out(generate_types(resolve_aliases(documents[index]), name))
  0
}

///|
fn cmd_info(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, ["--format"], ["-h", "--help"])
  match opts.problem {
    Some(p) => return fails("info", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit info [--format text|json] <file...>")
    return 0
  }
  match checked_choice_option(opts, "--format", ["text", "json"]) {
    Some(message) => return fails("info", message)
    None => ()
  }
  if opts.positional.length() == 0 {
    return fails("info", "no files given")
  }
  let files = expand_targets(opts.positional)
  if files.length() == 0 {
    return fails("info", "no YAML files found")
  }
  let format = if opts.has("--format") { opts.get("--format") } else { "text" }
  // file, documents, nodes, mappings, sequences, scalars, depth
  let rows : Array[(String, Int32, Int32, Int32, Int32, Int32, Int32)] = []
  for path in files {
    let source = match read_source(path) {
      Some(source) => source
      None => return 2
    }
    let documents = @yaml.parse_all(strip_bom(source)) catch {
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
    rows.push(
      (path, documents.length(), nodes, mappings, sequences, scalars, depth),
    )
  }
  if format == "json" {
    let buf = StringBuilder()
    buf.write_string("[")
    for i in 0..<rows.length() {
      if i > 0 {
        buf.write_string(",")
      }
      let (file, documents, nodes, mappings, sequences, scalars, depth) = rows[i]
      buf.write_string("{\"file\":\"")
      buf.write_string(json_escape(file))
      buf.write_string(
        "\",\"documents\":\{documents},\"nodes\":\{nodes},\"mappings\":\{mappings},\"sequences\":\{sequences},\"scalars\":\{scalars},\"depth\":\{depth}}",
      )
    }
    buf.write_string("]")
    print_out(buf.to_string())
  } else {
    for row in rows {
      let (path, documents, nodes, mappings, sequences, scalars, depth) = row
      println(
        "\{path}: documents=\{documents} nodes=\{nodes} mappings=\{mappings} sequences=\{sequences} scalars=\{scalars} depth=\{depth}",
      )
    }
  }
  0
}

///|
fn cmd_version(args : Array[String]) -> Int32 {
  let opts = parse_opts(args, [], ["-h", "--help"])
  match opts.problem {
    Some(p) => return fails("version", p)
    None => ()
  }
  if wants_help(opts) {
    print_out("Usage: yamlkit version")
    return 0
  }
  if opts.positional.length() > 0 {
    return fails("version", "version takes no arguments")
  }
  println(version)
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
  if opts.positional.length() > 0 {
    return fails("rules", "rules takes no arguments")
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
    "version" => cmd_version(rest)
    "-V" | "--version" => {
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
