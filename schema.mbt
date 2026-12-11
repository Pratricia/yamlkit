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
        @json.Json::Number(d, ..) => d.floor() == d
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
/// Validate `value` against the JSON Schema subset that configuration files
/// actually use: `type`, `enum`, `required`, `properties`,
/// `additionalProperties`, `items`, `minimum`, `maximum`, `minLength`,
/// `maxLength`, `minItems`, `maxItems` and `nullable`.
pub fn validate_schema(
  value : @json.Json,
  schema : @json.Json,
) -> Array[SchemaIssue] {
  let issues : Array[SchemaIssue] = []
  validate_at(value, schema, "$", issues)
  issues
}

///|
fn issue(issues : Array[SchemaIssue], path : String, message : String) -> Unit {
  issues.push({ path, message, })
}

///|
fn validate_at(
  value : @json.Json,
  schema : @json.Json,
  path : String,
  issues : Array[SchemaIssue],
) -> Unit {
  let rules = match schema {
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
  match rules.get("type") {
    Some(t) => validate_type(value, t, path, issues)
    None => ()
  }
  match rules.get("enum") {
    Some(@json.Json::Array(options)) =>
      if is_null {
        ()
      } else {
        let mut found = false
        for option in options {
          if option.equal(value) {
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
    }
    @json.Json::String(s) => {
      let len = s.length()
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
      match rules.get("items") {
        Some(item_schema) =>
          for i in 0..<items.length() {
            validate_at(items[i], item_schema, path_of_index(path, i), issues)
          }
        None => ()
      }
    }
    @json.Json::Object(fields) => {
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
      let defined = match rules.get("properties") {
        Some(@json.Json::Object(properties)) => properties
        _ => Map([])
      }
      defined.each(fn(name, sub_schema) {
        match fields.get(name) {
          Some(field) =>
            validate_at(field, sub_schema, path_of(path, name), issues)
          None => ()
        }
      })
      let names = fields.to_array()
      for i in 0..<names.length() {
        let (name, field) = names[i]
        if defined.get(name) is None {
          match rules.get("additionalProperties") {
            Some(@json.Json::False) =>
              issue(issues, path, "unknown property '\{name}'")
            Some(sub_schema) =>
              validate_at(field, sub_schema, path_of(path, name), issues)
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
