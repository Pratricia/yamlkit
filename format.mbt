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
/// Normalise one document.  The tree is rewritten — containers to block or
/// flow, keys sorted, strings quoted the way the profile asks — and then
/// written back by the YAML library, which keeps every comment, anchor and tag
/// it found.
pub fn format_node(node : @yaml.Node, style : @yaml.Style) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Mapping(pairs) => {
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        let (k, v) = pair
        // Keys are left alone: quoting a key changes nothing a reader cares
        // about, and sorting is what a key order is for.
        out.push((k, format_node(v, style)))
      }
      let ordered = if style.sort { sort_pairs(out) } else { out }
      rebuild(
        node,
        @yaml.Kind::Mapping(ordered),
        node.style,
        flow_of(node, style),
      )
    }
    @yaml.Kind::Sequence(items) => {
      let out : Array[@yaml.Node] = []
      for item in items {
        out.push(format_node(item, style))
      }
      rebuild(node, @yaml.Kind::Sequence(out), node.style, flow_of(node, style))
    }
    @yaml.Kind::Str(_) => {
      let quoted = match style.quotes {
        @yaml.Quotes::Minimal => node.style
        @yaml.Quotes::Single => @yaml.ScalarStyle::Single
        @yaml.Quotes::Double => @yaml.ScalarStyle::Double
      }
      rebuild(node, node.kind, quoted, node.flow)
    }
    _ => node
  }
}

///|
fn flow_of(node : @yaml.Node, style : @yaml.Style) -> Bool {
  match style.layout {
    @yaml.Layout::Block => false
    @yaml.Layout::Flow => true
    @yaml.Layout::Auto => node.flow
  }
}

///|
fn sort_pairs(
  pairs : Array[(@yaml.Node, @yaml.Node)],
) -> Array[(@yaml.Node, @yaml.Node)] {
  let out : Array[(@yaml.Node, @yaml.Node)] = []
  for pair in pairs {
    out.push(pair)
  }
  for i in 1..<out.length() {
    let item = out[i]
    let item_key = key_text(item.0)
    let mut j = i - 1
    while j >= 0 {
      let (k, _) = out[j]
      if key_text(k) <= item_key {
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
/// Full-line comments that sit at the very end of the stream.  The underlying
/// parser attaches comments to a node, but a comment after the last node has
/// nothing to attach to, so `yamlkit` keeps that block itself and writes it
/// back.
fn trailing_comments(source : String) -> Array[String] {
  let lines = split_lines(source)
  let collected : Array[String] = []
  let mut i = lines.length() - 1
  while i >= 0 {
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
  let documents = @yaml.parse_all(source)
  let parts : Array[String] = []
  for document in documents {
    parts.push(@yaml.emit(format_node(document, style), indent=style.indent))
  }
  let mut body = ""
  if parts.length() == 1 {
    body = parts[0]
  } else if parts.length() > 1 {
    let buf = StringBuilder()
    for i in 0..<parts.length() {
      if !parts[i].has_prefix("---") {
        buf.write_string("---\n")
      }
      buf.write_string(parts[i])
    }
    body = buf.to_string()
  }
  let trailing = trailing_comments(source)
  if trailing.length() == 0 {
    return body
  }
  let last = trailing[trailing.length() - 1].trim()
  if body.contains(last) {
    return body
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
  @yaml.Style::new(indent~, layout=layout_value, quotes=quotes_value, sort~)
}
