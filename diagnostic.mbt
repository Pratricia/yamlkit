// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// How serious a finding is.  `Off` is only used in configuration, never on a
/// diagnostic that is actually reported.
#derive(Eq)
pub(all) enum Severity {
  Error
  Warning
  Info
  Off
}

///|
pub fn Severity::label(self : Severity) -> String {
  match self {
    Error => "error"
    Warning => "warning"
    Info => "info"
    Off => "off"
  }
}

///|
/// Small integer used both for ordering and for `--max-severity`.
pub fn Severity::rank(self : Severity) -> Int32 {
  match self {
    Error => 0
    Warning => 1
    Info => 2
    Off => 3
  }
}

///|
pub fn Severity::from_string(s : StringView) -> Severity {
  match s {
    "error" | "err" | "fatal" => Error
    "warning" | "warn" => Warning
    "info" | "note" => Info
    _ => Off
  }
}

///|
/// A single finding.  `line` and `column` are 1-based; `0` means "unknown".
pub(all) struct Diagnostic {
  file : String
  line : Int32
  column : Int32
  rule : String
  severity : Severity
  message : String
}

///|
pub fn Diagnostic::new(
  file : String,
  line : Int32,
  column : Int32,
  rule : String,
  severity : Severity,
  message : String,
) -> Diagnostic {
  { file, line, column, rule, severity, message, }
}

///|
/// A finding counts when it is at least as serious as the threshold.
pub fn Diagnostic::at_least(self : Diagnostic, threshold : Severity) -> Bool {
  self.severity.rank() <= threshold.rank()
}

///|
/// `file:line:column: [severity] rule: message`, the format editors already
/// know how to jump from.
pub fn Diagnostic::to_text(self : Diagnostic) -> String {
  let location = if self.line > 0 {
    let col = if self.column > 0 { self.column } else { 1 }
    "\{self.file}:\{self.line}:\{col}"
  } else {
    self.file
  }
  "\{location}: [\{self.severity.label()}] \{self.rule}: \{self.message}"
}

///|
/// Escape a string so it can sit between two double quotes in JSON.  JSON
/// forbids every U+0000–U+001F character unescaped, not just the common
/// whitespace ones.
pub fn json_escape(s : StringView) -> String {
  let buf = StringBuilder()
  let hex : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  for c in s {
    let code = c.to_int()
    if code < 0x20 {
      match code {
        0x08 => buf.write_string("\\b")
        0x09 => buf.write_string("\\t")
        0x0A => buf.write_string("\\n")
        0x0C => buf.write_string("\\f")
        0x0D => buf.write_string("\\r")
        _ => {
          buf.write_string("\\u00")
          buf.write_char(hex[code / 16 % 16])
          buf.write_char(hex[code % 16])
        }
      }
    } else {
      match c {
        '"' => buf.write_string("\\\"")
        '\\' => buf.write_string("\\\\")
        _ => buf.write_char(c)
      }
    }
  }
  buf.to_string()
}

///|
fn quote_json(s : StringView) -> String {
  let escaped = json_escape(s)
  "\"" + escaped + "\""
}

///|
/// Machine-readable output: an array of objects, one per finding.
pub fn render_json(diagnostics : Array[Diagnostic]) -> String {
  let buf = StringBuilder()
  buf.write_string("[")
  let mut first = true
  for d in diagnostics {
    if !first {
      buf.write_string(",")
    }
    first = false
    buf.write_string("{\"file\":")
    buf.write_string(quote_json(d.file))
    buf.write_string(",\"line\":")
    buf.write_string(d.line.to_string())
    buf.write_string(",\"column\":")
    buf.write_string(d.column.to_string())
    buf.write_string(",\"rule\":")
    buf.write_string(quote_json(d.rule))
    buf.write_string(",\"severity\":")
    buf.write_string(quote_json(d.severity.label()))
    buf.write_string(",\"message\":")
    buf.write_string(quote_json(d.message))
    buf.write_string("}")
  }
  buf.write_string("]\n")
  buf.to_string()
}

///|
/// SARIF 2.1.0, which GitHub code scanning and most CI dashboards read
/// directly.  It is built by hand on purpose: the tool has no other reason to
/// depend on a JSON writer.
pub fn render_sarif(
  diagnostics : Array[Diagnostic],
  version : String,
) -> String {
  let rules : Array[String] = []
  for d in diagnostics {
    if !rules.contains(d.rule) {
      rules.push(d.rule)
    }
  }
  let buf = StringBuilder()
  buf.write_string(
    "{\"version\":\"2.1.0\",\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"yamlkit\",\"informationUri\":\"https://github.com/Pratricia/yamlkit\",\"version\":",
  )
  buf.write_string(quote_json(version))
  buf.write_string(",\"rules\":[")
  let mut first = true
  for r in rules {
    if !first {
      buf.write_string(",")
    }
    first = false
    buf.write_string("{\"id\":")
    buf.write_string(quote_json(r))
    buf.write_string("}")
  }
  buf.write_string("]}},\"results\":[")
  first = true
  for d in diagnostics {
    if !first {
      buf.write_string(",")
    }
    first = false
    buf.write_string("{\"ruleId\":")
    buf.write_string(quote_json(d.rule))
    buf.write_string(",\"level\":")
    buf.write_string(
      quote_json(
        match d.severity {
          Error => "error"
          Warning => "warning"
          _ => "note"
        },
      ),
    )
    buf.write_string(",\"message\":{\"text\":")
    buf.write_string(quote_json(d.message))
    buf.write_string(
      "},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":",
    )
    buf.write_string(quote_json(d.file))
    buf.write_string("},\"region\":{\"startLine\":")
    buf.write_string(if d.line > 0 { d.line.to_string() } else { "1" })
    buf.write_string(",\"startColumn\":")
    buf.write_string(if d.column > 0 { d.column.to_string() } else { "1" })
    buf.write_string("}}}]}")
  }
  buf.write_string("]}]}\n")
  buf.to_string()
}

///|
/// Stable order: file, then line, then column, then rule.  Insertion sort keeps
/// the code dependency-free and is fine at the size of a repository's worth of
/// findings.
pub fn sort_diagnostics(diagnostics : Array[Diagnostic]) -> Unit {
  let n = diagnostics.length()
  for i in 1..<n {
    let item = diagnostics[i]
    let mut j = i - 1
    while j >= 0 {
      let cur = diagnostics[j]
      let greater = if cur.file != item.file {
        compare_text(cur.file, item.file) > 0
      } else if cur.line != item.line {
        cur.line > item.line
      } else if cur.column != item.column {
        cur.column > item.column
      } else {
        compare_text(cur.rule, item.rule) > 0
      }
      if !greater {
        break
      }
      diagnostics[j + 1] = cur
      j = j - 1
    }
    diagnostics[j + 1] = item
  }
}

///|
/// Return the most serious severity present, or `Info` when there is nothing.
pub fn worst_severity(diagnostics : Array[Diagnostic]) -> Severity {
  let mut worst = Info
  for d in diagnostics {
    if d.severity.rank() < worst.rank() {
      worst = d.severity
    }
  }
  worst
}

///|
/// Group findings by rule, in first-seen order.
pub fn count_by_rule(diagnostics : Array[Diagnostic]) -> Array[(String, Int32)] {
  let counts : Array[(String, Int32)] = []
  for d in diagnostics {
    let mut found = false
    for i in 0..<counts.length() {
      let (rule, n) = counts[i]
      if rule == d.rule {
        counts[i] = (rule, n + 1)
        found = true
        break
      }
    }
    if !found {
      counts.push((d.rule, 1))
    }
  }
  counts
}
