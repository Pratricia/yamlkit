// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Every rule the linter knows, with its default severity and a one-line
/// description.
pub let rule_catalog : Array[(String, Severity, String)] = [
  (
    "trailing-spaces",
    Warning,
    "a line ends with a space or a tab, which hides in diffs",
  ),
  ("tabs", Error, "indentation uses a tab instead of spaces"),
  ("line-length", Warning, "a line is longer than the configured width"),
  ("final-newline", Warning, "the file does not end with a newline"),
  ("crlf", Warning, "the file uses CRLF line endings"),
  ("document-start", Warning, "the stream does not begin with `---`"),
  ("empty-document", Warning, "a document has no content"),
  ("duplicate-key", Error, "a mapping repeats a key, and the last one wins"),
  ("key-order", Off, "keys of a mapping are not in ascending order"),
  (
    "truthy",
    Warning,
    "a plain scalar such as `yes` or `off` reads as a boolean in YAML 1.1",
  ),
  (
    "octal-like",
    Warning,
    "a plain scalar such as `0755` reads as an octal number in YAML 1.1",
  ),
  (
    "sexagesimal",
    Info,
    "a plain scalar such as `1:30` reads as a base-60 number in YAML 1.1",
  ),
  ("comment-spacing", Warning, "a comment starts with `#` and no space"),
  (
    "empty-lines",
    Warning,
    "more than two blank lines in a row, or blank lines at the start or end of a file",
  ),
  (
    "hyphens",
    Warning,
    "a block sequence entry has more than one space after `-`",
  ),
  (
    "non-printable",
    Error,
    "a line contains a control character that YAML 1.2 does not allow",
  ),
  ("multi-document", Info, "the stream holds more than one document"),
  ("parse-error", Error, "the document is not valid YAML"),
]

///|
/// Which rules run, and with what severity.
pub(all) struct LintConfig {
  rules : Map[String, Severity]
  mut max_line_length : Int32
  mut empty_lines_max : Int32
  mut empty_lines_max_start : Int32
  mut empty_lines_max_end : Int32
  mut hyphens_max_spaces : Int32
  mut truthy_check_keys : Bool
  mut ignore_patterns : Array[String]
}

///|
pub fn LintConfig::new() -> LintConfig {
  let rules : Map[String, Severity] = Map([])
  for i in 0..<rule_catalog.length() {
    let (name, severity, _) = rule_catalog[i]
    rules[name] = severity
  }
  {
    rules,
    max_line_length: 120,
    empty_lines_max: 2,
    empty_lines_max_start: 0,
    empty_lines_max_end: 0,
    hyphens_max_spaces: 1,
    truthy_check_keys: true,
    ignore_patterns: [],
  }
}

///|
pub fn LintConfig::severity(self : LintConfig, rule : String) -> Severity {
  match self.rules.get(rule) {
    Some(s) => s
    None => Off
  }
}

///|
/// Turn one rule on or off, e.g. `cfg.set("key-order", Off)`.
pub fn LintConfig::set(
  self : LintConfig,
  rule : String,
  severity : Severity,
) -> Unit {
  self.rules[rule] = severity
}

///|
/// Silence every rule less serious than `severity`.
pub fn LintConfig::keep(self : LintConfig, severity : Severity) -> Unit {
  for i in 0..<rule_catalog.length() {
    let (name, _, _) = rule_catalog[i]
    if self.severity(name).rank() > severity.rank() {
      self.rules[name] = Off
    }
  }
}

///|
priv struct Frame {
  is_map : Bool
  keys : Map[String, Int32]
  mut last_key : String
  mut has_last_key : Bool
  mut expecting_key : Bool
}

///|
fn Frame::new(is_map : Bool) -> Frame {
  {
    is_map,
    keys: Map([]),
    last_key: "",
    has_last_key: false,
    expecting_key: is_map,
  }
}

///|
/// Walks the event stream once and records everything a rule might want, so
/// each rule is a cheap read instead of another parse.
priv struct Linter {
  file : String
  config : LintConfig
  diagnostics : Array[Diagnostic]
  node_lines : Map[Int32, Unit]
  stack : Array[Frame]
  block_starts : Array[Int32]
  mut doc_count : Int32
  mut document_has_content : Bool
  mut document_line : Int32
  mut max_depth : Int32
  mut scalars : Int32
  mut anchors : Int32
  mut aliases : Int32
  mut parse_failed : Bool
}

///|
fn Linter::new(file : String, config : LintConfig) -> Linter {
  {
    file,
    config,
    diagnostics: [],
    node_lines: Map([]),
    stack: [],
    block_starts: [],
    doc_count: 0,
    document_has_content: false,
    document_line: 0,
    max_depth: 0,
    scalars: 0,
    anchors: 0,
    aliases: 0,
    parse_failed: false,
  }
}

///|
fn Linter::add(
  self : Linter,
  rule : String,
  line : Int32,
  column : Int32,
  message : String,
) -> Unit {
  let severity = self.config.severity(rule)
  if severity == Off {
    return
  }
  self.diagnostics.push(
    Diagnostic::new(self.file, line, column, rule, severity, message),
  )
}

///|
fn Linter::is_on(self : Linter, rule : String) -> Bool {
  self.config.severity(rule) != Off
}

///|
fn is_truthy_word(value : StringView) -> Bool {
  match value {
    "y"
    | "Y"
    | "yes"
    | "Yes"
    | "YES"
    | "n"
    | "N"
    | "no"
    | "No"
    | "NO"
    | "on"
    | "On"
    | "ON"
    | "off"
    | "Off"
    | "OFF" => true
    _ => false
  }
}

///|
/// `0` followed by octal digits, at least two characters.
fn is_octal_like(value : StringView) -> Bool {
  let chars = chars_of(value)
  if chars.length() < 2 || chars[0] != '0' {
    return false
  }
  for i in 1..<chars.length() {
    let c = chars[i]
    if c < '0' || c > '7' {
      return false
    }
  }
  true
}

///|
/// `digits:digits`, every group all digits, with an optional fractional part
/// after the last group (`1:30.5` is a YAML 1.1 sexagesimal float).
fn is_sexagesimal(value : StringView) -> Bool {
  let chars = chars_of(value)
  let mut colons = 0
  let mut digits = 0
  let mut fraction_digits = 0
  let mut seen_dot = false
  for c in chars {
    if c == ':' {
      if seen_dot {
        return false
      }
      colons = colons + 1
    } else if c == '.' {
      if seen_dot || colons == 0 {
        return false
      }
      seen_dot = true
    } else if c >= '0' && c <= '9' {
      if seen_dot {
        fraction_digits = fraction_digits + 1
      } else {
        digits = digits + 1
      }
    } else {
      return false
    }
  }
  colons > 0 && digits > colons && (!seen_dot || fraction_digits > 0)
}

///|
fn style_is_block(style : @yamlc.TScalarStyle) -> Bool {
  match style {
    @yamlc.TScalarStyle::Literal | @yamlc.TScalarStyle::Folded => true
    _ => false
  }
}

///|
fn style_is_plain(style : @yamlc.TScalarStyle) -> Bool {
  match style {
    @yamlc.TScalarStyle::Plain => true
    _ => false
  }
}

///|
impl @yamlc.MarkedEventReceiver for Linter with fn on_event(self, event, marker) {
  let line = marker.line.to_int()
  let column = marker.col.to_int() + 1
  let depth = self.stack.length()
  match event {
    @yamlc.Event::StreamStart => ()
    @yamlc.Event::StreamEnd => ()
    @yamlc.Event::DocumentStart => {
      self.doc_count = self.doc_count + 1
      self.document_has_content = false
      self.document_line = line
      self.stack.clear()
      if self.doc_count == 2 && self.is_on("multi-document") {
        self.add(
          "multi-document", line, column, "stream holds a second document; readers that expect a single document see only the first",
        )
      }
    }
    @yamlc.Event::DocumentEnd => {
      if !self.document_has_content {
        self.add(
          "empty-document",
          self.document_line,
          1,
          "document has no content",
        )
      }
      self.stack.clear()
    }
    @yamlc.Event::Alias(id~) => {
      ignore(id)
      self.node_lines[line] = ()
      self.aliases = self.aliases + 1
      self.document_has_content = true
      if depth > 0 && self.stack[depth - 1].is_map {
        self.stack[depth - 1].expecting_key = !self.stack[depth - 1].expecting_key
      }
    }
    @yamlc.Event::Scalar(value~, style~, id~, ..) => {
      self.node_lines[line] = ()
      self.scalars = self.scalars + 1
      // A bare document marker produces an empty *plain* scalar, while an
      // explicit `""` / `''` / empty block scalar has a quoted or block
      // style and is real content.
      if !(depth == 0 && value.length() == 0 && style_is_plain(style)) {
        self.document_has_content = true
      }
      if id >= 0 {
        self.anchors = self.anchors + 1
      }
      if style_is_block(style) {
        // Content lines of a block scalar are text, not YAML: the text rules
        // must not look at them.  The marker points at the first content
        // line; the exact range is computed from the source after parsing.
        ignore(value)
        self.block_starts.push(line)
      }
      let in_map = depth > 0 && self.stack[depth - 1].is_map
      let is_key = in_map && self.stack[depth - 1].expecting_key
      if is_key {
        match self.stack[depth - 1].keys.get(value) {
          Some(first_line) =>
            self.add(
              "duplicate-key",
              line,
              column,
              "duplicate key '\{value}'; the first one is on line \{first_line}",
            )
          None => self.stack[depth - 1].keys[value] = line
        }
        // Quoted keys participate in ordering too; skipping them made
        // `"b"` followed by `a` pass silently.
        if self.stack[depth - 1].has_last_key &&
          text_gt(self.stack[depth - 1].last_key, value) {
          self.add(
            "key-order",
            line,
            column,
            "key '\{value}' sorts before '\{self.stack[depth - 1].last_key}'; move it up or sort the mapping",
          )
        }
        self.stack[depth - 1].last_key = value
        self.stack[depth - 1].has_last_key = true
        self.stack[depth - 1].expecting_key = false
        if self.config.truthy_check_keys &&
          style_is_plain(style) &&
          is_truthy_word(value) {
          self.add(
            "truthy",
            line,
            column,
            "plain key '\{value}' is a boolean in YAML 1.1 and a string in 1.2; quote it to be unambiguous",
          )
        }
      } else {
        if in_map {
          self.stack[depth - 1].expecting_key = true
        }
        if style_is_plain(style) {
          if is_truthy_word(value) {
            self.add(
              "truthy",
              line,
              column,
              "plain '\{value}' is a boolean in YAML 1.1 and a string in 1.2; quote it to be unambiguous",
            )
          }
          if is_octal_like(value) {
            self.add(
              "octal-like",
              line,
              column,
              "plain '\{value}' is an octal number in YAML 1.1; quote it or drop the leading zero",
            )
          }
          if is_sexagesimal(value) {
            self.add(
              "sexagesimal",
              line,
              column,
              "plain '\{value}' is a base-60 number in YAML 1.1; quote it to keep it a string",
            )
          }
        }
      }
    }
    @yamlc.Event::SequenceStart(..) => {
      self.node_lines[line] = ()
      self.document_has_content = true
      if depth > 0 && self.stack[depth - 1].is_map {
        self.stack[depth - 1].expecting_key = !self.stack[depth - 1].expecting_key
      }
      self.stack.push(Frame::new(false))
      if self.stack.length() > self.max_depth {
        self.max_depth = self.stack.length()
      }
    }
    @yamlc.Event::SequenceEnd => if depth > 0 { ignore(self.stack.pop()) }
    @yamlc.Event::MappingStart(..) => {
      self.node_lines[line] = ()
      self.document_has_content = true
      if depth > 0 && self.stack[depth - 1].is_map {
        self.stack[depth - 1].expecting_key = !self.stack[depth - 1].expecting_key
      }
      self.stack.push(Frame::new(true))
      if self.stack.length() > self.max_depth {
        self.max_depth = self.stack.length()
      }
    }
    @yamlc.Event::MappingEnd => if depth > 0 { ignore(self.stack.pop()) }
  }
}

///|
fn chars_of(s : StringView) -> Array[Char] {
  let out : Array[Char] = []
  for c in s {
    out.push(c)
  }
  out
}

///|
/// Split on `\n` and drop a trailing `\r`, so CRLF files are still read line by
/// line.  The CRLF itself is reported once, by its own rule.
fn split_lines(source : String) -> Array[String] {
  let lines : Array[String] = []
  let buf = StringBuilder()
  for c in source {
    if c == '\n' {
      let mut line = buf.to_string()
      let chars = chars_of(line)
      if chars.length() > 0 && chars[chars.length() - 1] == '\r' {
        line = line[0:line.length() - 1].to_owned()
      }
      lines.push(line)
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  let rest = buf.to_string()
  if rest.length() > 0 {
    let chars = chars_of(rest)
    if chars.length() > 0 && chars[chars.length() - 1] == '\r' {
      lines.push(rest[0:rest.length() - 1].to_owned())
    } else {
      lines.push(rest)
    }
  }
  lines
}

///|
fn has_crlf(source : StringView) -> Bool {
  let chars = chars_of(source)
  for i in 0..<chars.length() {
    if chars[i] == '\r' && i + 1 < chars.length() && chars[i + 1] == '\n' {
      return true
    }
  }
  false
}

///|
fn line_indent(line : StringView) -> Int32 {
  let chars = chars_of(line)
  let mut i = 0
  while i < chars.length() && chars[i] == ' ' {
    i = i + 1
  }
  i
}

///|
/// If `line` ends with a block-scalar header (`|` or `>` with optional
/// chomping/indent indicators and a comment), return its explicit indentation
/// increment (0 when none).  `None` means the line is not a header.
fn block_header_increment(line : StringView) -> Int32? {
  let chars = chars_of(line)
  let mut start = 0
  while start < chars.length() && (chars[start] == ' ' || chars[start] == '\t') {
    start = start + 1
  }
  if start >= chars.length() || chars[start] == '#' {
    return None
  }
  let mut found = -1
  let mut i = chars.length() - 1
  while i >= start {
    if chars[i] == '|' || chars[i] == '>' {
      found = i
      break
    }
    i = i - 1
  }
  if found < 0 {
    return None
  }
  let mut increment = 0
  let mut j = found + 1
  let mut in_comment = false
  while j < chars.length() {
    let c = chars[j]
    if in_comment {
      break
    } else if c == '#' {
      in_comment = true
    } else if c == '+' || c == '-' {
      ()
    } else if c.is_ascii_digit() {
      if c == '0' || increment > 0 {
        return None
      }
      increment = c.to_int() - '0'.to_int()
    } else if c == ' ' || c == '\t' {
      ()
    } else {
      return None
    }
    j = j + 1
  }
  Some(increment)
}

///|
/// Lines occupied by block scalar content.  The event marker identifies the
/// first content line, but its newline count is not the source line count:
/// folded scalars join lines and clip mode always reports a final newline.
/// Instead, find the header line and scan source lines until the indentation
/// drops back, which marks the whole scalar and never the line after it.
fn block_scalar_lines_from_starts(
  source : String,
  starts : Array[Int32],
) -> Map[Int32, Unit] {
  let lines = split_lines(source)
  let out : Map[Int32, Unit] = Map([])
  for start_line in starts {
    let mut header = 0
    let mut increment = 0
    let mut found = false
    // For a non-empty block scalar the marker points at the first content
    // line; the previous non-blank line is the header.  For an empty scalar
    // the marker points at the header itself.
    let mut k = start_line - 1
    while k >= 1 && !found {
      let line = lines[k - 1]
      if line.trim().length() > 0 {
        match block_header_increment(line) {
          Some(inc) => {
            header = k
            increment = inc
            found = true
          }
          None => break
        }
      }
      k = k - 1
    }
    if !found && start_line >= 1 && start_line <= lines.length() {
      match block_header_increment(lines[start_line - 1]) {
        Some(inc) => {
          header = start_line
          increment = inc
          found = true
        }
        None => ()
      }
    }
    if !found {
      continue
    }
    let header_indent = line_indent(lines[header - 1])
    let mut content_indent = -1
    if increment > 0 {
      content_indent = header_indent + increment
    } else {
      let mut j = header
      while j < lines.length() {
        if lines[j].trim().length() > 0 {
          content_indent = line_indent(lines[j])
          break
        }
        j = j + 1
      }
    }
    if content_indent <= header_indent {
      continue
    }
    let mut line_no = header + 1
    while line_no <= lines.length() {
      let line = lines[line_no - 1]
      if line.trim().length() == 0 {
        out[line_no] = ()
        line_no = line_no + 1
      } else if line_indent(line) >= content_indent {
        out[line_no] = ()
        line_no = line_no + 1
      } else {
        break
      }
    }
  }
  out
}

///|
/// Lines that begin inside a multi-line quoted scalar or inside an unclosed
/// flow collection, plus the quote/flow state carried from earlier lines.
/// `lint_text` uses this so a `#` or `- ` line that is actually scalar data
/// is not reported as a standalone comment or block sequence entry.
priv struct LineContexts {
  quoted_cont : Map[Int32, Unit]
  flow_cont : Map[Int32, Unit]
}

///|
fn scan_line_contexts(
  source : String,
  block_lines : Map[Int32, Unit],
) -> LineContexts {
  let lines = split_lines(source)
  let quoted_cont : Map[Int32, Unit] = Map([])
  let flow_cont : Map[Int32, Unit] = Map([])
  let mut quote = '\u{0}'
  let mut flow_depth = 0
  for line_index in 0..<lines.length() {
    let line_no = line_index + 1
    if quote != '\u{0}' {
      quoted_cont[line_no] = ()
    }
    if flow_depth > 0 {
      flow_cont[line_no] = ()
    }
    if block_lines.contains(line_no) {
      continue
    }
    let chars = chars_of(lines[line_index])
    let mut i = 0
    while i < chars.length() {
      let c = chars[i]
      if quote != '\u{0}' {
        if quote == '"' && c == '\\' && i + 1 < chars.length() {
          i = i + 2
          continue
        }
        if quote == '\'' &&
          c == '\'' &&
          i + 1 < chars.length() &&
          chars[i + 1] == '\'' {
          i = i + 2
          continue
        }
        if c == quote {
          quote = '\u{0}'
        }
        i = i + 1
        continue
      }
      if c == '#' && (i == 0 || chars[i - 1] == ' ' || chars[i - 1] == '\t') {
        break
      }
      if (c == '"' || c == '\'') && (i == 0 || is_token_boundary(chars[i - 1])) {
        quote = c
        i = i + 1
        continue
      }
      if c == '[' || c == '{' {
        flow_depth = flow_depth + 1
      } else if (c == ']' || c == '}') && flow_depth > 0 {
        flow_depth = flow_depth - 1
      }
      i = i + 1
    }
  }
  { quoted_cont, flow_cont, }
}

///|
/// Rules that look at the bytes rather than the tree: whitespace, line width,
/// comments and the document marker.
fn lint_text(
  file : String,
  source : String,
  config : LintConfig,
  block_lines : Map[Int32, Unit],
  contexts : LineContexts,
  node_lines : Map[Int32, Unit],
  parse_failed : Bool,
) -> Array[Diagnostic] {
  let diagnostics : Array[Diagnostic] = []
  let lines = split_lines(source)
  let mut seen_meaningful = false
  for i in 0..<lines.length() {
    let line = lines[i]
    let line_no = i + 1
    let in_block = block_lines.contains(line_no)
    let chars = chars_of(line)
    // YAML 1.2's printable set excludes C0 controls other than tab/LF/CR,
    // DEL and the C1 controls other than NEL (U+0085).  Some parsers accept
    // them silently and an editor may hide them, so report them directly.
    // This runs even on block-scalar lines: the restriction applies to every
    // character in the stream.
    if config.severity("non-printable") != Off {
      for pos, c in chars {
        let code = c.to_int()
        let bad = (code < 0x20 && code != 0x09 && code != 0x0D) ||
          (code >= 0x7F && code <= 0x84) ||
          (code >= 0x86 && code <= 0x9F)
        if bad {
          diagnostics.push(
            Diagnostic::new(
              file,
              line_no,
              pos + 1,
              "non-printable",
              config.severity("non-printable"),
              "non-printable control character (code \{code})",
            ),
          )
        }
      }
    }
    if !seen_meaningful {
      let trimmed = line.trim()
      if trimmed.length() > 0 && !trimmed.has_prefix("#") {
        seen_meaningful = true
        // Directives such as `%YAML 1.2` and `%TAG` stand before the
        // document marker; a document that opens with one is not missing
        // `---`, and inserting a marker before a directive would make the
        // stream invalid.
        let has_marker = trimmed == "---" ||
          trimmed.has_prefix("--- ") ||
          trimmed.has_prefix("---\t")
        if !has_marker &&
          !trimmed.has_prefix("%") &&
          config.severity("document-start") != Off {
          diagnostics.push(
            Diagnostic::new(
              file,
              line_no,
              1,
              "document-start",
              config.severity("document-start"),
              "stream does not begin with `---`",
            ),
          )
        }
      }
    }
    if in_block {
      continue
    }
    if config.severity("tabs") != Off && !contexts.quoted_cont.contains(line_no) {
      let mut idx = 0
      while idx < chars.length() && (chars[idx] == ' ' || chars[idx] == '\t') {
        if chars[idx] == '\t' {
          diagnostics.push(
            Diagnostic::new(
              file,
              line_no,
              idx + 1,
              "tabs",
              config.severity("tabs"),
              "tab used for indentation; YAML forbids tabs there",
            ),
          )
          break
        }
        idx = idx + 1
      }
    }
    if chars.length() > 0 {
      let last = chars[chars.length() - 1]
      if (last == ' ' || last == '\t') &&
        config.severity("trailing-spaces") != Off {
        diagnostics.push(
          Diagnostic::new(
            file,
            line_no,
            chars.length(),
            "trailing-spaces",
            config.severity("trailing-spaces"),
            "trailing whitespace",
          ),
        )
      }
    }
    if chars.length() > config.max_line_length &&
      config.severity("line-length") != Off {
      diagnostics.push(
        Diagnostic::new(
          file,
          line_no,
          config.max_line_length + 1,
          "line-length",
          config.severity("line-length"),
          "line is \{chars.length()} characters, over the limit of \{config.max_line_length}",
        ),
      )
    }
    let trimmed = line.trim()
    if trimmed.has_prefix("#") &&
      trimmed.length() > 1 &&
      !contexts.quoted_cont.contains(line_no) {
      let tchars = chars_of(trimmed)
      let second = tchars[1]
      if second != ' ' &&
        second != '#' &&
        second != '!' &&
        config.severity("comment-spacing") != Off {
        let mut indent = 0
        while indent < chars.length() &&
              (chars[indent] == ' ' || chars[indent] == '\t') {
          indent = indent + 1
        }
        diagnostics.push(
          Diagnostic::new(
            file,
            line_no,
            indent + 1,
            "comment-spacing",
            config.severity("comment-spacing"),
            "comment should start with `# `",
          ),
        )
      }
    }
    if config.severity("hyphens") != Off &&
      !contexts.quoted_cont.contains(line_no) &&
      !contexts.flow_cont.contains(line_no) {
      let mut dash = 0
      while dash < chars.length() && chars[dash] == ' ' {
        dash = dash + 1
      }
      // A `-  ...` line inside a multi-line plain scalar is data, not a
      // sequence entry: a real block entry has a node starting on this line
      // (or is a block-scalar header whose scalar content starts later).
      let node_starts_here = parse_failed ||
        node_lines.contains(line_no) ||
        block_header_line(line) is Some(_)
      if node_starts_here &&
        dash < chars.length() &&
        chars[dash] == '-' &&
        dash + 1 < chars.length() &&
        chars[dash + 1] == ' ' {
        let mut j = dash + 1
        while j < chars.length() && chars[j] == ' ' {
          j = j + 1
        }
        let spaces = j - dash - 1
        if spaces > config.hyphens_max_spaces {
          diagnostics.push(
            Diagnostic::new(
              file,
              line_no,
              dash + 2,
              "hyphens",
              config.severity("hyphens"),
              "too many spaces after `-`; use at most \{config.hyphens_max_spaces}",
            ),
          )
        }
      }
    }
  }
  // Runs of blank lines.  A blank line inside a block scalar is content, so a
  // run that touches one is left alone.
  if config.severity("empty-lines") != Off {
    let mut i = 0
    let mut seen_content = false
    while i < lines.length() {
      if lines[i].trim().length() > 0 {
        seen_content = true
        i = i + 1
        continue
      }
      let start = i
      let mut in_block = false
      while i < lines.length() && lines[i].trim().length() == 0 {
        if block_lines.contains(i + 1) {
          in_block = true
        }
        i = i + 1
      }
      let count = i - start
      if in_block {
        continue
      }
      if !seen_content {
        if count > config.empty_lines_max_start {
          diagnostics.push(
            Diagnostic::new(
              file,
              1,
              1,
              "empty-lines",
              config.severity("empty-lines"),
              "blank line at the start of the file",
            ),
          )
        }
      } else if i >= lines.length() {
        if count > config.empty_lines_max_end {
          diagnostics.push(
            Diagnostic::new(
              file,
              start + 1,
              1,
              "empty-lines",
              config.severity("empty-lines"),
              "blank line at the end of the file",
            ),
          )
        }
      } else if count > config.empty_lines_max {
        diagnostics.push(
          Diagnostic::new(
            file,
            start + 1,
            1,
            "empty-lines",
            config.severity("empty-lines"),
            "too many consecutive blank lines (\{count} > \{config.empty_lines_max})",
          ),
        )
      }
    }
  }
  if source.length() > 0 {
    let schars = chars_of(source)
    if schars[schars.length() - 1] != '\n' &&
      config.severity("final-newline") != Off {
      diagnostics.push(
        Diagnostic::new(
          file,
          lines.length(),
          1,
          "final-newline",
          config.severity("final-newline"),
          "file does not end with a newline",
        ),
      )
    }
  }
  diagnostics
}

///|
/// Drop the `\r` of every `\r\n`.  The parser counts a `\r\n` as two line
/// breaks, which shifts block-scalar line numbers, so every pass works on the
/// normalised text.  The CRLF itself is still reported once, against the file.
fn to_lf(source : String) -> String {
  let chars = chars_of(source)
  let buf = StringBuilder()
  for i in 0..<chars.length() {
    let c = chars[i]
    if c == '\r' && i + 1 < chars.length() && chars[i + 1] == '\n' {
      continue
    }
    buf.write_char(c)
  }
  buf.to_string()
}

///|
/// Everything the linter learned about one source, beyond diagnostics.
pub(all) struct LintSummary {
  documents : Int32
  scalars : Int32
  anchors : Int32
  aliases : Int32
  max_depth : Int32
  lines : Int32
}

///|
/// Lint a source string.  The returned diagnostics are sorted.
pub fn lint_source(
  config : LintConfig,
  file : String,
  source : String,
) -> (Array[Diagnostic], LintSummary) {
  let normalised = to_lf(strip_bom(source))
  let linter = Linter::new(file, config)
  let lexical_blocks = block_scalar_lines(normalised)
  let parser_source = parser_safe_source(normalised, lexical_blocks)
  let parser = @yamlc.Parser::Parser(parser_source)
  parser.load(linter, true) catch {
    @yamlc.YamlError(mark~, info~) => {
      linter.parse_failed = true
      linter.add(
        "parse-error",
        mark.line.to_int(),
        mark.col.to_int() + 1,
        "cannot parse YAML: \{info}",
      )
    }
  }
  let blocks = block_scalar_lines_from_starts(normalised, linter.block_starts)
  let contexts = scan_line_contexts(normalised, blocks)
  let text = lint_text(
    file,
    normalised,
    config,
    blocks,
    contexts,
    linter.node_lines,
    linter.parse_failed,
  )
  for d in text {
    linter.diagnostics.push(d)
  }
  if has_crlf(source) && config.severity("crlf") != Off {
    linter.diagnostics.push(
      Diagnostic::new(
        file,
        1,
        1,
        "crlf",
        config.severity("crlf"),
        "file uses CRLF line endings; convert to LF",
      ),
    )
  }
  sort_diagnostics(linter.diagnostics)
  let summary : LintSummary = {
    documents: linter.doc_count,
    scalars: linter.scalars,
    anchors: linter.anchors,
    aliases: linter.aliases,
    max_depth: linter.max_depth,
    lines: split_lines(source).length(),
  }
  (linter.diagnostics, summary)
}

///|
/// Rules whose problem can be removed without guessing what the author meant.
fn can_auto_fix(rule : String) -> Bool {
  match rule {
    "trailing-spaces"
    | "final-newline"
    | "crlf"
    | "document-start"
    | "comment-spacing" => true
    _ => false
  }
}

///|
fn trim_end(text : String) -> String {
  // Only strip the two characters the `trailing-spaces` rule reports.  A
  // general Unicode `trim_end` would also remove NBSP and other whitespace
  // that is data in a scalar value.
  let chars = chars_of(text)
  let mut end = chars.length()
  while end > 0 && (chars[end - 1] == ' ' || chars[end - 1] == '\t') {
    end = end - 1
  }
  let buf = StringBuilder()
  for i in 0..<end {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn ends_with_lf(text : String) -> Bool {
  let chars = chars_of(text)
  chars.length() > 0 && chars[chars.length() - 1] == '\n'
}

///|
/// Rewrite a source with the fixes `yamlkit lint --fix` is allowed to make:
/// LF line endings, no trailing whitespace, exactly one final newline, `# `
/// before a comment's text, and a `---` marker when the stream starts with
/// content.  Anything that would change meaning is left for a human.
///
/// Returns the new text and the diagnostics that are still there afterwards.
pub fn fix_source(
  config : LintConfig,
  file : String,
  source : String,
) -> (String, Array[Diagnostic]) {
  // Work on the BOM-stripped text.  Splitting the original would leave the BOM
  // at the start of the first line, and inserting `---` in front would move it
  // to line 2, where it silently becomes part of the first key.
  let source = strip_bom(source)
  let (diagnostics, _) = lint_source(config, file, source)
  let mut needs_final_newline = false
  let mut needs_marker = false
  let trim_lines : Map[Int32, Unit] = Map([])
  let comment_columns : Map[Int32, Int32] = Map([])
  for d in diagnostics {
    if !can_auto_fix(d.rule) {
      continue
    }
    match d.rule {
      "trailing-spaces" => trim_lines[d.line] = ()
      "comment-spacing" => comment_columns[d.line] = d.column
      "final-newline" => needs_final_newline = true
      "document-start" => needs_marker = true
      // CRLF is fixed by the rebuild below, which always writes LF.
      _ => ()
    }
  }
  let lines = split_lines(source)
  let buf = StringBuilder()
  if needs_marker {
    buf.write_string("---\n")
  }
  for i in 0..<lines.length() {
    let line_no = i + 1
    let mut text = lines[i]
    if trim_lines.contains(line_no) {
      text = trim_end(text)
    }
    match comment_columns.get(line_no) {
      Some(column) => {
        let chars = chars_of(text)
        // The column is 1-based and points at `#`; insert one space after it.
        if column >= 1 && column <= chars.length() {
          text = text[0:column].to_owned() + " " + text[column:].to_owned()
        }
      }
      None => ()
    }
    buf.write_string(text)
    if i + 1 < lines.length() {
      buf.write_string("\n")
    }
  }
  let mut fixed = buf.to_string()
  if lines.length() > 0 && (ends_with_lf(source) || needs_final_newline) {
    fixed = fixed + "\n"
  }
  if fixed == source {
    return (source, diagnostics)
  }
  let (remaining, _) = lint_source(config, file, fixed)
  (fixed, remaining)
}
