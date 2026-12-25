// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// One way a document disagrees with a schema.
pub(all) struct SchemaIssue {
  path : String
  message : String
}

///|
fn json_type_name(value : @json.Json) -> String {
  match value {
    @json.Json::Null => "null"
    @json.Json::True | @json.Json::False => "boolean"
    @json.Json::Number(_, ..) => "number"
    @json.Json::String(_) => "string"
    @json.Json::Array(_) => "array"
    @json.Json::Object(_) => "object"
  }
}

///|
fn type_matches(value : @json.Json, name : String) -> Bool {
  match name {
    "null" => json_type_name(value) == "null"
    "boolean" => json_type_name(value) == "boolean"
    "number" => json_type_name(value) == "number"
    "integer" =>
      match value {
        // A finite number with no fractional part.  NaN and +/-Infinity are
        // not JSON integers even though `floor(inf) == inf`.
        @json.Json::Number(d, ..) => d == d && d.floor() == d && d - d == 0.0
        _ => false
      }
    "string" => json_type_name(value) == "string"
    "array" => json_type_name(value) == "array"
    "object" => json_type_name(value) == "object"
    // An unknown type name is not this tool's problem to reject.
    _ => true
  }
}

///|
fn path_of(parent : String, name : String) -> String {
  if parent == "$" {
    "$\{".\{name}"}"
  } else {
    "\{parent}.\{name}"
  }
}

///|
fn path_of_index(parent : String, index : Int32) -> String {
  "\{parent}[\{index}]"
}

///|
fn issue(issues : Array[SchemaIssue], path : String, message : String) -> Unit {
  issues.push({ path, message, })
}

///|
/// Split a JSON pointer body (the part after `#/`) on `/`.
fn pointer_segments(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for c in text {
    if c == '/' {
      out.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  out.push(buf.to_string())
  out
}

///|
/// `~1` is `/` and `~0` is `~` inside a JSON pointer segment.
fn unescape_pointer(text : String) -> String {
  let chars = chars_of(text)
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '~' && i + 1 < chars.length() {
      let next = chars[i + 1]
      if next == '1' {
        buf.write_char('/')
        i = i + 2
        continue
      }
      if next == '0' {
        buf.write_char('~')
        i = i + 2
        continue
      }
    }
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
fn parse_index(text : String) -> Int32? {
  let chars = chars_of(text)
  if chars.length() == 0 {
    return None
  }
  let mut value = 0
  for c in chars {
    if c < '0' || c > '9' {
      return None
    }
    value = value * 10 + (c.to_int() - '0'.to_int())
  }
  Some(value)
}

///|
/// Resolve a local JSON pointer such as `#/$defs/port` or `#/definitions/name`
/// against the root schema.  Remote references are not fetched: a schema
/// check must work offline.
fn resolve_ref(root : @json.Json, reference : String) -> @json.Json? {
  if reference == "#" {
    return Some(root)
  }
  if !reference.has_prefix("#/") {
    return None
  }
  let mut current = root
  for segment in pointer_segments(reference[2:].to_owned()) {
    let key = unescape_pointer(segment)
    match current {
      @json.Json::Object(map) =>
        match map.get(key) {
          Some(next) => current = next
          None => return None
        }
      @json.Json::Array(items) =>
        match parse_index(key) {
          Some(index) =>
            if index >= 0 && index < items.length() {
              current = items[index]
            } else {
              return None
            }
          None => return None
        }
      _ => return None
    }
  }
  Some(current)
}

///|
/// Validate `value` against the JSON Schema subset that configuration files
/// actually use: `type`, `enum`, `const`, `required`, `properties`,
/// `additionalProperties`, `minProperties`, `maxProperties`, `items`,
/// `uniqueItems`, `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`,
/// `maxItems`, `nullable`, `allOf`, `anyOf`, `oneOf` and local `$ref`
/// (`#/$defs/...`, `#/definitions/...`, `#`).
pub fn validate_schema(
  value : @json.Json,
  schema : @json.Json,
) -> Array[SchemaIssue] {
  let issues : Array[SchemaIssue] = []
  validate_at(value, schema, schema, "$", issues, 0)
  issues
}

///|
fn validate_at(
  value : @json.Json,
  schema : @json.Json,
  root : @json.Json,
  path : String,
  issues : Array[SchemaIssue],
  depth : Int32,
) -> Unit {
  // A schema that points at itself would otherwise recurse forever.
  if depth > 200 {
    return
  }
  let rules = match schema {
    @json.Json::True => return
    @json.Json::False => {
      issue(issues, path, "value is not allowed by schema")
      return
    }
    @json.Json::Object(rules) => rules
    _ => return
  }
  let is_null = json_type_name(value) == "null"
  let nullable = match rules.get("nullable") {
    Some(@json.Json::True) => true
    _ => false
  }
  if is_null && nullable {
    return
  }
  match rules.get("$ref") {
    Some(@json.Json::String(reference)) =>
      match resolve_ref(root, reference) {
        Some(target) =>
          validate_at(value, target, root, path, issues, depth + 1)
        None => issue(issues, path, "cannot resolve $ref '\{reference}'")
      }
    _ => ()
  }
  match rules.get("const") {
    Some(expected) =>
      if !json_equal(expected, value) {
        issue(issues, path, "value does not match const")
      }
    None => ()
  }
  match rules.get("allOf") {
    Some(@json.Json::Array(schemas)) =>
      for sub in schemas {
        validate_at(value, sub, root, path, issues, depth + 1)
      }
    _ => ()
  }
  match rules.get("anyOf") {
    Some(@json.Json::Array(schemas)) => {
      let mut matched = false
      for sub in schemas {
        let probe : Array[SchemaIssue] = []
        validate_at(value, sub, root, path, probe, depth + 1)
        if probe.length() == 0 {
          matched = true
          break
        }
      }
      if !matched {
        issue(issues, path, "value does not match any schema in anyOf")
      }
    }
    _ => ()
  }
  match rules.get("oneOf") {
    Some(@json.Json::Array(schemas)) => {
      let mut matches = 0
      for sub in schemas {
        let probe : Array[SchemaIssue] = []
        validate_at(value, sub, root, path, probe, depth + 1)
        if probe.length() == 0 {
          matches = matches + 1
        }
      }
      if matches != 1 {
        issue(issues, path, "value must match exactly one schema in oneOf")
      }
    }
    _ => ()
  }
  match rules.get("type") {
    Some(t) => validate_type(value, t, path, issues)
    None => ()
  }
  match rules.get("not") {
    Some(sub) => {
      let probe : Array[SchemaIssue] = []
      validate_at(value, sub, root, path, probe, depth + 1)
      if probe.length() == 0 {
        issue(issues, path, "value must not match schema in not")
      }
    }
    _ => ()
  }
  match rules.get("if") {
    Some(if_schema) => {
      let probe : Array[SchemaIssue] = []
      validate_at(value, if_schema, root, path, probe, depth + 1)
      let branch = if probe.length() == 0 {
        rules.get("then")
      } else {
        rules.get("else")
      }
      match branch {
        Some(sub) => validate_at(value, sub, root, path, issues, depth + 1)
        None => ()
      }
    }
    _ => ()
  }
  match rules.get("enum") {
    Some(@json.Json::Array(options)) => {
      let mut found = false
      for option in options {
        if json_equal(option, value) {
          found = true
          break
        }
      }
      if !found {
        issue(issues, path, "value is not one of the allowed values")
      }
    }
    _ => ()
  }
  match value {
    @json.Json::Number(d, ..) => {
      match rules.get("minimum") {
        Some(@json.Json::Number(min, ..)) =>
          if d < min {
            issue(issues, path, "\{d} is less than the minimum \{min}")
          }
        _ => ()
      }
      match rules.get("maximum") {
        Some(@json.Json::Number(max, ..)) =>
          if d > max {
            issue(issues, path, "\{d} is greater than the maximum \{max}")
          }
        _ => ()
      }
      match rules.get("exclusiveMinimum") {
        Some(@json.Json::Number(min, ..)) =>
          if d <= min {
            issue(
              issues,
              path,
              "\{d} must be greater than the exclusiveMinimum \{min}",
            )
          }
        _ => ()
      }
      match rules.get("exclusiveMaximum") {
        Some(@json.Json::Number(max, ..)) =>
          if d >= max {
            issue(
              issues,
              path,
              "\{d} must be less than the exclusiveMaximum \{max}",
            )
          }
        _ => ()
      }
      match rules.get("multipleOf") {
        Some(@json.Json::Number(step, ..)) =>
          if step > 0.0 {
            let quotient = d / step
            let frac = quotient - quotient.floor()
            // Exact decimal multiples can land a hair either side of an
            // integer after binary floating point division; accept a small
            // tolerance around both 0 and 1.
            if frac > 0.000000001 && 1.0 - frac > 0.000000001 {
              issue(issues, path, "\{d} is not a multiple of \{step}")
            }
          }
        _ => ()
      }
    }
    @json.Json::String(s) => {
      // JSON Schema counts Unicode code points, not UTF-16 code units, so an
      // emoji is one character (String::length would count it as two).
      let mut len = 0
      for _c in s {
        len = len + 1
      }
      match rules.get("minLength") {
        Some(@json.Json::Number(min, ..)) =>
          if len.to_double() < min {
            issue(issues, path, "string is shorter than minLength \{min}")
          }
        _ => ()
      }
      match rules.get("maxLength") {
        Some(@json.Json::Number(max, ..)) =>
          if len.to_double() > max {
            issue(issues, path, "string is longer than maxLength \{max}")
          }
        _ => ()
      }
      match rules.get("pattern") {
        Some(@json.Json::String(pattern)) =>
          match compile_regex(pattern) {
            Some(program) =>
              if !regex_matches(program, s) {
                issue(
                  issues,
                  path,
                  "string does not match pattern '\{pattern}'",
                )
              }
            None =>
              issue(
                issues,
                path,
                "schema pattern '\{pattern}' is not a valid regular expression",
              )
          }
        _ => ()
      }
      match rules.get("format") {
        Some(@json.Json::String(format)) =>
          if !schema_format_matches(format, s) {
            issue(issues, path, "string is not a valid \{format}")
          }
        _ => ()
      }
    }
    @json.Json::Array(items) => {
      match rules.get("minItems") {
        Some(@json.Json::Number(min, ..)) =>
          if items.length().to_double() < min {
            issue(issues, path, "array has fewer than minItems \{min} entries")
          }
        _ => ()
      }
      match rules.get("maxItems") {
        Some(@json.Json::Number(max, ..)) =>
          if items.length().to_double() > max {
            issue(issues, path, "array has more than maxItems \{max} entries")
          }
        _ => ()
      }
      match rules.get("uniqueItems") {
        Some(@json.Json::True) => {
          let mut duplicate = false
          let mut i = 0
          while i < items.length() && !duplicate {
            let mut j = i + 1
            while j < items.length() {
              if json_equal(items[i], items[j]) {
                duplicate = true
                break
              }
              j = j + 1
            }
            i = i + 1
          }
          if duplicate {
            issue(issues, path, "array items are not unique")
          }
        }
        _ => ()
      }
      match rules.get("items") {
        Some(item_schema) =>
          for i in 0..<items.length() {
            validate_at(
              items[i],
              item_schema,
              root,
              path_of_index(path, i),
              issues,
              depth + 1,
            )
          }
        None => ()
      }
      match rules.get("contains") {
        Some(sub) => {
          let mut count = 0
          for item in items {
            let probe : Array[SchemaIssue] = []
            validate_at(item, sub, root, path, probe, depth + 1)
            if probe.length() == 0 {
              count = count + 1
            }
          }
          let min_contains : Double = match rules.get("minContains") {
            Some(@json.Json::Number(n, ..)) => if n < 0.0 { 0.0 } else { n }
            _ => 1.0
          }
          let max_contains : Double? = match rules.get("maxContains") {
            Some(@json.Json::Number(n, ..)) => Some(n)
            _ => None
          }
          let count_value = count.to_double()
          if count_value < min_contains {
            if min_contains == 1.0 && count == 0 {
              issue(issues, path, "array does not contain a matching item")
            } else {
              issue(
                issues,
                path,
                "array has fewer than minContains \{min_contains} matching items",
              )
            }
          }
          match max_contains {
            Some(maximum) =>
              if count_value > maximum {
                issue(
                  issues,
                  path,
                  "array has more than maxContains \{maximum} matching items",
                )
              }
            None => ()
          }
        }
        _ => ()
      }
    }
    @json.Json::Object(fields) => {
      match rules.get("minProperties") {
        Some(@json.Json::Number(min, ..)) =>
          if fields.length().to_double() < min {
            issue(
              issues,
              path,
              "object has fewer than minProperties \{min} properties",
            )
          }
        _ => ()
      }
      match rules.get("maxProperties") {
        Some(@json.Json::Number(max, ..)) =>
          if fields.length().to_double() > max {
            issue(
              issues,
              path,
              "object has more than maxProperties \{max} properties",
            )
          }
        _ => ()
      }
      match rules.get("required") {
        Some(@json.Json::Array(required)) =>
          for i in 0..<required.length() {
            match required[i] {
              @json.Json::String(name) =>
                if fields.get(name) is None {
                  issue(issues, path, "missing required property '\{name}'")
                }
              _ => ()
            }
          }
        _ => ()
      }
      match rules.get("dependentRequired") {
        Some(@json.Json::Object(dependencies)) =>
          for entry in dependencies.to_array() {
            let (trigger, required) = entry
            match fields.get(trigger) {
              Some(_) =>
                match required {
                  @json.Json::Array(names) =>
                    for item in names {
                      match item {
                        @json.Json::String(name) =>
                          if fields.get(name) is None {
                            issue(
                              issues,
                              path,
                              "property '\{trigger}' requires property '\{name}'",
                            )
                          }
                        _ => ()
                      }
                    }
                  _ => ()
                }
              None => ()
            }
          }
        _ => ()
      }
      match rules.get("dependentSchemas") {
        Some(@json.Json::Object(dependencies)) =>
          for entry in dependencies.to_array() {
            let (trigger, sub_schema) = entry
            match fields.get(trigger) {
              Some(_) =>
                validate_at(value, sub_schema, root, path, issues, depth + 1)
              None => ()
            }
          }
        _ => ()
      }
      match rules.get("propertyNames") {
        Some(name_schema) =>
          for entry in fields.to_array() {
            let (name, _) = entry
            validate_at(
              @json.Json::string(name),
              name_schema,
              root,
              path_of(path, name),
              issues,
              depth + 1,
            )
          }
        _ => ()
      }
      let defined = match rules.get("properties") {
        Some(@json.Json::Object(properties)) => properties
        _ => Map([])
      }
      defined.each(fn(name, sub_schema) {
        match fields.get(name) {
          Some(field) =>
            validate_at(
              field,
              sub_schema,
              root,
              path_of(path, name),
              issues,
              depth + 1,
            )
          None => ()
        }
      })
      let compiled_patterns : Array[(RegexProgram, @json.Json)] = []
      match rules.get("patternProperties") {
        Some(@json.Json::Object(patterns)) => {
          let mut invalid : String? = None
          for entry in patterns.to_array() {
            let (pattern, sub_schema) = entry
            match compile_regex(pattern) {
              Some(program) => compiled_patterns.push((program, sub_schema))
              None => if invalid is None { invalid = Some(pattern) }
            }
          }
          match invalid {
            Some(pattern) =>
              issue(
                issues,
                path,
                "schema patternProperties pattern '\{pattern}' is not a valid regular expression",
              )
            None => ()
          }
        }
        _ => ()
      }
      let names = fields.to_array()
      for i in 0..<names.length() {
        let (name, field) = names[i]
        let matched_known = match defined.get(name) {
          Some(_) => true
          None => false
        }
        let mut matched_pattern = false
        for entry in compiled_patterns {
          let (program, sub_schema) = entry
          if regex_matches(program, name) {
            matched_pattern = true
            validate_at(
              field,
              sub_schema,
              root,
              path_of(path, name),
              issues,
              depth + 1,
            )
          }
        }
        if !matched_known && !matched_pattern {
          match rules.get("additionalProperties") {
            Some(@json.Json::False) =>
              issue(issues, path, "unknown property '\{name}'")
            Some(sub_schema) =>
              validate_at(
                field,
                sub_schema,
                root,
                path_of(path, name),
                issues,
                depth + 1,
              )
            _ => ()
          }
        }
      }
    }
    _ => ()
  }
}

///|
fn validate_type(
  value : @json.Json,
  spec : @json.Json,
  path : String,
  issues : Array[SchemaIssue],
) -> Unit {
  match spec {
    @json.Json::String(name) =>
      if !type_matches(value, name) {
        issue(issues, path, "expected \{name}, found \{json_type_name(value)}")
      }
    @json.Json::Array(names) => {
      // `type` as a list of alternatives.
      let mut ok = false
      for i in 0..<names.length() {
        match names[i] {
          @json.Json::String(name) => if type_matches(value, name) { ok = true }
          _ => ()
        }
      }
      if !ok {
        issue(issues, path, "value has the wrong type")
      }
    }
    _ => ()
  }
}
