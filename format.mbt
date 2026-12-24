// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// A formatting profile.  It is the same shape as the writer's own `Style`,
/// re-exported so callers of `yamlkit` do not have to import the YAML library
/// just to say "two spaces and sorted keys".
pub fn default_style() -> @yaml.Style {
  @yaml.Style::new(indent=2, layout=@yaml.Layout::Auto)
}

///|
fn contains_break(text : String) -> Bool {
  for c in text {
    if c == '\n' || c == '\r' {
      return true
    }
  }
  false
}

///|
/// Whether a plain scalar needs quotes once it sits in a flow collection.
/// In flow context `,`, `[`, `]`, `{`, `}`, a trailing `:` and ` #` change the
/// parse; a plain scalar such as `a,b` that was fine in block context would be
/// two entries after the move to flow.
fn flow_plain_unsafe(text : String) -> Bool {
  let chars = chars_of(text)
  if chars.length() == 0 {
    return true
  }
  let first = chars[0]
  let last = chars[chars.length() - 1]
  if first == ' ' || first == '\t' || last == ' ' || last == '\t' {
    return true
  }
  match first {
    '-'
    | '?'
    | ':'
    | ','
    | '['
    | ']'
    | '{'
    | '}'
    | '#'
    | '&'
    | '*'
    | '!'
    | '|'
    | '>'
    | '\''
    | '"'
    | '%'
    | '@'
    | '`' => return true
    _ => ()
  }
  for i in 0..<chars.length() {
    match chars[i] {
      ',' | '[' | ']' | '{' | '}' | '#' => return true
      ':' =>
        if i + 1 >= chars.length() ||
          chars[i + 1] == ' ' ||
          chars[i + 1] == '\t' ||
          chars[i + 1] == ',' ||
          chars[i + 1] == '[' ||
          chars[i + 1] == ']' ||
          chars[i + 1] == '{' ||
          chars[i + 1] == '}' {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// A collection can be written on one line only when every child can too and
/// no nested comment would be dropped.  The emitter's inline writer returns
/// "needs lines" for block scalars, multi-line scalars and comments; forcing a
/// collection to flow in that case used to print `[]` and lose the contents.
fn flow_safe(node : @yaml.Node, is_root : Bool) -> Bool {
  let has_note = match node.after {
    Some(_) => true
    None => false
  }
  if !is_root && (node.before.length() > 0 || has_note) {
    return false
  }
  match node.kind {
    @yaml.Kind::Sequence(items) => {
      for item in items {
        if !flow_safe(item, false) {
          return false
        }
      }
      true
    }
    @yaml.Kind::Mapping(pairs) => {
      for pair in pairs {
        let (k, v) = pair
        if !flow_safe(k, false) || !flow_safe(v, false) {
          return false
        }
      }
      true
    }
    @yaml.Kind::Alias(_) => true
    _ =>
      match node.style {
        @yaml.ScalarStyle::Literal(_) | @yaml.ScalarStyle::Folded(_) => false
        _ => !contains_break(node.text)
      }
  }
}

///|
/// A plain key or scalar made safe for flow context: quote it only when the
/// move from block to flow would otherwise change how it parses.
fn flow_quoted_plain(node : @yaml.Node) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Str(_) =>
      match node.style {
        @yaml.ScalarStyle::Plain =>
          if flow_plain_unsafe(node.text) {
            rebuild(node, node.kind, @yaml.ScalarStyle::Double, node.flow)
          } else {
            node
          }
        _ => node
      }
    _ => node
  }
}

///|
fn requested_flow(
  node : @yaml.Node,
  style : @yaml.Style,
  in_flow : Bool,
) -> Bool {
  if in_flow {
    true
  } else {
    match style.layout {
      @yaml.Layout::Block => false
      @yaml.Layout::Flow => true
      @yaml.Layout::Auto => node.flow
    }
  }
}

///|
/// Internal marker used to make the upstream emitter put a block collection
/// under `-` on the next line when the indent step is not 2.  It is stripped
/// from the emitted text before anyone sees it.
let compact_break_tag : String = "!__yamlkit_compact_break_9f3c__"

///|
fn node_with_tag(node : @yaml.Node, tag : String) -> @yaml.Node {
  {
    kind: node.kind,
    text: node.text,
    style: node.style,
    flow: node.flow,
    anchor: node.anchor,
    tag: Some(tag),
    before: node.before,
    after: node.after,
    explicit: node.explicit,
    closed: node.closed,
  }
}

///|
/// Whether the first emitted child of a block collection carries leading
/// comments.  Inline `- key: value` cannot represent those comments: the
/// emitter writes the comment after `- ` and puts the key on an unindented
/// next line, producing invalid YAML.  Such items need the dash on its own
/// line just like non-2 indentation does.
fn compact_break_needed(node : @yaml.Node) -> Bool {
  match node.kind {
    @yaml.Kind::Mapping(pairs) =>
      pairs.length() > 0 && pairs[0].0.before.length() > 0
    @yaml.Kind::Sequence(items) =>
      items.length() > 0 && items[0].before.length() > 0
    _ => false
  }
}

///|
fn has_compact_break_comments(node : @yaml.Node) -> Bool {
  match node.kind {
    @yaml.Kind::Mapping(pairs) => {
      for pair in pairs {
        if has_compact_break_comments(pair.1) {
          return true
        }
      }
      false
    }
    @yaml.Kind::Sequence(items) => {
      for item in items {
        let is_collection = match item.kind {
          @yaml.Kind::Mapping(_) | @yaml.Kind::Sequence(_) => true
          _ => false
        }
        if is_collection && !item.flow && compact_break_needed(item) {
          return true
        }
        if has_compact_break_comments(item) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
/// Upstream `moonyaml` emitter (0.2.2/0.2.4) writes a nested block mapping or
/// sequence under `-` inline and pads its continuation lines with the indent
/// step, which is only correct when that step is 2.  With `indent != 2` the
/// output can reparse to a different document.  Give each such collection a
/// harmless temporary tag so the emitter uses its non-compact branch (dash on
/// its own line), then strip the tag after emitting.  At indent 2 the same
/// non-compact branch is needed when the item's first key has a leading
/// comment.
fn mark_compact_sequence_items(
  node : @yaml.Node,
  force_all : Bool,
) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Mapping(pairs) => {
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        let (key, value) = pair
        out.push((key, mark_compact_sequence_items(value, force_all)))
      }
      rebuild(node, @yaml.Kind::Mapping(out), node.style, node.flow)
    }
    @yaml.Kind::Sequence(items) => {
      let out : Array[@yaml.Node] = []
      for item in items {
        let inner = mark_compact_sequence_items(item, force_all)
        let marked = match inner.kind {
          @yaml.Kind::Mapping(_) | @yaml.Kind::Sequence(_) =>
            if !inner.flow &&
              inner.tag is None &&
              inner.anchor is None &&
              (force_all || compact_break_needed(inner)) {
              node_with_tag(inner, compact_break_tag)
            } else {
              inner
            }
          _ => inner
        }
        out.push(marked)
      }
      rebuild(node, @yaml.Kind::Sequence(out), node.style, node.flow)
    }
    _ => node
  }
}

///|
/// A single-quoted scalar normalises line breaks other than LF (CR, NEL,
/// U+2028, U+2029), which would change the string.  Those strings fall back to
/// double quotes so `--quotes single` never trades data for style.
fn single_quote_unsafe(text : String) -> Bool {
  for c in text {
    if c == '\r' || c == '\u{85}' || c == '\u{2028}' || c == '\u{2029}' {
      return true
    }
  }
  false
}

///|
/// Normalise one document.  The tree is rewritten — containers to block or
/// flow, keys sorted, strings quoted the way the profile asks — and then
/// written back by the YAML library, which keeps every comment, anchor and tag
/// it found.
pub fn format_node(node : @yaml.Node, style : @yaml.Style) -> @yaml.Node {
  format_node_at(node, style, false, true)
}

///|
fn format_node_at(
  node : @yaml.Node,
  style : @yaml.Style,
  in_flow : Bool,
  is_root : Bool,
) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Mapping(pairs) => {
      let use_flow = requested_flow(node, style, in_flow) &&
        flow_safe(node, is_root)
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        let (k, v) = pair
        // Keys stay as written unless flow context requires a quote; sorting
        // is what a key order is for.
        let key = if use_flow { flow_quoted_plain(k) } else { k }
        out.push((key, format_node_at(v, style, use_flow, false)))
      }
      let ordered = if style.sort { sort_pairs(out) } else { out }
      rebuild(node, @yaml.Kind::Mapping(ordered), node.style, use_flow)
    }
    @yaml.Kind::Sequence(items) => {
      let use_flow = requested_flow(node, style, in_flow) &&
        flow_safe(node, is_root)
      let out : Array[@yaml.Node] = []
      for item in items {
        out.push(format_node_at(item, style, use_flow, false))
      }
      rebuild(node, @yaml.Kind::Sequence(out), node.style, use_flow)
    }
    @yaml.Kind::Str(_) => {
      let quoted = match style.quotes {
        @yaml.Quotes::Minimal =>
          match node.style {
            @yaml.ScalarStyle::Plain =>
              if in_flow && flow_plain_unsafe(node.text) {
                @yaml.ScalarStyle::Double
              } else {
                node.style
              }
            _ => node.style
          }
        @yaml.Quotes::Single =>
          if single_quote_unsafe(node.text) {
            @yaml.ScalarStyle::Double
          } else {
            @yaml.ScalarStyle::Single
          }
        @yaml.Quotes::Double => @yaml.ScalarStyle::Double
      }
      rebuild(node, node.kind, quoted, node.flow)
    }
    _ => node
  }
}

///|
/// Stable merge sort by key text.  Insertion sort was quadratic on large
/// mappings (a 20,000-key file spent minutes here); merge sort keeps equal
/// keys in source order and compares each pair O(log n) times.
fn merge_sort_pairs(
  items : Array[(@yaml.Node, @yaml.Node)],
) -> Array[(@yaml.Node, @yaml.Node)] {
  if items.length() <= 1 {
    return items
  }
  let mid = items.length() / 2
  let left : Array[(@yaml.Node, @yaml.Node)] = []
  for i in 0..<mid {
    left.push(items[i])
  }
  let right : Array[(@yaml.Node, @yaml.Node)] = []
  for i in mid..<items.length() {
    right.push(items[i])
  }
  let sorted_left = merge_sort_pairs(left)
  let sorted_right = merge_sort_pairs(right)
  let out : Array[(@yaml.Node, @yaml.Node)] = []
  let mut i = 0
  let mut j = 0
  while i < sorted_left.length() && j < sorted_right.length() {
    if text_leq(key_text(sorted_left[i].0), key_text(sorted_right[j].0)) {
      out.push(sorted_left[i])
      i = i + 1
    } else {
      out.push(sorted_right[j])
      j = j + 1
    }
  }
  while i < sorted_left.length() {
    out.push(sorted_left[i])
    i = i + 1
  }
  while j < sorted_right.length() {
    out.push(sorted_right[j])
    j = j + 1
  }
  out
}

///|
fn sort_pairs(
  pairs : Array[(@yaml.Node, @yaml.Node)],
) -> Array[(@yaml.Node, @yaml.Node)] {
  let out : Array[(@yaml.Node, @yaml.Node)] = []
  for pair in pairs {
    out.push(pair)
  }
  merge_sort_pairs(out)
}

///|
/// Full-line comments that sit at the very end of the stream.  The underlying
/// parser attaches comments to a node, but a comment after the last node has
/// nothing to attach to, so `yamlkit` keeps that block itself and writes it
/// back.
fn trailing_comments(source : String) -> Array[String] {
  let lines = split_lines(source)
  // A line starting with `#` inside a block scalar is content, not a comment
  // at the end of the stream.  Without this check it would be appended a
  // second time after the document.
  let block_lines = block_scalar_lines(to_lf(strip_bom(source)))
  let collected : Array[String] = []
  let mut i = lines.length() - 1
  while i >= 0 {
    if block_lines.contains(i + 1) {
      break
    }
    let trimmed = lines[i].trim()
    if trimmed.length() == 0 {
      i = i - 1
      continue
    }
    if trimmed.has_prefix("#") {
      collected.push(lines[i])
      i = i - 1
    } else {
      break
    }
  }
  let ordered : Array[String] = []
  for j in 0..<collected.length() {
    ordered.push(collected[collected.length() - 1 - j])
  }
  ordered
}

///|
fn ends_with_newline(text : String) -> Bool {
  let chars = chars_of(text)
  chars.length() > 0 && chars[chars.length() - 1] == '\n'
}

///|
/// Format a whole stream, keeping document boundaries.  Comments survive
/// because the rewrite only ever touches structure and quoting.
pub fn format_source(
  source : String,
  style : @yaml.Style,
) -> String raise @yaml.Refused {
  let documents = parse_documents(source)
  let formatted : Array[@yaml.Node] = []
  for document in documents {
    formatted.push(format_node(document, style))
  }
  let body = emit_stream(
    formatted,
    indent=style.indent,
    // A single document keeps the marker it came with (`lint --fix` is what
    // adds one); a stream gets a uniform `---` on every document.
    always_mark_first=documents.length() > 1,
  )
  let trailing = trailing_comments(source)
  if trailing.length() == 0 {
    return body
  }
  // A comment after the last node may already have been written by the
  // emitter.  Compare the lines at the end of `body`; substring matching would
  // mistake the same text inside a quoted scalar or block scalar for the
  // trailing comment and drop it.
  let body_lines = split_lines(body)
  if body_lines.length() >= trailing.length() {
    let offset = body_lines.length() - trailing.length()
    let mut same = true
    for i in 0..<trailing.length() {
      if body_lines[offset + i] != trailing[i] {
        same = false
      }
    }
    if same {
      return body
    }
  }
  let buf = StringBuilder()
  buf.write_string(body)
  if body.length() > 0 && !ends_with_newline(body) {
    buf.write_string("\n")
  }
  for line in trailing {
    buf.write_string(line)
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
/// Parse a formatting profile from command-line words.
pub fn style_from_options(
  indent : Int32,
  layout : String,
  quotes : String,
  sort : Bool,
) -> @yaml.Style {
  // Indentation of zero (or less) does not produce a block document: keys at
  // the same column become siblings, silently changing the value.  The CLI
  // rejects invalid flags, and the library falls back to two spaces so direct
  // callers cannot create that tree either.
  let safe_indent = if indent < 1 { 2 } else { indent }
  let layout_value = match layout {
    "block" => @yaml.Layout::Block
    "flow" => @yaml.Layout::Flow
    _ => @yaml.Layout::Auto
  }
  let quotes_value = match quotes {
    "single" => @yaml.Quotes::Single
    "double" => @yaml.Quotes::Double
    _ => @yaml.Quotes::Minimal
  }
  @yaml.Style::new(
    indent=safe_indent,
    layout=layout_value,
    quotes=quotes_value,
    sort~,
  )
}
