// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// One record the generator decided to emit.
pub(all) struct GeneratedStruct {
  name : String
  fields : Array[(String, String)]
}

///|
fn gen_chars(text : StringView) -> Array[Char] {
  let out : Array[Char] = []
  for c in text {
    out.push(c)
  }
  out
}

///|
fn is_alnum(c : Char) -> Bool {
  c.is_ascii_alphabetic() || c.is_ascii_digit()
}

///|
/// `snake_case`, `kebab-case` and `dot.case` all become `CamelCase`.
fn pascal(text : StringView) -> String {
  let buf = StringBuilder()
  let mut upper = true
  for c in text {
    if is_alnum(c) {
      if upper {
        buf.write_char(c.to_ascii_uppercase())
        upper = false
      } else {
        buf.write_char(c)
      }
    } else {
      upper = true
    }
  }
  let s = buf.to_string()
  if s.length() == 0 {
    return "T"
  }
  let first = gen_chars(s)[0]
  if first.is_ascii_digit() {
    "T" + s
  } else {
    s
  }
}

///|
let moonbit_keywords : Array[String] = [
  "type", "struct", "enum", "trait", "impl", "fn", "let", "mut", "match", "if", "else",
  "for", "while", "return", "true", "false", "init", "main", "pub", "priv", "test",
  "derive", "guard", "async", "try", "catch", "raise", "with", "where", "const",
  "extern", "using", "extend", "suberror", "enumview", "as", "is", "in", "not", "opaque",
  // Reserved words accepted by the parser as future keywords.  A generated
  // struct field with one of these names fails `moon check --deny-warn`.
   "abstract", "alias", "await", "break", "continue", "do", "dyn", "final", "import",
  "loop", "macro", "module", "move", "override", "package", "protected", "ref", "static",
  "super", "unsafe", "use", "virtual", "void", "volatile", "yield",
]

///|
/// Type names that MoonBit or the generated `@json` helpers already use.
/// Declaring `struct Array { items : Array[String] }` shadows the built-in
/// `Array`, and `struct Json { empty : Json }` would refer to itself instead
/// of the empty-map type `Json`; suffix those names just like keywords.
let moonbit_reserved_types : Array[String] = [
  "Array", "String", "Int", "Bool", "Option", "Json", "Byte", "Double", "Unit", "Self",
  "Map", "Error", "FixedArray", "Char", "Float", "Int32", "Int64", "UInt",
]

///|
/// A mapping key becomes a MoonBit field name: lower case, ASCII letters,
/// digits and underscores, not starting with a digit, not a keyword.
fn field_name(key : StringView, taken : Array[String]) -> String {
  let buf = StringBuilder()
  for c in key {
    if is_alnum(c) || c == '_' {
      buf.write_char(c)
    } else {
      buf.write_char('_')
    }
  }
  let mut name = buf.to_string()
  if name.length() == 0 {
    name = "value"
  }
  let chars = gen_chars(name)
  let first = chars[0]
  if first.is_ascii_digit() {
    name = "_" + name
  } else if first.is_ascii_uppercase() {
    name = first.to_ascii_lowercase().to_string() + name[1:].to_owned()
  }
  if moonbit_keywords.contains(name) {
    name = name + "_"
  }
  if taken.contains(name) {
    let mut n = 2
    while taken.contains("\{name}_\{n}") {
      n = n + 1
    }
    name = "\{name}_\{n}"
  }
  name
}

///|
fn looks_integral(text : StringView) -> Bool {
  let chars = gen_chars(text)
  if chars.length() == 0 {
    return false
  }
  let mut start = 0
  if chars[0] == '-' || chars[0] == '+' {
    start = 1
  }
  if start >= chars.length() {
    return false
  }
  for i in start..<chars.length() {
    if !chars[i].is_ascii_digit() {
      return false
    }
  }
  true
}

///|
/// Two keys that normalize to the same CamelCase name (`a-b` and `a_b`) must
/// not produce two structs with the same name; suffix later ones instead.
fn unique_struct_name(base : String, taken : Array[String]) -> String {
  let prefix = if moonbit_reserved_types.contains(base) {
    base + "_"
  } else {
    base
  }
  if !taken.contains(prefix) {
    taken.push(prefix)
    return prefix
  }
  let mut n = 2
  while taken.contains("\{prefix}\{n}") {
    n = n + 1
  }
  let name = "\{prefix}\{n}"
  taken.push(name)
  name
}

///|
fn infer_type(
  node : @yaml.Node,
  hint : String,
  taken : Array[String],
  out : Array[GeneratedStruct],
) -> String {
  match node.kind {
    @yaml.Kind::Null => "Json?"
    @yaml.Kind::Bool(_) => "Bool"
    @yaml.Kind::Number(_) =>
      if looks_integral(node.text) {
        "Int"
      } else {
        "Double"
      }
    @yaml.Kind::Str(_) => "String"
    @yaml.Kind::Sequence(items) => {
      if items.length() == 0 {
        return "Array[Json]"
      }
      let inner = infer_type(items[0], hint, taken, out)
      "Array[\{inner}]"
    }
    @yaml.Kind::Mapping(pairs) => {
      if pairs.length() == 0 {
        return "Json"
      }
      let name = unique_struct_name(pascal(hint), taken)
      gen_mapping(node, hint, name, taken, out)
      name
    }
    @yaml.Kind::Alias(_) => "Json"
  }
}

///|
fn gen_mapping(
  node : @yaml.Node,
  hint : String,
  struct_name : String,
  taken : Array[String],
  out : Array[GeneratedStruct],
) -> Unit {
  let fields : Array[(String, String)] = []
  let field_names : Array[String] = []
  match node.kind {
    @yaml.Kind::Mapping(pairs) =>
      for i in 0..<pairs.length() {
        let (key, value) = pairs[i]
        let source = key_text(key)
        let name = field_name(source, field_names)
        field_names.push(name)
        let type_hint = "\{pascal(hint)}\{pascal(source)}"
        let ty = infer_type(value, type_hint, taken, out)
        fields.push((name, ty))
      }
    _ => ()
  }
  out.push({ name: struct_name, fields, })
}

///|
/// Generate MoonBit record definitions from a sample document.
///
/// The sample is the specification: every mapping becomes a struct, every
/// sequence a `Array[...]`, and a value that is `null` in the sample becomes
/// optional.  Nested mappings are named after their path, so `server.tls` in a
/// sample named `Config` becomes `ServerTls`.  A top-level sequence of
/// mappings generates the item struct (the common list-of-records sample).
pub fn generate_types(root : @yaml.Node, root_name : String) -> String {
  let out : Array[GeneratedStruct] = []
  let taken : Array[String] = []
  match root.kind {
    @yaml.Kind::Mapping(pairs) =>
      if pairs.length() > 0 {
        let name = unique_struct_name(pascal(root_name), taken)
        gen_mapping(root, root_name, name, taken, out)
      }
    @yaml.Kind::Sequence(items) =>
      if items.length() > 0 {
        ignore(infer_type(root, root_name, taken, out))
      }
    _ => ()
  }
  let buf = StringBuilder()
  buf.write_string(
    "// Generated by `yamlkit gen` from a sample document.\n// Build with `moonbitlang/core/json` in scope.\n\n",
  )
  for s in out {
    if s.fields.length() == 0 {
      continue
    }
    buf.write_string("///|\n")
    buf.write_string("#derive(@json.ToJson, @json.FromJson, Debug, Eq)\n")
    buf.write_string("pub(all) struct \{s.name} {\n")
    for field in s.fields {
      let (name, ty) = field
      buf.write_string("  \{name} : \{ty}\n")
    }
    buf.write_string("}\n\n")
  }
  buf.to_string()
}
