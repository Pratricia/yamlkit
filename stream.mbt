// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Drop a UTF-8 BOM if the file starts with one.  Editors on Windows add it
/// routinely; YAML does not define it as content, and the parser would reject
/// the first line otherwise.
pub fn strip_bom(source : String) -> String {
  if source.has_prefix("\u{FEFF}") {
    source[1:].to_owned()
  } else {
    source
  }
}

///|
/// Parse a stream and put its standalone comments back on the nodes they sit
/// above, so format and edit write them out again.
pub fn parse_documents(
  source : String,
) -> Array[@yaml.Node] raise @yaml.Refused {
  let text = strip_bom(source)
  let documents = @yaml.parse_all(text)
  attach_comments(text, documents)
}

///|
/// Every document in a stream, in order.  A file with one document is still a
/// one-element array, so callers do not need a special case.
pub fn parse_stream(source : String) -> Array[@yaml.Node] raise @yaml.Refused {
  @yaml.parse_all(strip_bom(source))
}

///|
/// Whether emitted document text already contains a `---` marker, possibly
/// after leading comments.  The emitter writes a document's leading comments
/// before its own `---`; checking only `has_prefix("---")` then prepended a
/// second marker, turning the comments into an empty document.
fn part_has_marker(part : String) -> Bool {
  for line in split_lines(part) {
    let trimmed = line.trim()
    if trimmed.length() == 0 || trimmed.has_prefix("#") {
      continue
    }
    return trimmed == "---" ||
      trimmed.has_prefix("--- ") ||
      trimmed.has_prefix("---\t")
  }
  false
}

///|
/// Insert a synthetic `---` marker before a document part that has none.
/// Leading comment lines (and blank lines) stay before the marker, matching
/// how the writer emits an explicit document's header comments; putting the
/// marker above them made a second format move the comments and broke
/// idempotence for marker-less first documents.
fn add_marker_after_leading_comments(part : String) -> String {
  let lines = split_lines(part)
  let ended = part.has_suffix("\n")
  let buf = StringBuilder()
  let mut k = 0
  while k < lines.length() {
    let trimmed = lines[k].trim()
    if trimmed.length() == 0 || trimmed.has_prefix("#") {
      buf.write_string(lines[k])
      buf.write_char('\n')
      k = k + 1
    } else {
      break
    }
  }
  buf.write_string("---\n")
  for j in k..<lines.length() {
    buf.write_string(lines[j])
    if j + 1 < lines.length() || ended {
      buf.write_char('\n')
    }
  }
  buf.to_string()
}

///|
/// Write a stream back.  Documents after the first always get a `---` marker;
/// with `always_mark_first` the first one does too (formatting wants a uniform
/// stream), otherwise the first keeps whatever the source had, because `emit`
/// already carries the marker when the document started with one.
pub fn emit_stream(
  documents : Array[@yaml.Node],
  indent? : Int32,
  always_mark_first? : Bool,
) -> String {
  let level = match indent {
    Some(value) => value
    None => 2
  }
  let mark_first = match always_mark_first {
    Some(value) => value
    None => false
  }
  if documents.length() == 0 {
    return ""
  }
  let emit_one = fn(document : @yaml.Node) -> String {
    let ph = choose_escape_placeholders(document)
    let prepared = force_double_unsafe_scalars(document, ph)
    if level == 2 && !has_compact_break_comments(prepared) {
      escape_output_controls(@yaml.emit(prepared, indent=level), ph)
    } else {
      let tag = choose_compact_break_tag(prepared)
      let marked = mark_compact_sequence_items(prepared, level != 2, tag)
      escape_output_controls(
        @yaml.emit(marked, indent=level).replace_all(old=" " + tag, new=""),
        ph,
      )
    }
  }
  if documents.length() == 1 && !mark_first {
    return emit_one(documents[0])
  }
  let buf = StringBuilder()
  for i in 0..<documents.length() {
    let document = documents[i]
    // An empty document's leading comments are emitted by the writer before
    // its `---` marker, which makes them read as comments of the preceding
    // document when another document follows.  In a marked stream put the
    // marker first so the comments stay inside their own empty document.
    let empty_with_notes = match document.kind {
      @yaml.Kind::Null =>
        document.text.length() == 0 && document.before.length() > 0
      _ => false
    }
    if empty_with_notes && (i > 0 || mark_first) {
      buf.write_string("---\n")
      for note in document.before {
        buf.write_char('#')
        if note.length() > 0 {
          buf.write_char(' ')
          buf.write_string(note)
        }
        buf.write_char('\n')
      }
      continue
    }
    let part = emit_one(document)
    if (i > 0 || mark_first) && !part_has_marker(part) {
      buf.write_string(add_marker_after_leading_comments(part))
    } else {
      buf.write_string(part)
    }
  }
  buf.to_string()
}

///|
/// A document by index, or `None` when the stream is shorter.  Commands use
/// this so an out-of-range `--document` is a clear error, not an empty result.
pub fn document_at(documents : Array[@yaml.Node], index : Int32) -> @yaml.Node? {
  if index < 0 || index >= documents.length() {
    None
  } else {
    Some(documents[index])
  }
}

///|
/// Replace one document in a stream, leaving the others untouched.
pub fn replace_document(
  documents : Array[@yaml.Node],
  index : Int32,
  document : @yaml.Node,
) -> Array[@yaml.Node] {
  let out : Array[@yaml.Node] = []
  for i in 0..<documents.length() {
    if i == index {
      out.push(document)
    } else {
      out.push(documents[i])
    }
  }
  out
}
