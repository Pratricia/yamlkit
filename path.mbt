// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// One step of a path: a mapping key, a sequence index, or a wildcard that
/// matches every child.
pub(all) enum Segment {
  Key(String)
  Index(Int32)
  Wildcard
}

///|
pub fn Segment::describe(self : Segment) -> String {
  match self {
    Key(k) => k
    Index(i) => "[\{i}]"
    Wildcard => "*"
  }
}

///|
/// A path that cannot be read.
pub suberror PathError {
  PathError(String)
}

///|
fn path_chars(text : StringView) -> Array[Char] {
  let out : Array[Char] = []
  for c in text {
    out.push(c)
  }
  out
}

///|
fn digit_value(c : Char) -> Int32? {
  match c {
    '0' => Some(0)
    '1' => Some(1)
    '2' => Some(2)
    '3' => Some(3)
    '4' => Some(4)
    '5' => Some(5)
    '6' => Some(6)
    '7' => Some(7)
    '8' => Some(8)
    '9' => Some(9)
    _ => None
  }
}

///|
fn parse_uint(text : StringView) -> Int32 raise PathError {
  let chars = path_chars(text)
  if chars.length() == 0 {
    raise PathError("empty index in path")
  }
  let mut value = 0
  for c in chars {
    match digit_value(c) {
      Some(d) => {
        // Bound the accumulator before it can overflow Int32; a config file
        // does not have a sequence index this large.
        if value > 100_000_000 {
          raise PathError("sequence index is too large")
        }
        value = value * 10 + d
      }
      None => raise PathError("`\{text}` is not a sequence index")
    }
  }
  value
}

///|
fn path_slice(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  let mut i = start
  while i < end && i < chars.length() {
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
/// Strip the quotes around a key written as `"a.b"` or `'a.b'`.  Double-quoted
/// keys decode the usual backslash escapes; single-quoted keys use YAML's
/// doubled-quote escape and keep backslashes literal.
fn unquote(text : StringView) -> String {
  let chars = path_chars(text)
  if chars.length() == 0 {
    return ""
  }
  let quote = chars[0]
  let buf = StringBuilder()
  let mut i = 1
  while i < chars.length() {
    let c = chars[i]
    if quote == '"' && c == '\\' && i + 1 < chars.length() {
      let next = chars[i + 1]
      buf.write_char(
        match next {
          'n' => '\n'
          't' => '\t'
          'r' => '\r'
          '"' => '"'
          '\\' => '\\'
          _ => next
        },
      )
      i = i + 2
      continue
    }
    if quote == '\'' &&
      c == '\'' &&
      i + 1 < chars.length() &&
      chars[i + 1] == '\'' {
      buf.write_char('\'')
      i = i + 2
      continue
    }
    if c == quote {
      break
    }
    buf.write_char(c)
    i = i + 1
  }
  buf.to_string()
}

///|
/// Whether `text` is exactly one quoted key with no trailing characters.
fn quoted_literal_valid(text : StringView) -> Bool {
  let chars = path_chars(text)
  if chars.length() < 2 || (chars[0] != '"' && chars[0] != '\'') {
    return false
  }
  let quote = chars[0]
  let mut i = 1
  while i < chars.length() {
    let c = chars[i]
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
      return i + 1 == chars.length()
    }
    i = i + 1
  }
  false
}

///|
/// Read a path such as `a.b[0].c`, `$["a.b"].c` or `items[*].name`.
///
/// A leading `$` is optional and stands for the root.  A plain segment runs to
/// the next `.` or `[`; a segment that itself contains those characters is
/// written in quotes, inside or outside brackets.
pub fn parse_path(text : StringView) -> Array[Segment] raise PathError {
  let chars = path_chars(text)
  let segments : Array[Segment] = []
  let n = chars.length()
  let mut i = if n > 0 && chars[0] == '$' { 1 } else { 0 }
  while i < n {
    let c = chars[i]
    if c == '.' {
      i = i + 1
      continue
    }
    if c == '[' {
      let mut j = i + 1
      let mut close = -1
      let mut quote : Char? = None
      while j < n {
        let ch = chars[j]
        match quote {
          Some(q) =>
            if q == '"' && ch == '\\' && j + 1 < n {
              j = j + 1
            } else if q == '\'' &&
              ch == '\'' &&
              j + 1 < n &&
              chars[j + 1] == '\'' {
              j = j + 1
            } else if ch == q {
              quote = None
            }
          None =>
            if ch == '"' || ch == '\'' {
              quote = Some(ch)
            } else if ch == ']' {
              close = j
              break
            }
        }
        j = j + 1
      }
      if close < 0 {
        raise PathError("unclosed `[` in path")
      }
      let buf = StringBuilder()
      for k in (i + 1)..<close {
        buf.write_char(chars[k])
      }
      let inner = buf.to_string().trim()
      if inner == "*" {
        segments.push(Wildcard)
      } else if inner.length() == 0 {
        raise PathError("empty `[]` in path")
      } else if inner.has_prefix("\"") || inner.has_prefix("'") {
        if !quoted_literal_valid(inner) {
          raise PathError("malformed quoted key in path")
        }
        segments.push(Key(unquote(inner)))
      } else {
        segments.push(Index(parse_uint(inner)))
      }
      i = close + 1
      if i < n && chars[i] != '.' && chars[i] != '[' {
        raise PathError("expected `.` or `[` after `]`")
      }
      continue
    }
    let buf = StringBuilder()
    let mut was_quoted = false
    if c == '"' || c == '\'' {
      let quote = c
      let start = i
      i = i + 1
      let mut closed = false
      while i < n {
        let ch = chars[i]
        if quote == '"' && ch == '\\' && i + 1 < n {
          i = i + 2
          continue
        }
        if quote == '\'' && ch == '\'' && i + 1 < n && chars[i + 1] == '\'' {
          i = i + 2
          continue
        }
        if ch == quote {
          i = i + 1
          closed = true
          break
        }
        i = i + 1
      }
      if !closed {
        raise PathError("unclosed quote in path")
      }
      if i < n && chars[i] != '.' && chars[i] != '[' {
        raise PathError("expected `.` or `[` after quoted key")
      }
      was_quoted = true
      buf.write_string(unquote(path_slice(chars, start, i)))
    } else {
      while i < n && chars[i] != '.' && chars[i] != '[' {
        buf.write_char(chars[i])
        i = i + 1
      }
    }
    let key = buf.to_string()
    if key.length() == 0 && !was_quoted {
      raise PathError("empty segment in path")
    }
    segments.push(Key(key))
  }
  segments
}

///|
/// Render a path back to its canonical form, which is what `diff` prints.
pub fn path_to_string(segments : Array[Segment]) -> String {
  let buf = StringBuilder()
  for i in 0..<segments.length() {
    match segments[i] {
      Key(k) => {
        let plain = k.length() > 0 &&
          !k.contains(".") &&
          !k.contains("[") &&
          !k.contains("]") &&
          !k.contains(" ") &&
          !k.contains("\t") &&
          !k.contains("\n") &&
          !k.contains("\r") &&
          !k.contains("\\") &&
          !k.contains("\"") &&
          !k.contains("'")
        if buf.to_string().length() > 0 {
          buf.write_char('.')
        }
        if plain {
          buf.write_string(k)
        } else {
          buf.write_char('"')
          for c in k {
            match c {
              '"' => buf.write_string("\\\"")
              '\\' => buf.write_string("\\\\")
              '\n' => buf.write_string("\\n")
              '\r' => buf.write_string("\\r")
              '\t' => buf.write_string("\\t")
              _ => buf.write_char(c)
            }
          }
          buf.write_char('"')
        }
      }
      Index(n) => buf.write_string("[\{n}]")
      Wildcard => {
        if buf.to_string().length() > 0 {
          buf.write_char('.')
        }
        buf.write_char('*')
      }
    }
  }
  if buf.to_string().length() == 0 {
    "$"
  } else {
    buf.to_string()
  }
}
