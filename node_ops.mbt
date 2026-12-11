// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// The text a mapping key compares by.  Quoted and plain keys of the same
/// spelling are the same key, which is what a reader expects.
pub fn key_text(node : @yaml.Node) -> String {
  match node.kind {
    @yaml.Kind::Str(s) => s
    _ => node.text
  }
}

///|
/// Rebuild a node with a new payload and everything else — comments, anchors,
/// tags, style — left alone.
fn with_kind(node : @yaml.Node, kind : @yaml.Kind) -> @yaml.Node {
  rebuild(node, kind, node.style, node.flow)
}

///|
fn rebuild(
  node : @yaml.Node,
  kind : @yaml.Kind,
  style : @yaml.ScalarStyle,
  flow : Bool,
) -> @yaml.Node {
  {
    kind,
    text: node.text,
    style,
    flow,
    anchor: node.anchor,
    tag: node.tag,
    before: node.before,
    after: node.after,
    explicit: node.explicit,
    closed: node.closed,
  }
}

///|
fn find_pair(pairs : Array[(@yaml.Node, @yaml.Node)], key : String) -> Int32? {
  for i in 0..<pairs.length() {
    let (k, _) = pairs[i]
    if key_text(k) == key {
      return Some(i)
    }
  }
  None
}

///|
/// Carry what a *reader* of the old value still needs onto its replacement:
/// the comments around it, its anchor (otherwise aliases would dangle) and its
/// tag.  A string that was quoted stays quoted when the new value is a string
/// too, so `set` does not restyle a file it was only asked to edit.
fn keep_meta(new_node : @yaml.Node, old : @yaml.Node) -> @yaml.Node {
  let before = if new_node.before.length() == 0 {
    old.before
  } else {
    new_node.before
  }
  let after = match new_node.after {
    Some(_) => new_node.after
    None => old.after
  }
  let anchor = match new_node.anchor {
    Some(_) => new_node.anchor
    None => old.anchor
  }
  let tag = match new_node.tag {
    Some(_) => new_node.tag
    None => old.tag
  }
  let style = match (new_node.kind, old.kind) {
    (@yaml.Kind::Str(_), @yaml.Kind::Str(_)) => old.style
    _ => new_node.style
  }
  {
    kind: new_node.kind,
    text: new_node.text,
    style,
    flow: new_node.flow,
    anchor,
    tag,
    before,
    after,
    explicit: new_node.explicit,
    closed: new_node.closed,
  }
}

///|
/// Replace every alias with the value its anchor names.  JSON has no aliases,
/// so `get --json`, `diff` and `gen` resolve them first; `fmt` and `set` do
/// not, because they must write the `&`/`*` back exactly as written.
///
/// A reference cycle (YAML forbids one, a broken document might contain one)
/// stops at `depth` 64 and leaves the alias in place instead of looping.
pub fn resolve_aliases(root : @yaml.Node) -> @yaml.Node {
  let anchors : Map[String, @yaml.Node] = Map([])
  collect_anchors(root, anchors)
  expand_aliases(root, anchors, [])
}

///|
fn collect_anchors(
  node : @yaml.Node,
  anchors : Map[String, @yaml.Node],
) -> Unit {
  match node.anchor {
    Some(name) => anchors[name] = node
    None => ()
  }
  match node.kind {
    @yaml.Kind::Mapping(pairs) =>
      for pair in pairs {
        let (k, v) = pair
        collect_anchors(k, anchors)
        collect_anchors(v, anchors)
      }
    @yaml.Kind::Sequence(items) =>
      for item in items {
        collect_anchors(item, anchors)
      }
    _ => ()
  }
}

///|
fn strip_anchor(node : @yaml.Node) -> @yaml.Node {
  {
    kind: node.kind,
    text: node.text,
    style: node.style,
    flow: node.flow,
    anchor: None,
    tag: node.tag,
    before: node.before,
    after: node.after,
    explicit: node.explicit,
    closed: node.closed,
  }
}

///|

///|
/// Expand aliases while walking one path through the document.  `visiting`
/// holds the anchor names currently being expanded: a document that points an
/// anchor at itself (YAML forbids it, a hand-written file can contain it)
/// stops with the alias left in place instead of recursing forever.
fn expand_aliases(
  node : @yaml.Node,
  anchors : Map[String, @yaml.Node],
  visiting : Array[String],
) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Alias(name) =>
      if visiting.contains(name) {
        node
      } else {
        match anchors.get(name) {
          // The reference is replaced by the value, so the definition's
          // anchor is dropped: emitting `&b` at the use site would redefine
          // it for no reason.
          Some(target) => {
            visiting.push(name)
            let expanded = expand_aliases(
              strip_anchor(target),
              anchors,
              visiting,
            )
            ignore(visiting.pop())
            expanded
          }
          None => node
        }
      }
    @yaml.Kind::Mapping(pairs) => {
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        let (k, v) = pair
        out.push((k, expand_aliases(v, anchors, visiting)))
      }
      with_kind(node, @yaml.Kind::Mapping(out))
    }
    @yaml.Kind::Sequence(items) => {
      let out : Array[@yaml.Node] = []
      for item in items {
        out.push(expand_aliases(item, anchors, visiting))
      }
      with_kind(node, @yaml.Kind::Sequence(out))
    }
    _ => node
  }
}

///|
/// Every value under `path`.  Wildcards make this a list; a plain path yields
/// at most one node.
pub fn select_path(
  node : @yaml.Node,
  segments : Array[Segment],
) -> Array[@yaml.Node] {
  select_at(node, segments, 0)
}

///|
fn select_at(
  node : @yaml.Node,
  segments : Array[Segment],
  at : Int32,
) -> Array[@yaml.Node] {
  if at >= segments.length() {
    return [node]
  }
  let out : Array[@yaml.Node] = []
  match segments[at] {
    Key(name) =>
      match node.kind {
        @yaml.Kind::Mapping(pairs) =>
          for pair in pairs {
            let (k, v) = pair
            if key_text(k) == name {
              for hit in select_at(v, segments, at + 1) {
                out.push(hit)
              }
            }
          }
        _ => ()
      }
    Index(index) =>
      match node.kind {
        @yaml.Kind::Sequence(items) =>
          if index >= 0 && index < items.length() {
            for hit in select_at(items[index], segments, at + 1) {
              out.push(hit)
            }
          }
        _ => ()
      }
    Wildcard =>
      match node.kind {
        @yaml.Kind::Mapping(pairs) =>
          for pair in pairs {
            for hit in select_at(pair.1, segments, at + 1) {
              out.push(hit)
            }
          }
        @yaml.Kind::Sequence(items) =>
          for item in items {
            for hit in select_at(item, segments, at + 1) {
              out.push(hit)
            }
          }
        _ => ()
      }
  }
  out
}

///|
/// The single value at `path`, or `None` when the path is absent or matches
/// more than one node.
pub fn get_path(node : @yaml.Node, segments : Array[Segment]) -> @yaml.Node? {
  let hits = select_path(node, segments)
  if hits.length() == 1 {
    Some(hits[0])
  } else {
    None
  }
}

///|
/// Set the value at `path`, creating missing mappings and sequences on the way.
/// Everything that is not touched keeps its comments and style.
pub fn set_path(
  node : @yaml.Node,
  segments : Array[Segment],
  value : @yaml.Node,
) -> @yaml.Node {
  set_at(node, segments, 0, value)
}

///|
fn fresh_container(next : Segment) -> @yaml.Node {
  match next {
    Index(_) => @yaml.Node::seq([])
    _ => @yaml.Node::map([])
  }
}

///|
fn set_at(
  node : @yaml.Node,
  segments : Array[Segment],
  at : Int32,
  value : @yaml.Node,
) -> @yaml.Node {
  if at >= segments.length() {
    return value
  }
  match segments[at] {
    Key(name) =>
      match node.kind {
        @yaml.Kind::Mapping(pairs) => {
          let next_pairs : Array[(@yaml.Node, @yaml.Node)] = []
          let mut found = false
          for pair in pairs {
            let (k, v) = pair
            if key_text(k) == name {
              found = true
              let updated = if at + 1 == segments.length() {
                keep_meta(value, v)
              } else {
                set_at(v, segments, at + 1, value)
              }
              next_pairs.push((k, updated))
            } else {
              next_pairs.push(pair)
            }
          }
          if !found {
            let child = if at + 1 < segments.length() {
              set_at(fresh_container(segments[at + 1]), segments, at + 1, value)
            } else {
              value
            }
            next_pairs.push((@yaml.Node::scalar(name), child))
          }
          with_kind(node, @yaml.Kind::Mapping(next_pairs))
        }
        _ => {
          let child = if at + 1 < segments.length() {
            set_at(fresh_container(segments[at + 1]), segments, at + 1, value)
          } else {
            value
          }
          let pairs : Array[(@yaml.Node, @yaml.Node)] = [
            (@yaml.Node::scalar(name), child),
          ]
          with_kind(node, @yaml.Kind::Mapping(pairs))
        }
      }
    Index(index) =>
      match node.kind {
        @yaml.Kind::Sequence(items) => {
          let next_items : Array[@yaml.Node] = []
          for i in 0..<items.length() {
            if i == index {
              let updated = if at + 1 == segments.length() {
                keep_meta(value, items[i])
              } else {
                set_at(items[i], segments, at + 1, value)
              }
              next_items.push(updated)
            } else {
              next_items.push(items[i])
            }
          }
          while next_items.length() <= index {
            let child = if at + 1 < segments.length() {
              set_at(fresh_container(segments[at + 1]), segments, at + 1, value)
            } else {
              value
            }
            next_items.push(child)
          }
          with_kind(node, @yaml.Kind::Sequence(next_items))
        }
        _ => {
          let items : Array[@yaml.Node] = []
          for i in 0..<=index {
            if i == index {
              items.push(
                if at + 1 < segments.length() {
                  set_at(
                    fresh_container(segments[at + 1]),
                    segments,
                    at + 1,
                    value,
                  )
                } else {
                  value
                },
              )
            } else {
              items.push(@yaml.Node::of_kind(@yaml.Kind::Null, "null"))
            }
          }
          with_kind(node, @yaml.Kind::Sequence(items))
        }
      }
    Wildcard => node
  }
}

///|
/// Remove the value at `path`.  A missing path is not an error; the node comes
/// back unchanged.
pub fn unset_path(node : @yaml.Node, segments : Array[Segment]) -> @yaml.Node {
  unset_at(node, segments, 0)
}

///|
fn unset_at(
  node : @yaml.Node,
  segments : Array[Segment],
  at : Int32,
) -> @yaml.Node {
  if at >= segments.length() {
    return node
  }
  match segments[at] {
    Key(name) =>
      match node.kind {
        @yaml.Kind::Mapping(pairs) => {
          let kept : Array[(@yaml.Node, @yaml.Node)] = []
          for pair in pairs {
            let (k, v) = pair
            if key_text(k) == name {
              if at + 1 < segments.length() {
                kept.push((k, unset_at(v, segments, at + 1)))
              }
              // At the last segment the pair is dropped.
            } else {
              kept.push(pair)
            }
          }
          with_kind(node, @yaml.Kind::Mapping(kept))
        }
        _ => node
      }
    Index(index) =>
      match node.kind {
        @yaml.Kind::Sequence(items) => {
          let kept : Array[@yaml.Node] = []
          for i in 0..<items.length() {
            if i == index {
              if at + 1 < segments.length() {
                kept.push(unset_at(items[i], segments, at + 1))
              }
            } else {
              kept.push(items[i])
            }
          }
          with_kind(node, @yaml.Kind::Sequence(kept))
        }
        _ => node
      }
    Wildcard => node
  }
}

///|
/// Deep merge: mappings merge key by key, everything else in the overlay
/// replaces what was in the base.  By default a sequence is replaced, not
/// concatenated; pass `append_arrays` to concatenate unique items instead.
pub fn merge_nodes(
  base : @yaml.Node,
  overlay : @yaml.Node,
  append_arrays : Bool,
) -> @yaml.Node {
  match (base.kind, overlay.kind) {
    (@yaml.Kind::Mapping(left), @yaml.Kind::Mapping(right)) => {
      let pairs : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in left {
        pairs.push(pair)
      }
      for pair in right {
        let (k, v) = pair
        match find_pair(pairs, key_text(k)) {
          Some(index) => {
            let (old_key, old_value) = pairs[index]
            pairs[index] = (old_key, merge_nodes(old_value, v, append_arrays))
          }
          None => pairs.push(pair)
        }
      }
      with_kind(base, @yaml.Kind::Mapping(pairs))
    }
    (@yaml.Kind::Sequence(left), @yaml.Kind::Sequence(right)) => {
      if !append_arrays {
        return overlay
      }
      let items : Array[@yaml.Node] = []
      for item in left {
        items.push(item)
      }
      for item in right {
        let mut present = false
        for existing in items {
          if existing.to_json().equal(item.to_json()) {
            present = true
            break
          }
        }
        if !present {
          items.push(item)
        }
      }
      with_kind(overlay, @yaml.Kind::Sequence(items))
    }
    _ => overlay
  }
}

///|
/// One difference between two documents.
pub(all) enum DiffOp {
  Added(String, @yaml.Node)
  Removed(String, @yaml.Node)
  Changed(String, @yaml.Node, @yaml.Node)
}

///|
fn child_path(parent : String, name : String) -> String {
  if parent.length() == 0 {
    name
  } else {
    "\{parent}.\{name}"
  }
}

///|
/// Walk two trees in parallel and report every added, removed and changed
/// value with its path.
pub fn diff_nodes(a : @yaml.Node, b : @yaml.Node) -> Array[DiffOp] {
  let out : Array[DiffOp] = []
  diff_walk(a, b, "", out)
  out
}

///|
fn diff_walk(
  a : @yaml.Node,
  b : @yaml.Node,
  path : String,
  out : Array[DiffOp],
) -> Unit {
  match (a.kind, b.kind) {
    (@yaml.Kind::Mapping(left), @yaml.Kind::Mapping(right)) => {
      for pair in left {
        let (k, v) = pair
        if find_pair(right, key_text(k)) is None {
          out.push(Removed(child_path(path, key_text(k)), v))
        }
      }
      for pair in right {
        let (k, v) = pair
        let name = key_text(k)
        match find_pair(left, name) {
          Some(index) => {
            let (_, old) = left[index]
            diff_walk(old, v, child_path(path, name), out)
          }
          None => out.push(Added(child_path(path, name), v))
        }
      }
    }
    (@yaml.Kind::Sequence(left), @yaml.Kind::Sequence(right)) => {
      let common = if left.length() < right.length() {
        left.length()
      } else {
        right.length()
      }
      for i in 0..<common {
        diff_walk(left[i], right[i], "\{path}[\{i}]", out)
      }
      for i in common..<left.length() {
        out.push(Removed("\{path}[\{i}]", left[i]))
      }
      for i in common..<right.length() {
        out.push(Added("\{path}[\{i}]", right[i]))
      }
    }
    _ =>
      if !a.to_json().equal(b.to_json()) {
        let name = if path.length() == 0 { "$" } else { path }
        out.push(Changed(name, a, b))
      }
  }
}

///|
/// Shape of a document, for `yamlkit info`.
pub(all) struct NodeStats {
  mut nodes : Int32
  mut mappings : Int32
  mut sequences : Int32
  mut scalars : Int32
  mut max_depth : Int32
}

///|
pub fn node_stats(node : @yaml.Node) -> NodeStats {
  let stats : NodeStats = {
    nodes: 0,
    mappings: 0,
    sequences: 0,
    scalars: 0,
    max_depth: 0,
  }
  count_node(node, 1, stats)
  stats
}

///|
fn count_node(node : @yaml.Node, depth : Int32, stats : NodeStats) -> Unit {
  stats.nodes = stats.nodes + 1
  if depth > stats.max_depth {
    stats.max_depth = depth
  }
  match node.kind {
    @yaml.Kind::Mapping(pairs) => {
      stats.mappings = stats.mappings + 1
      for pair in pairs {
        count_node(pair.0, depth + 1, stats)
        count_node(pair.1, depth + 1, stats)
      }
    }
    @yaml.Kind::Sequence(items) => {
      stats.sequences = stats.sequences + 1
      for item in items {
        count_node(item, depth + 1, stats)
      }
    }
    _ => stats.scalars = stats.scalars + 1
  }
}

///|
/// Read a command-line value as YAML when it parses and as a plain string
/// otherwise, so `yamlkit set a.b 3` stores a number and `set a.b hello`
/// stores a string.
pub fn value_from_text(text : String) -> @yaml.Node {
  if text.length() == 0 {
    return @yaml.Node::scalar("")
  }
  @yaml.parse(text) catch {
    _ => @yaml.Node::scalar(text)
  }
}

///|
fn has_astral(text : String) -> Bool {
  for c in text {
    if c.to_int() > 0xFFFF {
      return true
    }
  }
  false
}

///|
fn push_sentinel(originals : Array[String], replacement : String) -> String {
  let index = originals.length()
  originals.push(replacement)
  "\u{E000}" + index.to_string() + "\u{E001}"
}

///|
/// `moonyaml`'s writer cannot write a character outside the BMP: the scalar,
/// the rest of its line, and sometimes the next line are lost.  Such a
/// character becomes a private-use sentinel before emission and is put back
/// afterwards by a scan over the output, so the writer only sees characters it
/// can handle and the file carries the original text.
///
/// A string that needs this is written as a double-quoted scalar, so its line
/// breaks have to become `\n` escapes as well: a block scalar cannot carry an
/// escape and a raw newline inside quotes would fold to a space.
fn substitute_astral(text : String, originals : Array[String]) -> String {
  if !has_astral(text) {
    return text
  }
  let buf = StringBuilder()
  for c in text {
    if c.to_int() > 0xFFFF {
      let one = StringBuilder()
      one.write_char(c)
      buf.write_string(push_sentinel(originals, one.to_string()))
    } else {
      match c {
        '\n' => buf.write_string(push_sentinel(originals, "\\n"))
        '\t' => buf.write_string(push_sentinel(originals, "\\t"))
        '\r' => buf.write_string(push_sentinel(originals, "\\r"))
        _ => buf.write_char(c)
      }
    }
  }
  buf.to_string()
}

///|
/// Put the original characters back.  `String::replace_all` loses the text
/// after a replacement that contains a surrogate pair, so the scan is done
/// here, one code point at a time.
fn restore_astral(text : String, originals : Array[String]) -> String {
  let chars : Array[Char] = []
  for c in text {
    chars.push(c)
  }
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let code = chars[i].to_int()
    if code == 0xE000 {
      let mut j = i + 1
      let mut value = 0
      let mut digits = 0
      while j < chars.length() {
        let digit = chars[j].to_int()
        if digit < 48 || digit > 57 {
          break
        }
        value = value * 10 + (digit - 48)
        digits = digits + 1
        j = j + 1
      }
      if digits > 0 &&
        j < chars.length() &&
        chars[j].to_int() == 0xE001 &&
        value < originals.length() {
        buf.write_string(originals[value])
        i = j + 1
        continue
      }
    }
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
fn protect_astral(node : @yaml.Node, originals : Array[String]) -> @yaml.Node {
  let before : Array[String] = []
  for line in node.before {
    before.push(substitute_astral(line, originals))
  }
  let after = match node.after {
    Some(line) => Some(substitute_astral(line, originals))
    None => None
  }
  let text = substitute_astral(node.text, originals)
  match node.kind {
    @yaml.Kind::Str(value) => {
      let escaped = substitute_astral(value, originals)
      let style = if escaped == value {
        node.style
      } else {
        @yaml.ScalarStyle::Double
      }
      {
        kind: @yaml.Kind::Str(escaped),
        text,
        style,
        flow: node.flow,
        anchor: node.anchor,
        tag: node.tag,
        before,
        after,
        explicit: node.explicit,
        closed: node.closed,
      }
    }
    @yaml.Kind::Mapping(pairs) => {
      let out : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        let (k, v) = pair
        out.push((protect_astral(k, originals), protect_astral(v, originals)))
      }
      {
        kind: @yaml.Kind::Mapping(out),
        text,
        style: node.style,
        flow: node.flow,
        anchor: node.anchor,
        tag: node.tag,
        before,
        after,
        explicit: node.explicit,
        closed: node.closed,
      }
    }
    @yaml.Kind::Sequence(items) => {
      let out : Array[@yaml.Node] = []
      for item in items {
        out.push(protect_astral(item, originals))
      }
      {
        kind: @yaml.Kind::Sequence(out),
        text,
        style: node.style,
        flow: node.flow,
        anchor: node.anchor,
        tag: node.tag,
        before,
        after,
        explicit: node.explicit,
        closed: node.closed,
      }
    }
    _ =>
      {
        kind: node.kind,
        text,
        style: node.style,
        flow: node.flow,
        anchor: node.anchor,
        tag: node.tag,
        before,
        after,
        explicit: node.explicit,
        closed: node.closed,
      }
  }
}

///|
pub fn to_yaml(node : @yaml.Node) -> String {
  let originals : Array[String] = []
  let guarded = protect_astral(node, originals)
  restore_astral(@yaml.emit(guarded), originals)
}

///|
/// JSON has no aliases, and an alias node carries no value of its own, so the
/// tree is expanded before conversion.  Without this, `get ref --json` would
/// answer `null` for every alias in the document.
pub fn to_json_text(node : @yaml.Node, indent : Int32) -> String {
  resolve_aliases(node).to_json().stringify(indent~)
}
