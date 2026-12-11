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
              next_pairs.push((k, set_at(v, segments, at + 1, value)))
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
              next_items.push(set_at(items[i], segments, at + 1, value))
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
pub fn to_yaml(node : @yaml.Node) -> String {
  @yaml.emit(node)
}

///|
pub fn to_json_text(node : @yaml.Node, indent : Int32) -> String {
  node.to_json().stringify(indent~)
}
