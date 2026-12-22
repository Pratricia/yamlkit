// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Normalize a filesystem path to forward slashes and drop `.` / redundant
/// `..` segments.  Keeping this lexical (rather than touching the filesystem)
/// makes ignore matching and config discovery deterministic and cheap.
fn normalize_path(path : String) -> String {
  let chars = chars_of(path)
  let mut prefix = ""
  let mut rooted = false
  let mut start = 0
  if chars.length() >= 2 && chars[1] == ':' && chars[0].is_ascii_alphabetic() {
    let buf = StringBuilder()
    buf.write_char(chars[0])
    buf.write_char(':')
    prefix = buf.to_string()
    start = 2
    if start < chars.length() && (chars[start] == '/' || chars[start] == '\\') {
      start = start + 1
    }
  } else if chars.length() > 0 && (chars[0] == '/' || chars[0] == '\\') {
    rooted = true
    start = 1
  }
  let segments : Array[String] = []
  let buf = StringBuilder()
  let mut i = start
  while i <= chars.length() {
    let c = if i < chars.length() { chars[i] } else { '/' }
    if c == '/' || c == '\\' {
      let segment = buf.to_string()
      buf.reset()
      if segment == "" || segment == "." {
        ()
      } else if segment == ".." {
        if segments.length() > 0 && segments[segments.length() - 1] != ".." {
          ignore(segments.pop())
        } else if !rooted && prefix == "" {
          segments.push("..")
        }
      } else {
        segments.push(segment)
      }
    } else {
      buf.write_char(c)
    }
    i = i + 1
  }
  let body = join_segments(segments, "/")
  if prefix != "" {
    if body == "" {
      prefix + "/"
    } else {
      prefix + "/" + body
    }
  } else if rooted {
    "/" + body
  } else if body == "" {
    "."
  } else {
    body
  }
}

///|
fn join_segments(segments : Array[String], separator : String) -> String {
  let buf = StringBuilder()
  for i in 0..<segments.length() {
    if i > 0 {
      buf.write_string(separator)
    }
    buf.write_string(segments[i])
  }
  buf.to_string()
}

///|
fn join_path(dir : String, name : String) -> String {
  if dir == "" || dir == "." {
    normalize_path(name)
  } else if dir.has_suffix("/") {
    normalize_path(dir + name)
  } else {
    normalize_path(dir + "/" + name)
  }
}

///|
fn is_absolute_normalized(path : String) -> Bool {
  path.has_prefix("/") ||
  (
    path.length() >= 2 &&
    chars_of(path)[1] == ':' &&
    chars_of(path)[0].is_ascii_alphabetic()
  )
}

///|
fn absolute_path(path : String, cwd : String) -> String {
  let normalized = normalize_path(path)
  if is_absolute_normalized(normalized) {
    normalized
  } else {
    join_path(cwd, normalized)
  }
}

///|
/// Parent directory of a normalized path, or `None` at a filesystem root.
fn parent_dir(path : String) -> String? {
  let norm = normalize_path(path)
  if norm == "/" || norm == "." || norm == ".." {
    return None
  }
  let chars = chars_of(norm)
  if chars.length() == 2 && chars[1] == ':' {
    return None
  }
  if chars.length() == 3 && chars[1] == ':' && chars[2] == '/' {
    return None
  }
  let mut idx = -1
  for i in 0..<chars.length() {
    if chars[i] == '/' {
      idx = i
    }
  }
  if idx < 0 {
    return Some(".")
  }
  if idx == 0 {
    return Some("/")
  }
  let parent = norm[0:idx].to_owned()
  if parent.length() == 2 && chars_of(parent)[1] == ':' {
    return Some(parent + "/")
  }
  Some(parent)
}

///|
fn path_parts(path : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for c in path {
    if c == '/' {
      let part = buf.to_string()
      buf.reset()
      if part != "" && part != "." {
        out.push(part)
      }
    } else {
      buf.write_char(c)
    }
  }
  let tail = buf.to_string()
  if tail != "" && tail != "." {
    out.push(tail)
  }
  out
}

///|
fn path_prefix(path : String) -> (String, Bool) {
  if path.has_prefix("/") {
    ("", true)
  } else {
    let chars = chars_of(path)
    if chars.length() >= 2 && chars[1] == ':' {
      (path[0:2].to_owned(), true)
    } else {
      ("", false)
    }
  }
}

///|
/// Relative path from `base` to `target`, both already absolute and
/// normalized.  Paths on different drives fall back to the absolute target.
fn relative_to(base : String, target : String) -> String {
  let (base_prefix, base_rooted) = path_prefix(base)
  let (target_prefix, target_rooted) = path_prefix(target)
  if base_prefix != target_prefix || base_rooted != target_rooted {
    return target
  }
  let base_parts = path_parts(base)
  let target_parts = path_parts(target)
  let mut common = 0
  while common < base_parts.length() &&
        common < target_parts.length() &&
        base_parts[common] == target_parts[common] {
    common = common + 1
  }
  let out : Array[String] = []
  for _i in common..<base_parts.length() {
    out.push("..")
  }
  for i in common..<target_parts.length() {
    out.push(target_parts[i])
  }
  if out.length() == 0 {
    "."
  } else {
    join_segments(out, "/")
  }
}

///|
/// Config file names looked for in each directory, most specific first.
let config_file_names : Array[String] = [
  "yamlkit.yml", "yamlkit.yaml", ".yamlkit.yml", ".yamlkit.yaml",
]

///|
/// Find the nearest `yamlkit.yml` / `yamlkit.yaml` / dot-prefixed variant
/// walking from `start` up to the filesystem root.  `None` when no directory
/// on the way has one.
fn discover_config_from(start : String) -> String? {
  let mut dir = normalize_path(start)
  while true {
    for name in config_file_names {
      let candidate = join_path(dir, name)
      if @fs.path_exists(candidate) {
        return Some(candidate)
      }
    }
    match parent_dir(dir) {
      Some(parent) => if parent == dir { break } else { dir = parent }
      None => break
    }
  }
  None
}

///|
/// A tiny glob engine: `*` (not `/`), `**` (any characters), `**/` (any
/// directory prefix including none), `?`, and `[abc]` / `[a-z]` classes.
priv enum GlobToken {
  Lit(Char)
  AnyChar
  Star
  DeepStar
  DirStar
  Class(Array[(Char, Char)], Bool)
}

///|
fn glob_tokens(pattern : String) -> Array[GlobToken] {
  let chars = chars_of(pattern)
  let tokens : Array[GlobToken] = []
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '*' {
      if i + 1 < chars.length() && chars[i + 1] == '*' {
        let mut j = i + 2
        while j < chars.length() && chars[j] == '*' {
          j = j + 1
        }
        if j < chars.length() && chars[j] == '/' {
          tokens.push(DirStar)
          i = j + 1
        } else {
          tokens.push(DeepStar)
          i = j
        }
      } else {
        tokens.push(Star)
        i = i + 1
      }
    } else if c == '?' {
      tokens.push(AnyChar)
      i = i + 1
    } else if c == '[' {
      let mut j = i + 1
      let mut negated = false
      if j < chars.length() && (chars[j] == '!' || chars[j] == '^') {
        negated = true
        j = j + 1
      }
      let ranges : Array[(Char, Char)] = []
      if j < chars.length() && chars[j] == ']' {
        ranges.push((']', ']'))
        j = j + 1
      }
      while j < chars.length() && chars[j] != ']' {
        if j + 2 < chars.length() && chars[j + 1] == '-' && chars[j + 2] != ']' {
          ranges.push((chars[j], chars[j + 2]))
          j = j + 3
        } else {
          ranges.push((chars[j], chars[j]))
          j = j + 1
        }
      }
      if j < chars.length() && chars[j] == ']' {
        tokens.push(Class(ranges, negated))
        i = j + 1
      } else {
        tokens.push(Lit('['))
        i = i + 1
      }
    } else {
      tokens.push(Lit(c))
      i = i + 1
    }
  }
  tokens
}

///|
fn glob_char_in_class(
  c : Char,
  ranges : Array[(Char, Char)],
  negated : Bool,
) -> Bool {
  let mut hit = false
  for range in ranges {
    if c >= range.0 && c <= range.1 {
      hit = true
      break
    }
  }
  if negated {
    !hit
  } else {
    hit
  }
}

///|
fn glob_match(pattern : String, text : String) -> Bool {
  let tokens = glob_tokens(pattern)
  let chars = chars_of(text)
  let n = chars.length()
  let mut dp : Array[Bool] = []
  for _i in 0..<=n {
    dp.push(false)
  }
  dp[0] = true
  for token in tokens {
    let next : Array[Bool] = []
    for _i in 0..<=n {
      next.push(false)
    }
    match token {
      Lit(expected) =>
        for t in 1..<=n {
          next[t] = dp[t - 1] && chars[t - 1] == expected
        }
      AnyChar =>
        for t in 1..<=n {
          next[t] = dp[t - 1] && chars[t - 1] != '/'
        }
      Star => {
        next[0] = dp[0]
        for t in 1..<=n {
          next[t] = dp[t] || (chars[t - 1] != '/' && next[t - 1])
        }
      }
      DeepStar => {
        next[0] = dp[0]
        for t in 1..<=n {
          next[t] = dp[t] || next[t - 1]
        }
      }
      DirStar => {
        // `**/` matches zero or more characters ending in `/`: either empty
        // (when the prefix before it already matched) or any prefix through a
        // slash after a matched prefix.
        let mut reachable = false
        for t in 0..<=n {
          let through_slash = t > 0 && chars[t - 1] == '/' && reachable
          next[t] = dp[t] || through_slash
          if dp[t] {
            reachable = true
          }
        }
      }
      Class(ranges, negated) =>
        for t in 1..<=n {
          next[t] = dp[t - 1] &&
            chars[t - 1] != '/' &&
            glob_char_in_class(chars[t - 1], ranges, negated)
        }
    }
    dp = next
  }
  dp[n]
}

///|
/// Split a normalized relative path on `/`.
fn relative_segments(path : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for c in path {
    if c == '/' {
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
/// Match one ignore pattern against a path relative to the pattern's base
/// directory.  `Some(true)` ignores, `Some(false)` un-ignores (`!pattern`),
/// and `None` means the pattern did not match.
///
/// Rules follow the useful core of `.gitignore` / yamllint:
/// - a pattern without `/` matches any path segment (a file or directory name);
/// - a trailing `/` matches only directories, so the whole subtree is ignored;
/// - a leading `/` or any inner `/` anchors the pattern at the base directory;
/// - `!pattern` re-includes a previously ignored path (last match wins).
fn ignore_pattern_outcome(pattern : String, rel_path : String) -> Bool? {
  let mut pat = pattern.trim().to_owned()
  if pat.length() == 0 {
    return None
  }
  let mut negated = false
  if pat.has_prefix("!") {
    negated = true
    pat = pat[1:].to_owned()
  }
  let mut anchored = false
  if pat.has_prefix("/") {
    anchored = true
    pat = pat[1:].to_owned()
  }
  let mut dir_only = false
  if pat.has_suffix("/") {
    dir_only = true
    pat = pat[0:pat.length() - 1].to_owned()
  }
  if pat.length() == 0 {
    return None
  }
  let has_slash = pat.contains("/")
  let mut matched = false
  if !anchored && !has_slash {
    let segments = relative_segments(rel_path)
    if dir_only {
      // The last segment is the file itself; a `name/` pattern only matches
      // a directory component above it.
      let mut i = 0
      while i + 1 < segments.length() && !matched {
        if glob_match(pat, segments[i]) {
          matched = true
        }
        i = i + 1
      }
    } else {
      for segment in segments {
        if glob_match(pat, segment) {
          matched = true
          break
        }
      }
    }
  } else {
    let effective = if dir_only { pat + "/**" } else { pat }
    matched = glob_match(effective, rel_path)
  }
  if matched {
    Some(!negated)
  } else {
    None
  }
}

///|
fn apply_ignore_patterns(
  initial : Bool,
  rel_path : String,
  patterns : Array[String],
) -> Bool {
  let mut ignored = initial
  for pattern in patterns {
    match ignore_pattern_outcome(pattern, rel_path) {
      Some(decision) => ignored = decision
      None => ()
    }
  }
  ignored
}

///|
fn is_ignored(rel_path : String, patterns : Array[String]) -> Bool {
  apply_ignore_patterns(false, rel_path, patterns)
}
