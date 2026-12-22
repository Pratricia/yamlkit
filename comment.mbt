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
priv struct BlockScan {
  starts : Array[Int32]
}

///|
impl @yamlc.MarkedEventReceiver for BlockScan with fn on_event(
  self,
  event,
  marker,
) {
  match event {
    @yamlc.Event::Scalar(value~, style~, ..) => {
      ignore(value)
      match style {
        @yamlc.TScalarStyle::Literal | @yamlc.TScalarStyle::Folded =>
          self.starts.push(marker.line.to_int())
        _ => ()
      }
    }
    _ => ()
  }
}

///|
/// Lines that belong to a `|` or `>` scalar.
fn block_scalar_lines(source : String) -> Map[Int32, Unit] {
  let scan : BlockScan = { starts: [], }
  let parser = @yamlc.Parser::Parser(source)
  parser.load(scan, true) catch {
    _ => ()
  }
  block_scalar_lines_from_starts(source, scan.starts)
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
    if c == ':' &&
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
fn all_present(existing : Array[String], comments : Array[String]) -> Bool {
  if comments.length() == 0 {
    return false
  }
  for comment in comments {
    if !existing.contains(comment) {
      return false
    }
  }
  true
}

///|
fn attach_at(
  node : @yaml.Node,
  segments : Array[Segment],
  at : Int32,
  comments : Array[String],
) -> @yaml.Node {
  if at >= segments.length() {
    return with_before(
      node,
      append_lines(node.before, only_new(node.before, comments)),
    )
  }
  match segments[at] {
    Key(name) =>
      match node.kind {
        @yaml.Kind::Mapping(pairs) => {
          let out : Array[(@yaml.Node, @yaml.Node)] = []
          for pair in pairs {
            let (k, v) = pair
            if key_text(k) == name {
              if at + 1 == segments.length() {
                let fresh = only_new(k.before, comments)
                if fresh.length() > 0 {
                  out.push((with_before(k, append_lines(k.before, fresh)), v))
                } else {
                  out.push(pair)
                }
              } else {
                out.push((k, attach_at(v, segments, at + 1, comments)))
              }
            } else {
              out.push(pair)
            }
          }
          with_kind(node, @yaml.Kind::Mapping(out))
        }
        _ => node
      }
    Index(index) =>
      match node.kind {
        @yaml.Kind::Sequence(items) => {
          let out : Array[@yaml.Node] = []
          for i in 0..<items.length() {
            if i == index {
              if at + 1 == segments.length() {
                let fresh = only_new(items[i].before, comments)
                if fresh.length() > 0 {
                  out.push(
                    with_before(items[i], append_lines(items[i].before, fresh)),
                  )
                } else {
                  out.push(items[i])
                }
              } else {
                out.push(attach_at(items[i], segments, at + 1, comments))
              }
            } else {
              out.push(items[i])
            }
          }
          with_kind(node, @yaml.Kind::Sequence(out))
        }
        _ => node
      }
    Wildcard => node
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
  for _ in 0..<documents.length() {
    attached.push([])
  }
  let frames : Array[CommentFrame] = []
  let mut pending : Array[String] = []
  let mut pending_parent : Array[Segment]? = None
  let mut pending_indent = -1
  let mut doc = 0
  let mut document_started = false
  let mut flow_active = false
  let mut flow_depth = 0
  let mut flow_quote = '\u{0}'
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
    if trimmed.length() == 0 {
      continue
    }
    if trimmed.has_prefix("---") || trimmed == "..." {
      if document_started {
        if pending.length() > 0 && doc + 1 < documents.length() {
          doc = doc + 1
          attached[doc].push(([], pending))
          pending = []
        } else if doc + 1 < documents.length() {
          doc = doc + 1
        }
      }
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
    // The parser already keeps the comment block that opens a document; adding
    // it again would print it twice.
    if pending.length() > 0 && all_present(documents[doc].before, pending) {
      pending = []
    }
    document_started = true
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
      let rest = strip_leading(trimmed[1:].to_owned()).trim()
      match split_mapping(rest) {
        Some((key, value)) =>
          if value.length() == 0 {
            pending_parent = Some(push_segment(path, Key(key)))
            pending_indent = indent
          } else {
            pending_parent = Some(path)
            pending_indent = indent
          }
        None => ()
      }
    } else {
      match split_mapping(line) {
        Some((key, value)) => {
          let path = push_segment(frame.path, Key(key))
          if pending.length() > 0 {
            attached[doc].push((path, pending))
            pending = []
          }
          if value.length() == 0 {
            pending_parent = Some(path)
            pending_indent = indent
          }
        }
        None =>
          if pending.length() > 0 {
            attached[doc].push((frame.path, pending))
            pending = []
          }
      }
    }
    if flow_active {
      // Lines inside the flow collection are handled by scan_flow_line; do
      // not let the opener's non-empty value seed a bogus child frame.
      pending_parent = None
      pending_indent = -1
    }
  }
  let out : Array[@yaml.Node] = []
  for n in 0..<documents.length() {
    let mut document = documents[n]
    for entry in attached[n] {
      let (segments, comments) = entry
      document = attach_at(document, segments, 0, comments)
    }
    out.push(document)
  }
  out
}
