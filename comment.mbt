// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// `moonyaml` keeps a comment that opens the stream and a comment at the end
/// of a value's line, but a comment on its own line *inside* a document is
/// parsed away.  For a formatter that is not good enough, so this file reads
/// the source once more, works out which node each standalone comment sits
/// above (from indentation and key path), and attaches it to that node's
/// `before` list before anything is rewritten.
///
/// Limits, stated plainly:
///
/// - a `#` inside a block scalar is data, not a comment, and is skipped;
/// - comments inside a multi-line flow collection are collected by
///   `scan_flow_line` and attached to the enclosing key/collection (the parser
///   drops them); their exact position inside a one-line flow is not kept;
/// - a comment after the last node of a stream is left to `format_source`,
///   which appends it for `fmt`.

///|
/// A line with only whitespace or nothing left.
fn tag_skip_spaces(chars : Array[Char], start : Int32) -> Int32 {
  let mut p = start
  while p < chars.length() && (chars[p] == ' ' || chars[p] == '\t') {
    p = p + 1
  }
  p
}

///|
/// Validate the part of a block-scalar header after the `|` / `>` indicator.
fn header_suffix_increment(chars : Array[Char], indicator : Int32) -> Int32? {
  let mut increment = 0
  let mut j = indicator + 1
  while j < chars.length() {
    let c = chars[j]
    if c == '#' {
      break
    } else if c == '+' || c == '-' {
      ()
    } else if c >= '0' && c <= '9' {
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
/// Skip node properties (`&anchor`, `!tag`, `!<verbatim>`) at the start of a
/// value, returning the index of the value token.
fn skip_node_properties(chars : Array[Char], start : Int32) -> Int32 {
  let mut p = start
  while true {
    p = tag_skip_spaces(chars, p)
    if p >= chars.length() {
      return p
    }
    let c = chars[p]
    if c == '&' || c == '!' {
      p = p + 1
      while p < chars.length() && chars[p] != ' ' && chars[p] != '\t' {
        p = p + 1
      }
    } else {
      return p
    }
  }
  p
}

///|
fn block_header_after_value(chars : Array[Char], start : Int32) -> Int32? {
  let p = skip_node_properties(chars, start)
  if p < chars.length() && (chars[p] == '|' || chars[p] == '>') {
    header_suffix_increment(chars, p)
  } else {
    None
  }
}

///|
/// Find the mapping separator `:` outside quotes/comments on one line.
fn find_mapping_colon(chars : Array[Char], start : Int32) -> Int32? {
  let mut i = start
  let mut quote = '\u{0}'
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
    if (c == '"' || c == '\'') &&
      (i == start || chars[i - 1] == ' ' || chars[i - 1] == '\t') {
      quote = c
      i = i + 1
      continue
    }
    if c == '#' && (i == start || chars[i - 1] == ' ' || chars[i - 1] == '\t') {
      return None
    }
    if c == ':' &&
      (i + 1 >= chars.length() || chars[i + 1] == ' ' || chars[i + 1] == '\t') {
      return Some(i)
    }
    i = i + 1
  }
  None
}

///|
/// Classify one value node that may itself be a one-line mapping entry
/// (`key: |`) or a direct block scalar (`|`, `- |`).
fn block_header_after_node(chars : Array[Char], start : Int32) -> Int32? {
  let p = tag_skip_spaces(chars, start)
  if p >= chars.length() {
    return None
  }
  if chars[p] == '-' || chars[p] == '?' {
    let next_ok = p + 1 >= chars.length() ||
      chars[p + 1] == ' ' ||
      chars[p + 1] == '\t'
    if next_ok {
      return block_header_after_node(chars, p + 1)
    }
  }
  let value_start = skip_node_properties(chars, p)
  if value_start < chars.length() &&
    (chars[value_start] == '|' || chars[value_start] == '>') {
    return header_suffix_increment(chars, value_start)
  }
  if value_start < chars.length() &&
    (
      chars[value_start] == '[' ||
      chars[value_start] == '{' ||
      chars[value_start] == '"' ||
      chars[value_start] == '\''
    ) {
    return None
  }
  match find_mapping_colon(chars, value_start) {
    Some(colon) => block_header_after_value(chars, colon + 1)
    None => None
  }
}

///|
/// Strict line-level block scalar header detection: `|` / `>` must start a
/// value (after a mapping colon, a `-`/`?` indicator, node properties, or a
/// `---` document marker), so a plain scalar ending in `|` is not a header.
fn block_header_line(line : StringView) -> Int32? {
  let chars = chars_of(line)
  let start = tag_skip_spaces(chars, 0)
  if start >= chars.length() || chars[start] == '#' {
    return None
  }
  if chars[start] == '%' {
    return None
  }
  if start + 3 <= chars.length() &&
    chars[start] == '-' &&
    chars[start + 1] == '-' &&
    chars[start + 2] == '-' {
    let after = start + 3
    if after >= chars.length() || chars[after] == ' ' || chars[after] == '\t' {
      return block_header_after_node(chars, after)
    }
  }
  if start + 3 <= chars.length() &&
    chars[start] == '.' &&
    chars[start + 1] == '.' &&
    chars[start + 2] == '.' {
    return None
  }
  block_header_after_node(chars, start)
}

///|
/// Lines that belong to a `|` or `>` scalar, scanned lexically.  This does not
/// call the community parser, so it is safe on inputs (such as verbatim tags)
/// that trip that parser's event loop.
fn block_scalar_lines(source : String) -> Map[Int32, Unit] {
  let lines = split_lines(source)
  let out : Map[Int32, Unit] = Map([])
  let mut i = 0
  while i < lines.length() {
    match block_header_line(lines[i]) {
      Some(increment) => {
        let header_indent = line_indent(lines[i])
        let mut content_indent = -1
        if increment > 0 {
          content_indent = header_indent + increment
        } else {
          let mut j = i + 1
          while j < lines.length() {
            if lines[j].trim().length() > 0 {
              content_indent = line_indent(lines[j])
              break
            }
            j = j + 1
          }
        }
        if content_indent > header_indent {
          let mut k = i + 1
          while k < lines.length() {
            let line = lines[k]
            if line.trim().length() == 0 || line_indent(line) >= content_indent {
              out[k + 1] = ()
              k = k + 1
            } else {
              break
            }
          }
          i = k
          continue
        }
      }
      None => ()
    }
    i = i + 1
  }
  out
}

///|
/// Whether a character can precede a quoted scalar / tag token.
fn is_token_boundary(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '[' ||
  c == '{' ||
  c == ',' ||
  c == ':' ||
  c == '-' ||
  c == '?'
}

///|
/// Whether a line is just `?` followed by whitespace and a comment (the one
/// comment placement that makes `community/yaml` 0.0.10 loop forever).
fn is_bare_question_comment_line(chars : Array[Char]) -> Bool {
  let p = tag_skip_spaces(chars, 0)
  if p >= chars.length() || chars[p] != '?' {
    return false
  }
  let q = tag_skip_spaces(chars, p + 1)
  q > p + 1 && q < chars.length() && chars[q] == '#'
}

///|
/// Produce a parser-safe copy of a source for the `community/yaml` event
/// parser: non-empty verbatim tags `!<...>` become `!x` padded with spaces,
/// and a bare `? # comment` line has its comment blanked to spaces, keeping
/// every character position, line and node boundary intact.
/// `community/yaml` 0.0.10 loops and exhausts memory on `!<...>` and hangs on
/// comments after a bare `?` explicit-key indicator; other comments are left
/// alone so the parser still rejects invalid comment placements.  Quoted
/// scalars, block scalar content and trailing newlines are left untouched.
fn parser_safe_source(source : String, blocks : Map[Int32, Unit]) -> String {
  let lines = split_lines(source)
  let ended_with_newline = source.has_suffix("\n")
  let out = StringBuilder()
  let mut quote = '\u{0}'
  for line_index in 0..<lines.length() {
    let line = lines[line_index]
    let line_no = line_index + 1
    if blocks.contains(line_no) {
      out.write_string(line)
    } else {
      let chars = chars_of(line)
      let blank_comment = is_bare_question_comment_line(chars)
      let starts_in_quote = quote != '\u{0}'
      let leading = leading_spaces(line)
      let mut i = 0
      while i < chars.length() {
        let c = chars[i]
        if quote != '\u{0}' {
          // A tab in the indentation of a multi-line quoted scalar is scalar
          // separation, not YAML indentation (the strict parser rejects it).
          // Replace it with a space of the same width in the parser copy.
          if starts_in_quote && i < leading && c == '\t' {
            out.write_char(' ')
          } else {
            out.write_char(c)
          }
          if quote == '"' && c == '\\' && i + 1 < chars.length() {
            out.write_char(chars[i + 1])
            out.write_char(chars[i + 1])
            i = i + 2
            continue
          }
          if quote == '\'' &&
            c == '\'' &&
            i + 1 < chars.length() &&
            chars[i + 1] == '\'' {
            out.write_char('\'')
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
          if blank_comment {
            while i < chars.length() {
              out.write_char(' ')
              i = i + 1
            }
          } else {
            while i < chars.length() {
              out.write_char(chars[i])
              i = i + 1
            }
          }
          break
        }
        if (c == '"' || c == '\'') &&
          (i == 0 || is_token_boundary(chars[i - 1])) {
          quote = c
          out.write_char(c)
          i = i + 1
          continue
        }
        if c == '!' &&
          i + 1 < chars.length() &&
          chars[i + 1] == '<' &&
          (i == 0 || is_token_boundary(chars[i - 1])) {
          let mut j = i + 2
          while j < chars.length() &&
                chars[j] != '>' &&
                chars[j] != ' ' &&
                chars[j] != '\t' {
            j = j + 1
          }
          if j < chars.length() && chars[j] == '>' && j > i + 2 {
            out.write_char('!')
            out.write_char('x')
            let width = j - i + 1
            for _k in 2..<width {
              out.write_char(' ')
            }
            i = j + 1
            continue
          }
        }
        out.write_char(c)
        i = i + 1
      }
    }
    if line_index + 1 < lines.length() || ended_with_newline {
      out.write_char('\n')
    }
  }
  out.to_string()
}

///|
fn leading_spaces(line : StringView) -> Int32 {
  let chars = chars_of(line)
  let mut i = 0
  while i < chars.length() && (chars[i] == ' ' || chars[i] == '\t') {
    i = i + 1
  }
  i
}

///|
fn strip_leading(line : StringView) -> String {
  line[leading_spaces(line):].to_owned()
}

///|
fn unquote_key(text : String) -> String {
  let chars = chars_of(text)
  if chars.length() >= 2 {
    let first = chars[0]
    let last = chars[chars.length() - 1]
    if (first == '"' && last == '"') || (first == '\'' && last == '\'') {
      return text[1:text.length() - 1].to_owned()
    }
  }
  text
}

///|
/// Build a string from a run of code points.  `String` slicing is in UTF-16
/// units, so a code-point index cannot be used directly.
fn chars_slice(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  let limit = if end > chars.length() { chars.length() } else { end }
  let mut i = if start < 0 { 0 } else { start }
  while i < limit {
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
/// Split `key: rest`, ignoring a colon inside a quoted key.  `None` when the
/// line is not a mapping entry.
fn split_mapping(line : StringView) -> (String, String)? {
  let text = strip_leading(line)
  let chars = chars_of(text)
  let mut i = 0
  let mut flow_depth = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '"' || c == '\'' {
      let quote = c
      i = i + 1
      while i < chars.length() {
        if chars[i] == '\\' && quote == '"' {
          i = i + 2
          continue
        }
        if chars[i] == quote {
          break
        }
        i = i + 1
      }
      i = i + 1
      continue
    }
    if c == '[' || c == '{' {
      flow_depth = flow_depth + 1
    } else if (c == ']' || c == '}') && flow_depth > 0 {
      flow_depth = flow_depth - 1
    }
    if flow_depth == 0 &&
      c == ':' &&
      (i + 1 >= chars.length() || chars[i + 1] == ' ' || chars[i + 1] == '\t') {
      let key = unquote_key(chars_slice(chars, 0, i).trim().to_owned())
      let rest = if i + 1 >= chars.length() {
        ""
      } else {
        chars_slice(chars, i + 1, chars.length()).trim().to_owned()
      }
      return Some((key, rest))
    }
    i = i + 1
  }
  None
}

///|
/// One level of the block structure the scan is inside.
priv struct CommentFrame {
  indent : Int32
  path : Array[Segment]
  mut kind : Int32
  mut next_index : Int32
}

///|
fn CommentFrame::new(
  indent : Int32,
  path : Array[Segment],
  kind : Int32,
) -> CommentFrame {
  { indent, path, kind, next_index: 0, }
}

///|
fn push_segment(path : Array[Segment], segment : Segment) -> Array[Segment] {
  let out : Array[Segment] = []
  for item in path {
    out.push(item)
  }
  out.push(segment)
  out
}

///|
/// A node with a comment block in front of it.
fn with_before(node : @yaml.Node, before : Array[String]) -> @yaml.Node {
  {
    kind: node.kind,
    text: node.text,
    style: node.style,
    flow: node.flow,
    anchor: node.anchor,
    tag: node.tag,
    before,
    after: node.after,
    explicit: node.explicit,
    closed: node.closed,
  }
}

///|
fn append_lines(first : Array[String], second : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for line in first {
    out.push(line)
  }
  for line in second {
    out.push(line)
  }
  out
}

///|
/// Comments the parser did not already keep.  `moonyaml` retains some — the
/// block that opens a document, and a comment that follows an earlier key —
/// and attaching those twice would print them twice.
fn only_new(
  existing : Array[String],
  comments : Array[String],
) -> Array[String] {
  let out : Array[String] = []
  for comment in comments {
    if !existing.contains(comment) {
      out.push(comment)
    }
  }
  out
}

///|
/// A trie of comment attachment paths.  Older code attached one comment at a
/// time by walking the whole document for each entry, which is quadratic on a
/// file with thousands of commented keys; collecting them into a trie lets
/// one document walk apply all of them.
priv struct CommentTrie {
  mut comments : Array[String]
  keys : Map[String, CommentTrie]
  indices : Map[Int32, CommentTrie]
}

///|
fn CommentTrie::new() -> CommentTrie {
  { comments: [], keys: Map([]), indices: Map([]), }
}

///|
fn comment_trie_insert(
  root : CommentTrie,
  segments : Array[Segment],
  comments : Array[String],
) -> Unit {
  let mut current = root
  for segment in segments {
    match segment {
      Key(name) =>
        match current.keys.get(name) {
          Some(child) => current = child
          None => {
            let child = CommentTrie::new()
            current.keys[name] = child
            current = child
          }
        }
      Index(index) =>
        match current.indices.get(index) {
          Some(child) => current = child
          None => {
            let child = CommentTrie::new()
            current.indices[index] = child
            current = child
          }
        }
      Wildcard => ()
    }
  }
  current.comments = append_lines(current.comments, comments)
}

///|
fn comment_trie_apply(node : @yaml.Node, trie : CommentTrie) -> @yaml.Node {
  let base = if trie.comments.length() > 0 {
    with_before(
      node,
      append_lines(node.before, only_new(node.before, trie.comments)),
    )
  } else {
    node
  }
  if trie.keys.length() == 0 && trie.indices.length() == 0 {
    return base
  }
  match base.kind {
    @yaml.Kind::Mapping(pairs) => {
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      // A path addresses a key name.  With duplicate keys every pair shares
      // that path; apply the comments to the first occurrence only, or the
      // same comment would be copied onto every duplicate and grow on each
      // format.
      let applied : Map[String, Unit] = Map([])
      // Comments the parser already kept on any duplicate pair; a comment in
      // the trie for this key is added to the first pair only when no pair
      // already carries it.
      let existing : Map[String, Array[String]] = Map([])
      for pair in pairs {
        let name = key_text(pair.0)
        let collected = match existing.get(name) {
          Some(comments) => comments
          None => []
        }
        existing[name] = append_lines(collected, pair.0.before)
      }
      for pair in pairs {
        let (key, value) = pair
        let name = key_text(key)
        let child = if applied.contains(name) {
          None
        } else {
          applied[name] = ()
          trie.keys.get(name)
        }
        match child {
          Some(child) => {
            let already = match existing.get(name) {
              Some(comments) => comments
              None => []
            }
            let fresh = only_new(already, child.comments)
            let new_key = if fresh.length() > 0 {
              with_before(key, append_lines(key.before, fresh))
            } else {
              key
            }
            let new_value = if child.keys.length() > 0 ||
              child.indices.length() > 0 {
              comment_trie_apply(value, child)
            } else {
              value
            }
            out.push((new_key, new_value))
          }
          None => out.push(pair)
        }
      }
      with_kind(base, @yaml.Kind::Mapping(out))
    }
    @yaml.Kind::Sequence(items) => {
      let out : Array[@yaml.Node] = []
      for i in 0..<items.length() {
        match trie.indices.get(i) {
          Some(child) => {
            let with_comments = if child.comments.length() > 0 {
              with_before(
                items[i],
                append_lines(
                  items[i].before,
                  only_new(items[i].before, child.comments),
                ),
              )
            } else {
              items[i]
            }
            let updated = if child.keys.length() > 0 ||
              child.indices.length() > 0 {
              comment_trie_apply(with_comments, child)
            } else {
              with_comments
            }
            out.push(updated)
          }
          None => out.push(items[i])
        }
      }
      with_kind(base, @yaml.Kind::Sequence(out))
    }
    _ => base
  }
}

///|
/// `# text` → `text`; the writer adds the marker and one space back.
fn strip_hash(trimmed : StringView) -> String {
  let rest = trimmed[1:].to_owned()
  if rest.has_prefix(" ") {
    rest[1:].to_owned()
  } else {
    rest
  }
}

///|
/// Scan one physical line inside a flow collection: update the bracket depth
/// and quote state, and collect comments (standalone or after a value) while
/// ignoring `#` inside quoted scalars.
fn scan_flow_line(
  text : String,
  depth_in : Int32,
  quote_in : Char,
) -> (Int32, Char, Array[String]) {
  let chars = chars_of(text)
  let mut depth = depth_in
  let mut quote = quote_in
  let comments : Array[String] = []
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
    if c == '"' || c == '\'' {
      quote = c
      i = i + 1
      continue
    }
    if c == '#' && (i == 0 || chars[i - 1] == ' ' || chars[i - 1] == '\t') {
      let comment = chars_slice(chars, i, chars.length()).trim()
      comments.push(strip_hash(comment))
      break
    }
    if c == '{' || c == '[' {
      depth = depth + 1
    } else if c == '}' || c == ']' {
      depth = depth - 1
    }
    i = i + 1
  }
  (depth, quote, comments)
}

///|
/// Track a quoted scalar that may span several physical lines outside a flow
/// collection.  Lines inside such a scalar are data, not indentation or
/// comments: a line starting with `#` in a multi-line quoted string must not
/// be mistaken for a standalone comment.
fn scan_block_quote(line : String, quote_in : Char) -> Char {
  let chars = chars_of(line)
  let mut quote = quote_in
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
    }
    i = i + 1
  }
  quote
}

///|
/// The inline comment on a block-scalar header (`key: | # note`), without
/// its `#`.  `moonyaml`'s reader does not consume a comment after the `|` /
/// `>` header, so the formatter would otherwise lose it.  Quotes and
/// verbatim tags are skipped so a `#` inside a key or URI is not mistaken
/// for the comment.
fn line_comment_start(line : StringView) -> Int32? {
  let chars = chars_of(line)
  let mut quote = '\u{0}'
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
    if c == '!' &&
      i + 1 < chars.length() &&
      chars[i + 1] == '<' &&
      (i == 0 || is_token_boundary(chars[i - 1])) {
      let mut j = i + 2
      while j < chars.length() && chars[j] != '>' {
        j = j + 1
      }
      i = if j < chars.length() { j + 1 } else { j }
      continue
    }
    if (c == '"' || c == '\'') && (i == 0 || is_token_boundary(chars[i - 1])) {
      quote = c
      i = i + 1
      continue
    }
    if c == '#' && (i == 0 || chars[i - 1] == ' ' || chars[i - 1] == '\t') {
      return Some(i)
    }
    i = i + 1
  }
  None
}

///|
fn block_header_comment(line : StringView) -> String? {
  let chars = chars_of(line)
  match line_comment_start(line) {
    Some(pos) => {
      let text = chars_slice(chars, pos, chars.length()).trim().to_owned()
      Some(strip_hash(text))
    }
    None => None
  }
}

///|
/// Split `line` at its inline comment, returning the code before it and the
/// comment text without its `#` and one leading space.
fn split_line_comment(line : StringView) -> (String, String?) {
  let chars = chars_of(line)
  match line_comment_start(line) {
    Some(pos) => {
      let clean = chars_slice(chars, 0, pos)
      let note_text = chars_slice(chars, pos, chars.length()).trim().to_owned()
      (clean, Some(strip_hash(note_text)))
    }
    None => (line.to_owned(), None)
  }
}

///|
/// Whether a value slot contains nothing but node properties (`&anchor`,
/// `!tag`) after spaces, i.e. the following indented block is the value.
fn value_is_empty_or_props(text : StringView) -> Bool {
  let chars = chars_of(text)
  skip_node_properties(chars, 0) >= chars.length()
}

///|
/// Attach every standalone comment in `source` to the node it sits above.
pub fn attach_comments(
  source : String,
  documents : Array[@yaml.Node],
) -> Array[@yaml.Node] {
  if documents.length() == 0 {
    return documents
  }
  let normalised = to_lf(source)
  let blocks = block_scalar_lines(normalised)
  let lines = split_lines(normalised)
  let attached : Array[Array[(Array[Segment], Array[String])]] = []
  let root_add : Array[Array[String]] = []
  for _ in 0..<documents.length() {
    attached.push([])
    root_add.push([])
  }
  let frames : Array[CommentFrame] = []
  let mut pending : Array[String] = []
  let mut pending_parent : Array[Segment]? = None
  let mut pending_indent = -1
  let mut doc = 0
  let mut document_started = false
  let mut doc_opened = false
  // `moonyaml` puts comments that follow a `---` and precede the first node
  // into the document's leading `before` block, exactly like comments before
  // the marker.  Only the ones before the marker are document headers; the
  // ones after it sit above the first key and must follow that key when keys
  // are sorted (and must not move above `---` on the next format).
  let mut after_marker = false
  let mut flow_active = false
  let mut flow_depth = 0
  let mut flow_quote = '\u{0}'
  let mut block_quote = '\u{0}'
  let mut flow_doc = 0
  let mut flow_path : Array[Segment] = []
  let mut flow_comments : Array[String] = []
  let mut i = 0
  while i < lines.length() {
    let line = lines[i]
    let line_no = i + 1
    let trimmed = line.trim()
    i = i + 1
    if flow_active {
      let (depth, quote, comments) = scan_flow_line(
        line, flow_depth, flow_quote,
      )
      flow_depth = depth
      flow_quote = quote
      for comment in comments {
        flow_comments.push(comment)
      }
      if flow_depth <= 0 {
        if flow_comments.length() > 0 {
          attached[flow_doc].push((flow_path, flow_comments))
        }
        flow_comments = []
        flow_path = []
        flow_quote = '\u{0}'
        flow_active = false
      }
      continue
    }
    if block_quote != '\u{0}' {
      // Inside a multi-line quoted scalar: indentation, `#` and `---` are data.
      block_quote = scan_block_quote(line, block_quote)
      continue
    }
    if trimmed.length() == 0 {
      continue
    }
    if trimmed.has_prefix("---") || trimmed == "..." {
      let is_start = trimmed.has_prefix("---")
      if document_started {
        if is_start && pending.length() > 0 && doc + 1 < documents.length() {
          doc = doc + 1
          attached[doc].push(([], pending))
          pending = []
        } else if doc + 1 < documents.length() {
          doc = doc + 1
        }
        // `---` opens the next document; `...` ends one and the following
        // document is not opened until a marker/content appears.
        doc_opened = is_start
      } else if is_start && doc_opened {
        // Another `---` while the current document has no content: close an
        // empty document and open the next one at this marker.
        if pending.length() > 0 {
          root_add[doc] = append_lines(root_add[doc], pending)
          pending = []
        }
        if doc + 1 < documents.length() {
          doc = doc + 1
        }
        doc_opened = true
      } else if is_start {
        // First `---` of this document; comments before it are its header.
        if pending.length() > 0 {
          root_add[doc] = append_lines(root_add[doc], pending)
          pending = []
        }
        doc_opened = true
      } else {
        // `...` while no content has been seen closes an empty document.
        if pending.length() > 0 {
          root_add[doc] = append_lines(root_add[doc], pending)
          pending = []
        }
        if doc + 1 < documents.length() {
          doc = doc + 1
        }
        doc_opened = false
      }
      match block_header_comment(line) {
        Some(note) =>
          if is_start {
            // A comment after `---` belongs to this document: for an empty
            // document it is flushed to root_add at the next marker, and for
            // a non-empty one it attaches to the first node below.
            pending.push(note)
          } else {
            root_add[doc] = append_lines(root_add[doc], [note])
          }
        None => ()
      }
      after_marker = is_start
      frames.clear()
      pending_parent = None
      pending_indent = -1
      document_started = false
      continue
    }
    if trimmed.has_prefix("%") {
      continue
    }
    if blocks.contains(line_no) {
      // Content of a block scalar: `#` there is data.
      continue
    }
    if trimmed.has_prefix("#") {
      pending.push(strip_hash(trimmed))
      continue
    }
    // A comment block before the first content of a document without a `---`
    // (or before its marker) is that document's header.  Comments after `---`
    // sit above the first node and are attached to it below.  The upstream
    // parser's own `before` list is ignored because it copies empty-document
    // comments into every neighbouring document; this scan owns the headers.
    if pending.length() > 0 && !after_marker && !document_started {
      root_add[doc] = append_lines(root_add[doc], pending)
      pending = []
    }
    document_started = true
    doc_opened = true
    let indent = leading_spaces(line)
    if pending_parent is Some(parent) && indent > pending_indent {
      let kind = if trimmed.has_prefix("-") { 2 } else { 1 }
      frames.push(CommentFrame::new(indent, parent, kind))
      pending_parent = None
    } else if indent <= pending_indent {
      pending_parent = None
    }
    while frames.length() > 0 && frames[frames.length() - 1].indent > indent {
      ignore(frames.pop())
    }
    if frames.length() == 0 {
      frames.push(CommentFrame::new(indent, [], 0))
    }
    if frames[frames.length() - 1].indent < indent {
      let path = frames[frames.length() - 1].path
      frames.push(CommentFrame::new(indent, path, 0))
    }
    let frame = frames[frames.length() - 1]
    if frame.kind == 0 {
      frame.kind = if trimmed.has_prefix("-") { 2 } else { 1 }
    }
    // Detect a multi-line flow collection opening on this line.  Comments
    // inside it are parsed away by `moonyaml`; collect them and attach them to
    // the collection's key/root so formatting cannot silently drop them.
    let (open_depth, open_quote, open_comments) = scan_flow_line(
      line, 0, '\u{0}',
    )
    if open_depth > 0 {
      let mut candidate = frame.path
      if trimmed.has_prefix("-") {
        let item_path = push_segment(frame.path, Index(frame.next_index))
        candidate = item_path
        let rest = strip_leading(trimmed[1:].to_owned()).trim()
        match split_mapping(rest) {
          Some((key, value)) =>
            if value.length() > 0 {
              candidate = push_segment(item_path, Key(key))
            }
          None => ()
        }
      } else {
        match split_mapping(line) {
          Some((key, value)) =>
            if value.length() > 0 {
              candidate = push_segment(frame.path, Key(key))
            }
          None => ()
        }
      }
      flow_active = true
      flow_depth = open_depth
      flow_quote = open_quote
      flow_doc = doc
      flow_path = candidate
      flow_comments = open_comments
    }
    if trimmed.has_prefix("-") {
      let index = frame.next_index
      frame.next_index = frame.next_index + 1
      let path = push_segment(frame.path, Index(index))
      if pending.length() > 0 {
        attached[doc].push((path, pending))
        pending = []
      }
      let (code_line, line_note) = split_line_comment(line)
      let code_trimmed = code_line.trim()
      let rest = strip_leading(code_trimmed[1:].to_owned()).trim()
      let rest_map = split_mapping(rest)
      match rest_map {
        Some((key, value)) =>
          if value.length() == 0 || value_is_empty_or_props(value) {
            pending_parent = Some(push_segment(path, Key(key)))
            pending_indent = indent
          } else {
            pending_parent = Some(path)
            pending_indent = indent
          }
        None => {
          // A bare `-` (or a scalar item) still opens an item; a more-indented
          // following line (the non-compact `-\n  key: value` form) belongs
          // under that item, so comments on its keys need the item path.
          pending_parent = Some(path)
          pending_indent = indent
        }
      }
      let header_line = block_header_line(line) is Some(_)
      if header_line || line_note is Some(_) {
        match line_note {
          Some(note) => {
            let comment_only = match rest_map {
              Some((_key, value)) =>
                value.length() == 0 || value_is_empty_or_props(value)
              None => rest.length() == 0 || value_is_empty_or_props(rest)
            }
            if header_line || comment_only {
              attached[doc].push((path, [note]))
            }
          }
          None => ()
        }
      }
    } else {
      let (code_line, line_note) = split_line_comment(line)
      match split_mapping(code_line) {
        Some((key, value)) => {
          let path = push_segment(frame.path, Key(key))
          if pending.length() > 0 {
            attached[doc].push((path, pending))
            pending = []
          }
          let header_line = block_header_line(line) is Some(_)
          let empty_or_props = value.length() == 0 ||
            value_is_empty_or_props(value)
          if header_line || empty_or_props {
            match line_note {
              Some(note) => attached[doc].push((path, [note]))
              None => ()
            }
          }
          if empty_or_props {
            pending_parent = Some(path)
            pending_indent = indent
          }
        }
        None => {
          if pending.length() > 0 {
            attached[doc].push((frame.path, pending))
            pending = []
          }
          if block_header_line(line) is Some(_) {
            match line_note {
              Some(note) => attached[doc].push((frame.path, [note]))
              None => ()
            }
          }
        }
      }
    }
    if flow_active {
      // Lines inside the flow collection are handled by scan_flow_line; do
      // not let the opener's non-empty value seed a bogus child frame.
      pending_parent = None
      pending_indent = -1
      block_quote = '\u{0}'
    } else {
      block_quote = scan_block_quote(line, '\u{0}')
    }
  }
  let out : Array[@yaml.Node] = []
  for n in 0..<documents.length() {
    let trie = CommentTrie::new()
    for entry in attached[n] {
      let (segments, comments) = entry
      comment_trie_insert(trie, segments, comments)
    }
    let root = with_before(documents[n], root_add[n])
    out.push(comment_trie_apply(root, trie))
  }
  out
}
