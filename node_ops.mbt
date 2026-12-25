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
  // An empty collection has no block form; mark it flow so the emitter writes
  // `{}` / `[]` cleanly instead of leaving an over-indented placeholder inside
  // a sequence entry.
  let flow = match kind {
    @yaml.Kind::Mapping(pairs) =>
      if pairs.length() == 0 {
        true
      } else {
        node.flow
      }
    @yaml.Kind::Sequence(items) =>
      if items.length() == 0 {
        true
      } else {
        node.flow
      }
    _ => node.flow
  }
  rebuild(node, kind, node.style, flow)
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
/// A plain `<<` key is the YAML 1.1 merge key.  Quoted `"<<"` is an ordinary
/// string key and must stay untouched.
fn is_merge_key(node : @yaml.Node) -> Bool {
  match node.kind {
    @yaml.Kind::Str(s) =>
      if s != "<<" {
        false
      } else {
        match node.style {
          @yaml.ScalarStyle::Plain => true
          _ => false
        }
      }
    _ => false
  }
}

///|
/// Apply YAML merge keys (`<<: *defaults` and `<<: [*a, *b]`) to a mapping
/// whose aliases have already been expanded.  Explicit keys always win over
/// merged ones; in a sequence of sources earlier sources win over later ones.
/// A `<<` whose value is not a mapping (or sequence of mappings) is kept as a
/// normal key rather than silently dropped.
fn apply_merge_keys(
  pairs : Array[(@yaml.Node, @yaml.Node)],
) -> Array[(@yaml.Node, @yaml.Node)] {
  let explicit : Array[(@yaml.Node, @yaml.Node)] = []
  let sources : Array[Array[(@yaml.Node, @yaml.Node)]] = []
  let mut merged_any = false
  for pair in pairs {
    let (key, value) = pair
    if is_merge_key(key) {
      match value.kind {
        @yaml.Kind::Mapping(source) => {
          merged_any = true
          sources.push(source)
        }
        @yaml.Kind::Sequence(items) => {
          // Per YAML 1.1 the value of a merge key is a mapping or a non-empty
          // sequence made only of mappings.  Anything else (including a
          // sequence with a scalar mixed in) is not a merge value: keep the
          // whole pair as an ordinary key instead of silently dropping items.
          let found : Array[Array[(@yaml.Node, @yaml.Node)]] = []
          let mut all_maps = items.length() > 0
          for item in items {
            match item.kind {
              @yaml.Kind::Mapping(source) => found.push(source)
              _ => all_maps = false
            }
          }
          if all_maps {
            merged_any = true
            for source in found {
              sources.push(source)
            }
          } else {
            explicit.push(pair)
          }
        }
        _ => explicit.push(pair)
      }
    } else {
      explicit.push(pair)
    }
  }
  if !merged_any {
    return pairs
  }
  let out : Array[(@yaml.Node, @yaml.Node)] = []
  for pair in explicit {
    out.push(pair)
  }
  for source in sources {
    for pair in source {
      let (key, _) = pair
      if find_pair(out, key_text(key)) is None {
        out.push(pair)
      }
    }
  }
  out
}

///|
/// Replace every alias with the value its anchor names.  JSON has no aliases,
/// so `get --json`, `diff` and `gen` resolve them first; `fmt` and `set` do
/// not, because they must write the `&`/`*` back exactly as written.  Merge
/// keys (`<<`) are applied at the same time, so readers and `check` see the
/// keys a YAML 1.1 reader sees.
///
/// A reference cycle (YAML forbids one, a broken document might contain one)
/// stops with a null placeholder instead of looping.  Expansion is also
/// bounded by depth and total node visits, so a "billion laughs" document
/// (anchors that reference ten copies of each other) cannot exhaust memory
/// while `get --json`, `diff --json` or `gen` resolves aliases.  Aliases that
/// hit a limit also become null so `moonyaml`'s later `to_json` cannot expand
/// them through the anchor map without a bound.  The limits mirror the
/// alias-ratio and depth limits of Go's yaml.v3, which yamlfmt inherits.
let max_alias_depth : Int32 = 64

///|
let max_alias_nodes : Int32 = 10_000

///|
priv struct AliasBudget {
  mut remaining : Int32
}

///|
pub fn resolve_aliases(root : @yaml.Node) -> @yaml.Node {
  let anchors : Map[String, @yaml.Node] = Map([])
  collect_anchors(root, anchors)
  expand_aliases(root, anchors, [], 0, { remaining: max_alias_nodes, })
}

///|
fn collect_aliases(node : @yaml.Node, out : Array[String]) -> Unit {
  match node.kind {
    @yaml.Kind::Alias(name) => out.push(name)
    @yaml.Kind::Mapping(pairs) =>
      for pair in pairs {
        let (k, v) = pair
        collect_aliases(k, out)
        collect_aliases(v, out)
      }
    @yaml.Kind::Sequence(items) =>
      for item in items {
        collect_aliases(item, out)
      }
    _ => ()
  }
}

///|
/// Alias names used in the tree that no anchor defines.  Editing a document
/// can remove an anchor while leaving `*name` behind; callers such as
/// `unset` and `set` use this to refuse writing invalid YAML.
pub fn dangling_aliases(root : @yaml.Node) -> Array[String] {
  let anchors : Map[String, @yaml.Node] = Map([])
  collect_anchors(root, anchors)
  let used : Array[String] = []
  collect_aliases(root, used)
  let out : Array[String] = []
  for name in used {
    if !anchors.contains(name) && !out.contains(name) {
      out.push(name)
    }
  }
  out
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
/// Placeholder for an alias that cannot be expanded (cycle, missing anchor,
/// depth or node budget exceeded).  Leaving the alias node in the tree would
/// let `moonyaml`'s unbounded `to_json` expand it later through the anchor map;
/// a null node keeps the JSON projection finite.
fn unresolved_alias() -> @yaml.Node {
  @yaml.Node::of_kind(@yaml.Kind::Null, "null")
}

///|
/// Expand aliases while walking one path through the document.  `visiting`
/// holds the anchor names currently being expanded: a document that points an
/// anchor at itself (YAML forbids it, a hand-written file can contain it)
/// stops and leaves a null placeholder instead of recursing forever.
/// `alias_depth` counts alias hops, not tree depth, so a legitimate deeply
/// nested mapping is unaffected.  Budget is spent only while copying alias
/// targets (depth > 0), and any alias encountered after the limit becomes a
/// null node; callers still get a finite tree whose JSON conversion cannot
/// expand anything further.
fn expand_aliases(
  node : @yaml.Node,
  anchors : Map[String, @yaml.Node],
  visiting : Array[String],
  alias_depth : Int32,
  budget : AliasBudget,
) -> @yaml.Node {
  match node.kind {
    @yaml.Kind::Alias(name) =>
      if budget.remaining <= 0 ||
        alias_depth > max_alias_depth ||
        visiting.contains(name) {
        unresolved_alias()
      } else {
        budget.remaining = budget.remaining - 1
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
              alias_depth + 1,
              budget,
            )
            ignore(visiting.pop())
            expanded
          }
          None => unresolved_alias()
        }
      }
    @yaml.Kind::Mapping(pairs) => {
      if alias_depth > 0 && budget.remaining > 0 {
        budget.remaining = budget.remaining - 1
      }
      let expanded : Array[(@yaml.Node, @yaml.Node)] = []
      for pair in pairs {
        let (k, v) = pair
        expanded.push(
          (k, expand_aliases(v, anchors, visiting, alias_depth, budget)),
        )
      }
      with_kind(node, @yaml.Kind::Mapping(apply_merge_keys(expanded)))
    }
    @yaml.Kind::Sequence(items) => {
      if alias_depth > 0 && budget.remaining > 0 {
        budget.remaining = budget.remaining - 1
      }
      let out : Array[@yaml.Node] = []
      for item in items {
        out.push(expand_aliases(item, anchors, visiting, alias_depth, budget))
      }
      with_kind(node, @yaml.Kind::Sequence(out))
    }
    _ => {
      if alias_depth > 0 && budget.remaining > 0 {
        budget.remaining = budget.remaining - 1
      }
      node
    }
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
/// Whether a key can be written as a plain scalar without changing what YAML
/// parsers read (and without breaking the line's syntax).
fn plain_key_safe(name : String) -> Bool {
  let chars = chars_of(name)
  if chars.length() == 0 {
    return false
  }
  let first = chars[0]
  if !(first == '_' || first.is_ascii_alphabetic()) {
    return false
  }
  for c in chars {
    if !(c == '_' ||
      c == '-' ||
      c == '.' ||
      c == '/' ||
      c.is_ascii_alphabetic() ||
      c.is_ascii_digit()) {
      return false
    }
  }
  let lower = StringBuilder()
  for c in chars {
    lower.write_char(c.to_ascii_lowercase())
  }
  match lower.to_string() {
    "true" | "false" | "null" | "yes" | "no" | "on" | "off" => false
    _ => true
  }
}

///|
/// A newly-created mapping key: plain when unambiguous, double-quoted when it
/// contains spaces, punctuation, is empty, or would resolve as a number/bool.
fn new_key_node(name : String) -> @yaml.Node {
  let base = @yaml.Node::scalar(name)
  if plain_key_safe(name) {
    base
  } else {
    rebuild(base, base.kind, @yaml.ScalarStyle::Double, false)
  }
}

///|
/// Comments that sit in front of the old root's first child.  With an explicit
/// `---` these are parsed as the document header by the tree parser and are
/// reattached to the first key by `attach_comments`; replacing the root should
/// still keep them as leading comments rather than dropping them with the key.
fn leading_child_comments(node : @yaml.Node) -> Array[String] {
  match node.kind {
    @yaml.Kind::Mapping(pairs) =>
      if pairs.length() > 0 && pairs[0].0.before.length() > 0 {
        pairs[0].0.before
      } else {
        []
      }
    @yaml.Kind::Sequence(items) =>
      if items.length() > 0 && items[0].before.length() > 0 {
        items[0].before
      } else {
        []
      }
    _ => []
  }
}

///|
/// Whether a root tag from `old` can be kept when the root is replaced by a
/// node of `new_kind`.  `!!map` on a scalar, for example, is invalid YAML (and
/// changes the type); anchors stay valid on any node, but standard tags only
/// apply to their own kind.  Custom tags are also only kept for the same kind.
fn compatible_root_tag(old_kind : @yaml.Kind, new_kind : @yaml.Kind) -> Bool {
  match (old_kind, new_kind) {
    (@yaml.Kind::Mapping(_), @yaml.Kind::Mapping(_))
    | (@yaml.Kind::Sequence(_), @yaml.Kind::Sequence(_))
    | (@yaml.Kind::Str(_), @yaml.Kind::Str(_))
    | (@yaml.Kind::Bool(_), @yaml.Kind::Bool(_))
    | (@yaml.Kind::Number(_), @yaml.Kind::Number(_))
    | (@yaml.Kind::Null, @yaml.Kind::Null) => true
    _ => false
  }
}

///|
/// Setting the root replaces the document value but keeps the document's own
/// leading comments, anchors, compatible tags and `---` / `...` markers.
fn keep_root_meta(new_node : @yaml.Node, old : @yaml.Node) -> @yaml.Node {
  let kept = keep_meta(new_node, old)
  let leading = leading_child_comments(old)
  let before = if leading.length() > 0 {
    let out : Array[String] = []
    for comment in kept.before {
      out.push(comment)
    }
    for comment in only_new(kept.before, leading) {
      out.push(comment)
    }
    out
  } else {
    kept.before
  }
  let tag = match new_node.tag {
    Some(_) => new_node.tag
    None =>
      match old.tag {
        Some(t) =>
          if compatible_root_tag(old.kind, new_node.kind) {
            Some(t)
          } else {
            None
          }
        None => None
      }
  }
  {
    kind: kept.kind,
    text: kept.text,
    style: kept.style,
    flow: kept.flow,
    anchor: kept.anchor,
    tag,
    before,
    after: kept.after,
    explicit: old.explicit,
    closed: old.closed,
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
  if segments.length() == 0 {
    keep_root_meta(value, node)
  } else {
    set_at(node, segments, 0, value)
  }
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
            next_pairs.push((new_key_node(name), child))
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
            (new_key_node(name), child),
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
          while next_items.length() < index {
            next_items.push(@yaml.Node::of_kind(@yaml.Kind::Null, "null"))
          }
          if next_items.length() == index {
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
    Wildcard =>
      match node.kind {
        @yaml.Kind::Mapping(pairs) => {
          let next_pairs : Array[(@yaml.Node, @yaml.Node)] = []
          for pair in pairs {
            let (k, v) = pair
            next_pairs.push((k, set_at(v, segments, at + 1, value)))
          }
          with_kind(node, @yaml.Kind::Mapping(next_pairs))
        }
        @yaml.Kind::Sequence(items) => {
          let next_items : Array[@yaml.Node] = []
          for item in items {
            next_items.push(set_at(item, segments, at + 1, value))
          }
          with_kind(node, @yaml.Kind::Sequence(next_items))
        }
        _ => node
      }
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
    Wildcard =>
      match node.kind {
        @yaml.Kind::Mapping(pairs) =>
          if at + 1 >= segments.length() {
            with_kind(node, @yaml.Kind::Mapping([]))
          } else {
            let kept : Array[(@yaml.Node, @yaml.Node)] = []
            for pair in pairs {
              let (k, v) = pair
              kept.push((k, unset_at(v, segments, at + 1)))
            }
            with_kind(node, @yaml.Kind::Mapping(kept))
          }
        @yaml.Kind::Sequence(items) =>
          if at + 1 >= segments.length() {
            with_kind(node, @yaml.Kind::Sequence([]))
          } else {
            let kept : Array[@yaml.Node] = []
            for item in items {
              kept.push(unset_at(item, segments, at + 1))
            }
            with_kind(node, @yaml.Kind::Sequence(kept))
          }
        _ => node
      }
  }
}

///|
/// Structural equality without expanding aliases.  Used by array de-duping
/// in `merge_nodes`: calling `Node::to_json` on a raw tree can expand anchors
/// inside the item, which is both needless work and a denial-of-service risk
/// on a nested alias bomb.  Aliases compare by anchor name; mappings compare
/// without depending on key order, matching the JSON-level comparison the
/// merge command documents.

///|
/// JSON value equality with a total treatment of NaN: two NaN numbers are
/// equal for structural comparisons (`diff`, merge de-duping and
/// `fmt --debug-check`), while NaN never equals a finite number or infinity.
pub fn json_equal(a : @json.Json, b : @json.Json) -> Bool {
  match (a, b) {
    (@json.Json::Number(x, ..), @json.Json::Number(y, ..)) =>
      (x != x && y != y) || x == y
    (@json.Json::Array(xs), @json.Json::Array(ys)) =>
      if xs.length() != ys.length() {
        false
      } else {
        let mut ok = true
        for i in 0..<xs.length() {
          if !json_equal(xs[i], ys[i]) {
            ok = false
            break
          }
        }
        ok
      }
    (@json.Json::Object(xs), @json.Json::Object(ys)) => {
      let xa = xs.to_array()
      let ya = ys.to_array()
      if xa.length() != ya.length() {
        false
      } else {
        let mut ok = true
        for entry in xa {
          let (key, value) = entry
          match ys.get(key) {
            Some(other) => if !json_equal(value, other) { ok = false }
            None => ok = false
          }
          if !ok {
            break
          }
        }
        ok
      }
    }
    _ => a.equal(b)
  }
}

///|
fn node_structurally_equal(a : @yaml.Node, b : @yaml.Node) -> Bool {
  match (a.kind, b.kind) {
    (@yaml.Kind::Null, @yaml.Kind::Null) => true
    (@yaml.Kind::Bool(x), @yaml.Kind::Bool(y)) => x == y
    (@yaml.Kind::Number(x), @yaml.Kind::Number(y)) =>
      (x != x && y != y) || x == y
    (@yaml.Kind::Str(x), @yaml.Kind::Str(y)) => x == y
    (@yaml.Kind::Alias(x), @yaml.Kind::Alias(y)) => x == y
    (@yaml.Kind::Sequence(left), @yaml.Kind::Sequence(right)) =>
      if left.length() != right.length() {
        false
      } else {
        let mut same = true
        let mut i = 0
        while i < left.length() && same {
          if !node_structurally_equal(left[i], right[i]) {
            same = false
          }
          i = i + 1
        }
        same
      }
    (@yaml.Kind::Mapping(left), @yaml.Kind::Mapping(right)) =>
      if left.length() != right.length() {
        false
      } else {
        let used : Array[Bool] = []
        for _i in 0..<right.length() {
          used.push(false)
        }
        let mut same = true
        let mut i = 0
        while i < left.length() && same {
          let (left_key, left_value) = left[i]
          let mut found = false
          let mut j = 0
          while j < right.length() && !found {
            if !used[j] {
              let (right_key, right_value) = right[j]
              if node_structurally_equal(left_key, right_key) &&
                node_structurally_equal(left_value, right_value) {
                used[j] = true
                found = true
              }
            }
            j = j + 1
          }
          if !found {
            same = false
          }
          i = i + 1
        }
        same
      }
    _ => false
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
      let index : Map[String, Int32] = Map([])
      for i in 0..<left.length() {
        let pair = left[i]
        pairs.push(pair)
        let name = key_text(pair.0)
        if !index.contains(name) {
          index[name] = i
        }
      }
      for pair in right {
        let (k, v) = pair
        let name = key_text(k)
        match index.get(name) {
          Some(position) => {
            let (old_key, old_value) = pairs[position]
            pairs[position] = (
              old_key,
              merge_nodes(old_value, v, append_arrays),
            )
          }
          None => {
            index[name] = pairs.length()
            pairs.push(pair)
          }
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
          if node_structurally_equal(existing, item) {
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
  // Quote a key that contains dots, brackets, quotes or spaces so the path in
  // a diff can be fed back to `get` and stays unambiguous.
  let segment = path_to_string([Key(name)])
  if parent.length() == 0 {
    segment
  } else {
    "\{parent}.\{segment}"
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
      let left_index : Map[String, Int32] = Map([])
      for i in 0..<left.length() {
        let name = key_text(left[i].0)
        if !left_index.contains(name) {
          left_index[name] = i
        }
      }
      let right_index : Map[String, Int32] = Map([])
      for i in 0..<right.length() {
        let name = key_text(right[i].0)
        if !right_index.contains(name) {
          right_index[name] = i
        }
      }
      for pair in left {
        let (k, v) = pair
        let name = key_text(k)
        if right_index.get(name) is None {
          out.push(Removed(child_path(path, name), v))
        }
      }
      for pair in right {
        let (k, v) = pair
        let name = key_text(k)
        match left_index.get(name) {
          Some(position) => {
            let old = left[position].1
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
      if !json_equal(a.to_json(), b.to_json()) {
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
    let base = @yaml.Node::scalar("")
    return rebuild(base, base.kind, @yaml.ScalarStyle::Double, false)
  }
  @yaml.parse(text) catch {
    _ => {
      // Text that is not valid YAML is kept as a string, but it may begin
      // with an indicator (`[unclosed`, `*x`, ...) that a plain scalar
      // cannot represent.  Emit it double-quoted so the result stays valid.
      let base = @yaml.Node::scalar(text)
      rebuild(base, base.kind, @yaml.ScalarStyle::Double, false)
    }
  }
}

///|
pub fn to_yaml(node : @yaml.Node) -> String {
  emit_stream([node])
}

///|
/// JSON has no aliases, and an alias node carries no value of its own, so the
/// tree is expanded before conversion.  Without this, `get ref --json` would
/// answer `null` for every alias in the document.
pub fn to_json_text(node : @yaml.Node, indent : Int32) -> String {
  resolve_aliases(node).to_json().stringify(indent~)
}
