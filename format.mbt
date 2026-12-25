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
/// Whether any text that will be emitted from `node` contains `needle`.  The
/// internal compact-break tag is stripped from the emitted output by a plain
/// text replacement, so a document that already contains that text would lose
/// its own characters.  Pick a tag guaranteed to be absent from the document.
fn node_contains_text(node : @yaml.Node, needle : String) -> Bool {
  if node.text.contains(needle) {
    return true
  }
  for note in node.before {
    if note.contains(needle) {
      return true
    }
  }
  match node.after {
    Some(note) => if note.contains(needle) { return true }
    None => ()
  }
  match node.anchor {
    Some(name) => if name.contains(needle) { return true }
    None => ()
  }
  match node.tag {
    Some(tag) => if tag.contains(needle) { return true }
    None => ()
  }
  match node.kind {
    @yaml.Kind::Mapping(pairs) => {
      for pair in pairs {
        let (key, value) = pair
        if node_contains_text(key, needle) || node_contains_text(value, needle) {
          return true
        }
      }
      false
    }
    @yaml.Kind::Sequence(items) => {
      for item in items {
        if node_contains_text(item, needle) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn choose_compact_break_tag(node : @yaml.Node) -> String {
  let mut tag = compact_break_tag
  let mut suffix = 1
  while node_contains_text(node, tag) {
    tag = compact_break_tag + "_" + suffix.to_string()
    suffix = suffix + 1
  }
  tag
}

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
  tag : String,
) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Mapping(pairs) => {
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        let (key, value) = pair
        out.push((key, mark_compact_sequence_items(value, force_all, tag)))
      }
      rebuild(node, @yaml.Kind::Mapping(out), node.style, node.flow)
    }
    @yaml.Kind::Sequence(items) => {
      let out : Array[@yaml.Node] = []
      for item in items {
        let inner = mark_compact_sequence_items(item, force_all, tag)
        let marked = match inner.kind {
          @yaml.Kind::Mapping(_) | @yaml.Kind::Sequence(_) =>
            if !inner.flow &&
              inner.tag is None &&
              inner.anchor is None &&
              (force_all || compact_break_needed(inner)) {
              node_with_tag(inner, tag)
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
/// Characters that must be emitted as double-quoted escapes: YAML-forbidden
/// C0/DEL/C1 controls, CR, and the YAML 1.1 line-break characters NEL, LS and
/// PS (which read back as spaces or line breaks in other parsers if left raw).
fn scalar_needs_double(text : String) -> Bool {
  for c in text {
    let code = c.to_int()
    if code == 0x0D ||
      code == 0x7F ||
      (code < 0x20 && code != 0x09 && code != 0x0A) ||
      (code >= 0x80 && code <= 0x9F) ||
      code == 0x2028 ||
      code == 0x2029 {
      return true
    }
  }
  false
}

///|
fn force_double_if_unsafe(node : @yaml.Node) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Str(text) =>
      if scalar_needs_double(text) {
        rebuild(node, node.kind, @yaml.ScalarStyle::Double, node.flow)
      } else {
        node
      }
    _ => node
  }
}

///|
/// Placeholder characters for NEL/LS/PS during emission.  The upstream
/// emitter writes these raw and its line wrapper then treats them as breaks,
/// adding indentation spaces to the decoded value; a private-use placeholder
/// keeps them as ordinary characters until `escape_output_controls` turns
/// them into `\x85` / `\u2028` / `\u2029` inside the double quotes.
priv struct EscapePlaceholders {
  nel : Char
  ls : Char
  ps : Char
}

///|
fn collect_used_codes(node : @yaml.Node, used : Map[Int32, Unit]) -> Unit {
  fn add_text(text : String, used : Map[Int32, Unit]) {
    for c in text {
      used[c.to_int()] = ()
    }
  }
  add_text(node.text, used)
  for c in node.before {
    add_text(c, used)
  }
  match node.after {
    Some(c) => add_text(c, used)
    None => ()
  }
  match node.anchor {
    Some(a) => add_text(a, used)
    None => ()
  }
  match node.tag {
    Some(t) => add_text(t, used)
    None => ()
  }
  match node.kind {
    @yaml.Kind::Mapping(pairs) =>
      for pair in pairs {
        collect_used_codes(pair.0, used)
        collect_used_codes(pair.1, used)
      }
    @yaml.Kind::Sequence(items) =>
      for item in items {
        collect_used_codes(item, used)
      }
    _ => ()
  }
}

///|
fn choose_escape_placeholders(node : @yaml.Node) -> EscapePlaceholders {
  let used : Map[Int32, Unit] = Map([])
  collect_used_codes(node, used)
  let mut base = 0xE000
  while base <= 0xF8F0 &&
        (
          used.contains(base) ||
          used.contains(base + 1) ||
          used.contains(base + 2)
        ) {
    base = base + 3
  }
  {
    nel: base.unsafe_to_char(),
    ls: (base + 1).unsafe_to_char(),
    ps: (base + 2).unsafe_to_char(),
  }
}

///|
fn replace_escape_controls(text : String, ph : EscapePlaceholders) -> String {
  let out = StringBuilder()
  for c in text {
    if c == '\u{85}' {
      out.write_char(ph.nel)
    } else if c == '\u{2028}' {
      out.write_char(ph.ls)
    } else if c == '\u{2029}' {
      out.write_char(ph.ps)
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// Force every unsafe scalar (keys included) to double-quoted style before
/// emission; `escape_output_controls` then turns its raw characters into
/// `\xNN`/`\uNNNN` escapes inside the quotes.
fn force_double_unsafe_scalars(
  node : @yaml.Node,
  ph : EscapePlaceholders,
) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Str(text) =>
      if scalar_needs_double(text) {
        let replaced = replace_escape_controls(text, ph)
        {
          ..node,
          kind: @yaml.Kind::Str(replaced),
          text: replaced,
          style: @yaml.ScalarStyle::Double,
        }
      } else {
        node
      }
    @yaml.Kind::Mapping(pairs) => {
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        out.push(
          (
            force_double_unsafe_scalars(pair.0, ph),
            force_double_unsafe_scalars(pair.1, ph),
          ),
        )
      }
      rebuild(node, @yaml.Kind::Mapping(out), node.style, node.flow)
    }
    @yaml.Kind::Sequence(items) => {
      let out : Array[@yaml.Node] = []
      for item in items {
        out.push(force_double_unsafe_scalars(item, ph))
      }
      rebuild(node, @yaml.Kind::Sequence(out), node.style, node.flow)
    }
    _ => node
  }
}

///|
fn hex_digit_at(n : Int32) -> Char {
  let digits = "0123456789abcdef"
  digits[n % 16].unsafe_to_char()
}

///|
/// Escape raw characters that are forbidden or read back differently by
/// other YAML readers.  All scalar nodes carrying them were forced to double
/// quotes above, where `\xNN` / `\uNNNN` are valid escapes.
fn escape_output_controls(text : String, ph : EscapePlaceholders) -> String {
  let out = StringBuilder()
  for c in text {
    if c == ph.nel {
      out.write_string("\\x85")
    } else if c == ph.ls {
      out.write_string("\\u2028")
    } else if c == ph.ps {
      out.write_string("\\u2029")
    } else {
      let code = c.to_int()
      if code == 0x0D ||
        code == 0x7F ||
        (code < 0x20 && code != 0x09 && code != 0x0A) ||
        (code >= 0x80 && code <= 0x9F) ||
        code == 0x2028 ||
        code == 0x2029 {
        if code <= 0xFF {
          out.write_string("\\x")
          out.write_char(hex_digit_at(code / 16))
          out.write_char(hex_digit_at(code))
        } else {
          out.write_string("\\u")
          out.write_char(hex_digit_at(code / 4096))
          out.write_char(hex_digit_at(code / 256))
          out.write_char(hex_digit_at(code / 16))
          out.write_char(hex_digit_at(code))
        }
      } else {
        out.write_char(c)
      }
    }
  }
  out.to_string()
}

///|
fn collect_node_anchors(node : @yaml.Node, out : Map[String, Unit]) -> Unit {
  match node.anchor {
    Some(name) => out[name] = ()
    None => ()
  }
  match node.kind {
    @yaml.Kind::Mapping(pairs) =>
      for pair in pairs {
        collect_node_anchors(pair.0, out)
        collect_node_anchors(pair.1, out)
      }
    @yaml.Kind::Sequence(items) =>
      for item in items {
        collect_node_anchors(item, out)
      }
    _ => ()
  }
}

///|
fn collect_node_aliases(node : @yaml.Node, out : Array[String]) -> Unit {
  match node.kind {
    @yaml.Kind::Alias(name) => out.push(name)
    @yaml.Kind::Mapping(pairs) =>
      for pair in pairs {
        collect_node_aliases(pair.0, out)
        collect_node_aliases(pair.1, out)
      }
    @yaml.Kind::Sequence(items) =>
      for item in items {
        collect_node_aliases(item, out)
      }
    _ => ()
  }
}

///|
/// Sorting keys can move a key that contains an alias above the key that
/// defines the anchor (`nested: [*a]` before `seq: [&a 1]`), which is invalid
/// YAML and breaks other readers.  If the sorted order would put an alias
/// before an anchor defined in a sibling pair of the same mapping, keep the
/// original order for that mapping.
fn sort_breaks_alias_order(
  original : Array[(@yaml.Node, @yaml.Node)],
  sorted : Array[(@yaml.Node, @yaml.Node)],
) -> Bool {
  let defined : Map[String, Unit] = Map([])
  for pair in original {
    collect_node_anchors(pair.0, defined)
    collect_node_anchors(pair.1, defined)
  }
  if defined.to_array().length() == 0 {
    return false
  }
  let seen : Map[String, Unit] = Map([])
  for pair in sorted {
    let pair_anchors : Map[String, Unit] = Map([])
    collect_node_anchors(pair.0, pair_anchors)
    collect_node_anchors(pair.1, pair_anchors)
    let aliases : Array[String] = []
    collect_node_aliases(pair.0, aliases)
    collect_node_aliases(pair.1, aliases)
    for name in aliases {
      if defined.contains(name) &&
        !seen.contains(name) &&
        !pair_anchors.contains(name) {
        return true
      }
    }
    for entry in pair_anchors.to_array() {
      seen[entry.0] = ()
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
        // Keys stay as written unless flow context requires a quote or an
        // unsafe control character needs double-quote escapes; sorting is
        // what a key order is for.
        let key = if use_flow {
          force_double_if_unsafe(flow_quoted_plain(k))
        } else {
          force_double_if_unsafe(k)
        }
        out.push((key, format_node_at(v, style, use_flow, false)))
      }
      let ordered = if style.sort { sort_pairs(out) } else { out }
      let ordered = if style.sort && sort_breaks_alias_order(out, ordered) {
        out
      } else {
        ordered
      }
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
    @yaml.Kind::Str(text) => {
      let quoted = if scalar_needs_double(text) {
        @yaml.ScalarStyle::Double
      } else {
        match style.quotes {
          @yaml.Quotes::Minimal =>
            match node.style {
              @yaml.ScalarStyle::Plain =>
                if in_flow && flow_plain_unsafe(text) {
                  @yaml.ScalarStyle::Double
                } else {
                  node.style
                }
              _ => node.style
            }
          @yaml.Quotes::Single => @yaml.ScalarStyle::Single
          @yaml.Quotes::Double => @yaml.ScalarStyle::Double
        }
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
/// Characters YAML 1.2 forbids in a stream: C0 controls other than tab, LF
/// and CR, DEL, and C1 controls other than NEL.  The upstream emitter escapes
/// C0 itself but can emit DEL/C1 raw; refusing such output is safer than
/// writing a file that strict readers reject.
fn has_forbidden_output_char(text : String) -> Bool {
  for c in text {
    let code = c.to_int()
    if (code < 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) ||
      code == 0x7F ||
      (code >= 0x80 && code <= 0x9F && code != 0x85) {
      return true
    }
  }
  false
}

///|
/// `moonyaml` writes every `before` comment as `# ` + its text, so a source
/// comment `#!...` (a shebang) comes out as `# !...`.  Restore those lines
/// from the source; `text` is the freshly emitted stream.  Matching is by the
/// comment text after `#` and ignores indentation, because sorting can move
/// the comment with its key.  Block-scalar content lines are never touched.
fn restore_shebang_lines(source : String, text : String) -> String {
  let src_lines = split_lines(to_lf(strip_bom(source)))
  let norms : Array[String] = []
  let rests : Array[String] = []
  for line in src_lines {
    let trimmed = line.trim()
    if trimmed.has_prefix("#!") {
      let rest = trimmed[1:].to_owned()
      norms.push("# " + rest)
      rests.push(rest)
    }
  }
  if norms.length() == 0 {
    return text
  }
  let out_blocks = block_scalar_lines(to_lf(strip_bom(text)))
  let out_lines = split_lines(text)
  let used : Array[Bool] = []
  for _ in norms {
    used.push(false)
  }
  let result : Array[String] = []
  for line_index in 0..<out_lines.length() {
    let line = out_lines[line_index]
    let trimmed = line.trim().to_owned()
    let mut replaced = false
    if !out_blocks.contains(line_index + 1) {
      for i in 0..<norms.length() {
        if !used[i] && norms[i] == trimmed {
          used[i] = true
          let chars = chars_of(line)
          let mut p = 0
          while p < chars.length() && (chars[p] == ' ' || chars[p] == '\t') {
            p = p + 1
          }
          let buf = StringBuilder()
          for k in 0..<p {
            buf.write_char(chars[k])
          }
          buf.write_char('#')
          buf.write_string(rests[i])
          result.push(buf.to_string())
          replaced = true
          break
        }
      }
    }
    if !replaced {
      result.push(line)
    }
  }
  let buf = StringBuilder()
  let ended = text.has_suffix("\n")
  for i in 0..<result.length() {
    buf.write_string(result[i])
    if i + 1 < result.length() || ended {
      buf.write_char('\n')
    }
  }
  buf.to_string()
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
  let mut result = body
  if trailing.length() > 0 {
    // A comment after the last node may already have been written by the
    // emitter.  Compare the lines at the end of `body`; substring matching
    // would mistake the same text inside a quoted scalar or block scalar for
    // the trailing comment and drop it.
    let body_lines = split_lines(body)
    let mut same = false
    if body_lines.length() >= trailing.length() {
      let offset = body_lines.length() - trailing.length()
      same = true
      for i in 0..<trailing.length() {
        if body_lines[offset + i] != trailing[i] {
          same = false
        }
      }
    }
    if !same {
      let buf = StringBuilder()
      buf.write_string(body)
      if body.length() > 0 && !ends_with_newline(body) {
        buf.write_string("\n")
      }
      for line in trailing {
        buf.write_string(line)
        buf.write_string("\n")
      }
      result = buf.to_string()
    }
  }
  let result = restore_shebang_lines(source, result)
  if has_forbidden_output_char(result) {
    raise @yaml.Refused::BadTag(
      { at: 0, line: 1, column: 1, },
      "forbidden control character in formatted output",
    )
  }
  result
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
