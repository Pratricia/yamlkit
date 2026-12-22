// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Practical validators for the JSON Schema `format` keyword.  Unknown format
/// names return `true` (the spec treats format as an annotation unless a
/// vocabulary says otherwise), while the common configuration formats are
/// checked without pulling in a dependency.

///|
fn format_parse_digits(
  chars : Array[Char],
  start : Int32,
  count : Int32,
) -> Int32? {
  if start < 0 || start + count > chars.length() {
    return None
  }
  let mut value = 0
  for i in start..<(start + count) {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    value = value * 10 + (c.to_int() - '0'.to_int())
  }
  Some(value)
}

///|
fn format_is_leap_year(year : Int32) -> Bool {
  year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
}

///|
fn format_days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if format_is_leap_year(year) { 29 } else { 28 }
    _ => 0
  }
}

///|
fn format_is_date(text : String) -> Bool {
  let chars = chars_of(text)
  if chars.length() != 10 || chars[4] != '-' || chars[7] != '-' {
    return false
  }
  match
    (
      format_parse_digits(chars, 0, 4),
      format_parse_digits(chars, 5, 2),
      format_parse_digits(chars, 8, 2),
    ) {
    (Some(year), Some(month), Some(day)) =>
      month >= 1 &&
      month <= 12 &&
      day >= 1 &&
      day <= format_days_in_month(year, month)
    _ => false
  }
}

///|
/// RFC 3339 full-time: `HH:MM:SS[.frac](Z|±HH:MM)`.  A leap second (`60`) is
/// accepted at second 60.
fn format_is_time_rfc3339(text : String) -> Bool {
  let chars = chars_of(text)
  if chars.length() < 9 || chars[2] != ':' || chars[5] != ':' {
    return false
  }
  let hour = match format_parse_digits(chars, 0, 2) {
    Some(v) => v
    None => return false
  }
  let minute = match format_parse_digits(chars, 3, 2) {
    Some(v) => v
    None => return false
  }
  let second = match format_parse_digits(chars, 6, 2) {
    Some(v) => v
    None => return false
  }
  if hour > 23 || minute > 59 || second > 60 {
    return false
  }
  let mut i = 8
  if i < chars.length() && chars[i] == '.' {
    i = i + 1
    let start = i
    while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
      i = i + 1
    }
    if i == start {
      return false
    }
  }
  if i >= chars.length() {
    // JSON Schema's `time` format is RFC 3339 full-time, which requires an
    // offset; accept uppercase and lowercase `z`.
    return false
  }
  let c = chars[i]
  if c == 'Z' || c == 'z' {
    return i + 1 == chars.length()
  }
  if c != '+' && c != '-' {
    return false
  }
  if i + 6 != chars.length() || chars[i + 3] != ':' {
    return false
  }
  let off_hour = match format_parse_digits(chars, i + 1, 2) {
    Some(v) => v
    None => return false
  }
  let off_minute = match format_parse_digits(chars, i + 4, 2) {
    Some(v) => v
    None => return false
  }
  off_hour <= 23 && off_minute <= 59
}

///|
fn format_is_date_time(text : String) -> Bool {
  let chars = chars_of(text)
  if chars.length() < 12 {
    return false
  }
  let sep = chars[10]
  if sep != 'T' && sep != 't' && sep != ' ' {
    return false
  }
  let date = StringBuilder()
  for i in 0..<10 {
    date.write_char(chars[i])
  }
  let time = StringBuilder()
  for i in 11..<chars.length() {
    time.write_char(chars[i])
  }
  format_is_date(date.to_string()) && format_is_time_rfc3339(time.to_string())
}

///|
fn format_split_char(text : String, separator : Char) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for c in text {
    if c == separator {
      out.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  out.push(buf.to_string())
  out
}

///|
fn format_is_ipv4(text : String) -> Bool {
  let parts = format_split_char(text, '.')
  if parts.length() != 4 {
    return false
  }
  for part in parts {
    let chars = chars_of(part)
    if chars.length() == 0 || chars.length() > 3 {
      return false
    }
    if chars.length() > 1 && chars[0] == '0' {
      return false
    }
    let mut value = 0
    for c in chars {
      if c < '0' || c > '9' {
        return false
      }
      value = value * 10 + (c.to_int() - '0'.to_int())
    }
    if value > 255 {
      return false
    }
  }
  true
}

///|
fn format_hex_value(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'a' && c <= 'f' {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else if c >= 'A' && c <= 'F' {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn format_is_hex_group(part : String) -> Bool {
  let chars = chars_of(part)
  if chars.length() == 0 || chars.length() > 4 {
    return false
  }
  for c in chars {
    if format_hex_value(c) is None {
      return false
    }
  }
  true
}

///|
fn format_ipv6_groups(parts : Array[String], allow_ipv4_last : Bool) -> Int32? {
  let mut groups = 0
  for i in 0..<parts.length() {
    let part = parts[i]
    if part.length() == 0 {
      return None
    }
    if part.contains(".") {
      if !allow_ipv4_last || i + 1 != parts.length() || !format_is_ipv4(part) {
        return None
      }
      groups = groups + 2
    } else if format_is_hex_group(part) {
      groups = groups + 1
    } else {
      return None
    }
  }
  Some(groups)
}

///|
fn format_is_ipv6(text : String) -> Bool {
  if text.length() == 0 || text.contains("%") {
    return false
  }
  // Reject non-ASCII up front so the code-point index `double_at` below is
  // also a valid string slice position.
  let chars = chars_of(text)
  for c in chars {
    if c > '\u{007F}' {
      return false
    }
  }
  // Count occurrences of "::"; more than one is never valid.
  let mut double_at = -1
  let mut i = 0
  while i + 1 < chars.length() {
    if chars[i] == ':' && chars[i + 1] == ':' {
      if double_at >= 0 {
        return false
      }
      double_at = i
      i = i + 2
    } else {
      i = i + 1
    }
  }
  if double_at < 0 {
    let parts = format_split_char(text, ':')
    if parts.length() != 8 {
      // An embedded IPv4 address still takes two groups, so the split count
      // is at most seven.
      return match format_ipv6_groups(parts, true) {
        Some(groups) => groups == 8
        None => false
      }
    }
    format_ipv6_groups(parts, true) is Some(8)
  } else {
    if text == "::" {
      return true
    }
    let left = text[0:double_at].to_owned()
    let right = text[double_at + 2:].to_owned()
    let mut left_groups = 0
    if left.length() > 0 {
      match format_ipv6_groups(format_split_char(left, ':'), false) {
        Some(groups) => left_groups = groups
        None => return false
      }
    }
    let mut right_groups = 0
    if right.length() > 0 {
      match format_ipv6_groups(format_split_char(right, ':'), true) {
        Some(groups) => right_groups = groups
        None => return false
      }
    }
    // `::` stands for at least one zero group.
    left_groups + right_groups < 8
  }
}

///|
fn format_is_hostname(text : String) -> Bool {
  if text.length() == 0 || text.length() > 253 {
    return false
  }
  let labels = format_split_char(text, '.')
  for label in labels {
    let chars = chars_of(label)
    if chars.length() == 0 || chars.length() > 63 {
      return false
    }
    if chars[0] == '-' || chars[chars.length() - 1] == '-' {
      return false
    }
    for c in chars {
      if !(c.is_ascii_alphabetic() || (c >= '0' && c <= '9') || c == '-') {
        return false
      }
    }
  }
  true
}

///|
fn format_is_email(text : String) -> Bool {
  let chars = chars_of(text)
  let mut at = -1
  for i in 0..<chars.length() {
    if chars[i] == '@' {
      if at >= 0 {
        return false
      }
      at = i
    }
  }
  if at <= 0 || at + 1 >= chars.length() || at > 64 {
    return false
  }
  // Local part: visible ASCII, no leading/trailing dot, no `..`.
  if chars[0] == '.' || chars[at - 1] == '.' {
    return false
  }
  for i in 0..<at {
    let c = chars[i]
    if c <= ' ' || c >= '\u{007F}' || c == '@' {
      return false
    }
    if c == '.' && i > 0 && chars[i - 1] == '.' {
      return false
    }
  }
  let domain = text[at + 1:].to_owned()
  if !format_is_hostname(domain) {
    return false
  }
  // Practical addresses in config files have a dotted domain and an
  // alphabetic TLD of at least two characters.
  let labels = format_split_char(domain, '.')
  if labels.length() < 2 {
    return false
  }
  let tld = chars_of(labels[labels.length() - 1])
  if tld.length() < 2 {
    return false
  }
  for c in tld {
    if !c.is_ascii_alphabetic() {
      return false
    }
  }
  true
}

///|
fn format_is_uuid(text : String) -> Bool {
  let chars = chars_of(text)
  if chars.length() != 36 {
    return false
  }
  for i in 0..<chars.length() {
    if i == 8 || i == 13 || i == 18 || i == 23 {
      if chars[i] != '-' {
        return false
      }
    } else if format_hex_value(chars[i]) is None {
      return false
    }
  }
  true
}

///|
fn format_is_uri(text : String) -> Bool {
  let chars = chars_of(text)
  if chars.length() == 0 {
    return false
  }
  let mut colon = -1
  for i in 0..<chars.length() {
    let c = chars[i]
    if c == ':' {
      colon = i
      break
    }
    let valid_scheme_start = c.is_ascii_alphabetic()
    let valid_scheme_rest = valid_scheme_start ||
      (c >= '0' && c <= '9') ||
      c == '+' ||
      c == '-' ||
      c == '.'
    if (i == 0 && !valid_scheme_start) || !valid_scheme_rest {
      return false
    }
  }
  if colon <= 0 || colon + 1 >= chars.length() {
    return false
  }
  for i in (colon + 1)..<chars.length() {
    let c = chars[i]
    if c <= ' ' ||
      c >= '\u{007F}' ||
      c == '<' ||
      c == '>' ||
      c == '"' ||
      c == '{' ||
      c == '}' ||
      c == '|' ||
      c == '\\' ||
      c == '^' ||
      c == '`' {
      return false
    }
  }
  true
}

///|
fn schema_format_matches(format : String, text : String) -> Bool {
  match format {
    "email" => format_is_email(text)
    "uri" => format_is_uri(text)
    "date" => format_is_date(text)
    "time" => format_is_time_rfc3339(text)
    "date-time" => format_is_date_time(text)
    "ipv4" => format_is_ipv4(text)
    "ipv6" => format_is_ipv6(text)
    "hostname" => format_is_hostname(text)
    "uuid" => format_is_uuid(text)
    // Unknown formats are annotations, not errors.
    _ => true
  }
}
