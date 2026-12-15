// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
fn schema_issues(source : String) -> Int32 raise @yaml.Refused {
  let schema = @yaml.loads("type: object\nrequired: [server]\n")
  @yamlkit.validate_schema(@yaml.loads(source), schema).length()
}

///|
/// A consumer of the library, kept in the repository so the API shown in the
/// README is compiled and run on every `moon check` / `moon run`.
///
///     moon run examples/embed
fn main {
  let source = "---\nserver:\n  port: 8080\n  tls:\n    enabled: false\n"

  // 1. lint
  let config = @yamlkit.LintConfig::new()
  let (diagnostics, summary) = @yamlkit.lint_source(config, "app.yaml", source)
  println(
    "lint findings: \{diagnostics.length()}, documents: \{summary.documents}",
  )

  // 2. read a path
  let root = @yaml.parse(source) catch { _ => @yaml.Node::map([]) }
  match @yamlkit.get_path(root, @yamlkit.parse_path("server.port")) {
    Some(port) => println("port: \{port.text}")
    None => println("port: missing")
  }

  // 3. edit a path, keeping the rest of the document
  let updated = @yamlkit.set_path(
    root,
    @yamlkit.parse_path("server.port"),
    @yaml.Node::scalar("9090"),
  )
  println(@yamlkit.to_yaml(updated))

  // 4. validate against a schema
  let issues = schema_issues(source) catch { _ => -1 }
  println("schema issues: \{issues}")

  // 5. format
  let formatted = @yamlkit.format_source(
    source,
    @yamlkit.style_from_options(2, "block", "minimal", true),
  ) catch {
    _ => ""
  }
  println(formatted)
}
