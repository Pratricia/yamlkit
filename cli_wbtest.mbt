// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// The CLI is the product, so its exit codes and side effects are tested
/// directly instead of only through the library underneath.

///|
fn scratch_dir() -> String {
  let path = ".test-tmp"
  if !@fs.path_exists(path) {
    @fs.create_dir(path) catch {
      _ => ()
    }
  }
  path
}

///|
fn ensure_cli_dir(path : String) -> Unit {
  if !@fs.path_exists(path) {
    @fs.create_dir(path) catch {
      _ => ()
    }
  }
}

///|
fn read_text(path : String) -> String {
  @fs.read_file_to_string(path) catch {
    @fs.IOError(message) => {
      println("read \{path}: \{message}")
      abort("read failed")
    }
  }
}

///|
fn write_text(path : String, text : String) -> Unit {
  @fs.write_string_to_file(path, text) catch {
    @fs.IOError(message) => {
      println("write \{path}: \{message}")
      abort("write failed")
    }
  }
}

///|
test "cli: no arguments prints usage and succeeds" {
  assert_eq(run([]), 0)
  assert_eq(run(["help"]), 0)
  assert_eq(run(["--help"]), 0)
}

///|
test "cli: version prints the module version" {
  assert_eq(run(["version"]), 0)
  assert_eq(run(["version", "--help"]), 0)
  assert_eq(run(["version", "--bogus"]), 2)
}

///|
test "cli: an unknown command is a usage error" {
  assert_eq(run(["nope"]), 2)
  assert_eq(run(["lint"]), 2)
  assert_eq(run(["lint", "--bogus", "examples/base.yaml"]), 2)
}

///|
test "cli: lint answers 1 on findings and 0 on a clean file" {
  assert_eq(run(["lint", "examples/messy.yaml"]), 1)
  assert_eq(run(["lint", "examples/deployment.yaml"]), 0)
  assert_eq(run(["lint", "examples/does-not-exist.yaml"]), 2)
}

///|
test "cli: lint --fix rewrites the file and reports what is left" {
  let dir = scratch_dir()
  let path = "\{dir}/fix-cli.yaml"
  write_text(path, "#note\r\nname: demo   \r\nlist: [1, 2]")
  assert_eq(run(["lint", "--fix", path]), 0)
  assert_eq(read_text(path), "---\n# note\nname: demo\nlist: [1, 2]\n")
  // A second run has nothing left to do.
  assert_eq(run(["lint", "--fix", path]), 0)
}

///|
test "cli: lint reads a YAML configuration file" {
  let dir = scratch_dir()
  let config = "\{dir}/config.yaml"
  let target = "\{dir}/config-target.yaml"
  write_text(config, "rules:\n  document-start: off\n  truthy: off\n")
  write_text(target, "flag: yes\n")
  assert_eq(run(["lint", "--config", config, target]), 0)
  // Without the config the same file has findings.
  assert_eq(run(["lint", target]), 1)
}

///|
test "cli: fmt --check tells whether a rewrite is needed" {
  assert_eq(run(["fmt", "--check", "examples/deployment.yaml"]), 0)
  let dir = scratch_dir()
  let path = "\{dir}/fmt-check.yaml"
  write_text(path, "b: 2\na: 1\n")
  // Nothing to change without --sort.
  assert_eq(run(["fmt", "--check", path]), 0)
  assert_eq(run(["fmt", "--check", "--sort", path]), 1)
}

///|
test "cli: fmt -w rewrites in place and is idempotent" {
  let dir = scratch_dir()
  let path = "\{dir}/fmt-write.yaml"
  write_text(path, "b: 2\na:\n  - one\n")
  assert_eq(run(["fmt", "-w", "--sort", "--quotes", "double", path]), 0)
  let once = read_text(path)
  assert_eq(once, "a:\n  - \"one\"\nb: 2\n")
  assert_eq(run(["fmt", "-w", "--sort", "--quotes", "double", path]), 0)
  assert_eq(read_text(path), once)
}

///|
test "cli: get answers 1 when the path matches nothing" {
  assert_eq(run(["get", "server.port", "examples/base.yaml"]), 0)
  assert_eq(run(["get", "server.host", "examples/base.yaml", "--raw"]), 0)
  assert_eq(run(["get", "server.nope", "examples/base.yaml"]), 1)
  assert_eq(run(["get", "a[b", "examples/base.yaml"]), 2)
}

///|
test "cli: set and unset edit a copy of the file" {
  let dir = scratch_dir()
  let path = "\{dir}/edit.yaml"
  write_text(path, "---\nserver:\n  port: 8080\nlogging:\n  level: info\n")
  assert_eq(run(["set", "server.port", "9090", path, "-i"]), 0)
  assert_eq(
    read_text(path),
    "---\nserver:\n  port: 9090\nlogging:\n  level: info\n",
  )
  assert_eq(run(["set", "server.tls.enabled", "true", path, "-i"]), 0)
  assert_true(read_text(path).contains("enabled: true"))
  assert_eq(run(["unset", "logging.level", path, "-i"]), 0)
  // The leaf goes; an emptied mapping stays, because `{}` and "absent" are
  // different documents to whoever reads this next.
  assert_eq(
    read_text(path),
    "---\nserver:\n  port: 9090\n  tls:\n    enabled: true\nlogging: {}\n",
  )
}

///|
test "cli: merge overlays and diff reports the difference" {
  let dir = scratch_dir()
  let base = "\{dir}/merge-base.yaml"
  let overlay = "\{dir}/merge-overlay.yaml"
  write_text(base, "a: 1\nb:\n  x: 1\n")
  write_text(overlay, "b:\n  y: 2\n")
  let merged = "\{dir}/merged.yaml"
  write_text(merged, "")
  // merge writes to stdout unless asked to write; -i edits the base copy.
  assert_eq(run(["merge", base, overlay, "-i"]), 0)
  let text = read_text(base)
  assert_true(text.contains("x: 1"))
  assert_true(text.contains("y: 2"))
  assert_eq(run(["diff", base, overlay]), 1)
  assert_eq(run(["diff", base, base]), 0)
}

///|
test "cli: check accepts a valid document and rejects a bad one" {
  assert_eq(
    run([
      "check", "--schema", "examples/server.schema.yaml", "examples/settings.yaml",
    ]),
    0,
  )
  assert_eq(
    run([
      "check", "--schema", "examples/server.schema.yaml", "examples/settings.bad.yaml",
    ]),
    1,
  )
  assert_eq(run(["check", "examples/settings.yaml"]), 2)
}

///|
test "cli: gen, info and rules answer 0" {
  assert_eq(run(["gen", "--name", "Deploy", "examples/deployment.yaml"]), 0)
  assert_eq(run(["info", "examples/deployment.yaml"]), 0)
  assert_eq(run(["rules"]), 0)
}

///|
test "cli: every command documents itself" {
  for
    command in [
      "lint", "fmt", "get", "set", "unset", "merge", "diff", "check", "gen", "info",
      "rules",
    ] {
    assert_eq(run([command, "--help"]), 0)
  }
}

///|
test "cli: a multi-document file is never truncated" {
  let dir = scratch_dir()
  let path = "\{dir}/multi-set.yaml"
  write_text(path, "---\nkind: Service\n---\nkind: Deployment\n")
  assert_eq(run(["set", "kind", "Ingress", path, "-i"]), 0)
  let text = read_text(path)
  assert_true(text.contains("kind: Ingress"))
  assert_true(text.contains("kind: Deployment"))
  // The second document is addressable on its own.
  assert_eq(
    run(["set", "kind", "StatefulSet", path, "-i", "--document", "1"]),
    0,
  )
  let text2 = read_text(path)
  assert_true(text2.contains("kind: Ingress"))
  assert_true(text2.contains("kind: StatefulSet"))
  // And an index past the end is a usage error, not a no-op.
  assert_eq(run(["set", "kind", "X", path, "-i", "--document", "2"]), 2)
  assert_eq(read_text(path), text2)
}

///|
test "cli: get addresses one document of a stream" {
  let dir = scratch_dir()
  let path = "\{dir}/multi-get.yaml"
  write_text(path, "---\nname: first\n---\nname: second\n")
  let out = run(["get", "name", path, "--document", "1", "--raw"])
  assert_eq(out, 0)
  let missing = run(["get", "name", path, "--document", "5"])
  assert_eq(missing, 2)
}

///|
test "cli: unset leaves the other documents alone" {
  let dir = scratch_dir()
  let path = "\{dir}/multi-unset.yaml"
  write_text(path, "---\na: 1\nb: 2\n---\nc: 3\nd: 4\n")
  assert_eq(run(["unset", "b", path, "-i"]), 0)
  let text = read_text(path)
  assert_true(text.contains("c: 3"))
  assert_true(text.contains("d: 4"))
  assert_true(!text.contains("b: 2"))
}

///|
test "cli: diff compares documents by position" {
  let dir = scratch_dir()
  let before = "\{dir}/multi-before.yaml"
  let after = "\{dir}/multi-after.yaml"
  write_text(before, "---\nkind: Service\n---\nkind: Deployment\n")
  write_text(after, "---\nkind: Ingress\n---\nkind: Deployment\n")
  assert_eq(run(["diff", before, after]), 1)
}

///|
test "cli: diff is 0 for two equal streams" {
  let dir = scratch_dir()
  let path = "\{dir}/multi-same.yaml"
  write_text(path, "---\na: 1\n---\nb: 2\n")
  assert_eq(run(["diff", path, path]), 0)
}

///|
test "cli: check validates every document" {
  let dir = scratch_dir()
  let schema = "\{dir}/doc.schema.yaml"
  let target = "\{dir}/multi-check.yaml"
  write_text(schema, "type: object\nrequired: [metadata]\n")
  write_text(target, "---\nmetadata: {}\n---\nkind: Deployment\n")
  assert_eq(run(["check", "--schema", schema, target]), 1)
}

///|
test "cli: merge refuses a multi-document file instead of dropping documents" {
  let dir = scratch_dir()
  let base = "\{dir}/multi-merge-base.yaml"
  let overlay = "\{dir}/multi-merge-overlay.yaml"
  write_text(base, "---\na: 1\n---\nb: 2\n")
  write_text(overlay, "c: 3\n")
  assert_eq(run(["merge", base, overlay]), 2)
}

///|
test "cli: gen can be pointed at one document" {
  let dir = scratch_dir()
  let path = "\{dir}/multi-gen.yaml"
  write_text(path, "---\nname: first\n---\nport: 8080\n")
  assert_eq(run(["gen", "--name", "Second", "--document", "1", path]), 0)
}

///|
fn ensure_dir(path : String) -> Unit {
  if !@fs.path_exists(path) {
    @fs.create_dir(path) catch {
      _ => ()
    }
  }
}

///|
test "cli: a directory means every YAML file below it" {
  let dir = scratch_dir() + "/tree"
  ensure_dir(dir)
  ensure_dir(dir + "/sub")
  write_text(dir + "/a.yaml", "---\na: 1\n")
  write_text(dir + "/sub/b.yml", "---\nb: 2\n")
  write_text(dir + "/notes.txt", "not yaml\n")
  assert_eq(run(["lint", dir]), 0)
  assert_eq(run(["info", dir]), 0)
  assert_eq(run(["fmt", "--check", dir]), 0)
  // A warning in a nested file is found through the directory.
  write_text(dir + "/sub/b.yml", "---\nb: yes\n")
  assert_eq(run(["lint", dir]), 1)
  // A directory with nothing to lint is a usage error, not a silent success.
  ensure_dir(dir + "/empty")
  assert_eq(run(["lint", dir + "/empty"]), 2)
}

///|
test "cli: a BOM file is parsed and written back without the BOM" {
  let dir = scratch_dir()
  let path = "\{dir}/bom.yaml"
  @fs.write_string_to_file(path, "﻿---\nname: x\n") catch {
    _ => ()
  }
  assert_eq(run(["lint", path]), 0)
  assert_eq(run(["fmt", "-w", path]), 0)
  let text = read_text(path)
  assert_false(text.has_prefix("\u{FEFF}"))
  assert_true(text.contains("name: x"))
}

///|
test "cli: fmt keeps an emoji intact" {
  let dir = scratch_dir()
  let path = "\{dir}/emoji.yaml"
  write_text(path, "emoji: 🚀\ntext: a🚀b\n")
  assert_eq(run(["fmt", "-w", path]), 0)
  assert_eq(read_text(path), "emoji: 🚀\ntext: a🚀b\n")
}

///|
test "cli: lint --fix keeps an emoji while trimming spaces" {
  let dir = scratch_dir()
  let path = "\{dir}/emoji-fix.yaml"
  write_text(path, "---\nname: 🚀   \n")
  assert_eq(run(["lint", "--fix", path]), 0)
  assert_eq(read_text(path), "---\nname: 🚀\n")
}

///|
test "cli: check and info accept --format json" {
  assert_eq(
    run([
      "check", "--schema", "examples/server.schema.yaml", "--format", "json", "examples/settings.bad.yaml",
    ]),
    1,
  )
  assert_eq(
    run([
      "check", "--schema", "examples/server.schema.yaml", "--format", "json", "examples/settings.yaml",
    ]),
    0,
  )
  assert_eq(run(["info", "--format", "json", "examples/deployment.yaml"]), 0)
}

///|
test "cli: fmt --diff prints a unified diff and leaves the file alone" {
  let dir = scratch_dir()
  let path = "\{dir}/diff-fmt.yaml"
  let original = "b: 2\na: hello\n"
  write_text(path, original)
  assert_eq(run(["fmt", "--diff", "--sort", "--quotes", "double", path]), 1)
  assert_eq(read_text(path), original)
  let clean = "\{dir}/diff-clean.yaml"
  write_text(clean, "a: 1\nb: 2\n")
  assert_eq(run(["fmt", "--diff", "--sort", "--quotes", "double", clean]), 0)
}

///|
test "cli: fmt -l lists changed files by exit code" {
  let dir = scratch_dir()
  let path = "\{dir}/list-fmt.yaml"
  write_text(path, "b: 2\na: 1\n")
  assert_eq(run(["fmt", "-l", "--sort", path]), 1)
  assert_eq(run(["fmt", "-l", "--sort", "--check", path]), 1)
  assert_eq(run(["fmt", "-l", path]), 0)
}

///|
test "cli: fmt reads format options from --config and --no-sort overrides" {
  let dir = scratch_dir()
  let config = "\{dir}/fmt-config.yaml"
  let path = "\{dir}/fmt-config-target.yaml"
  write_text(config, "format:\n  indent: 2\n  quotes: double\n  sort: true\n")
  write_text(path, "b: hello\na: 1\n")
  assert_eq(run(["fmt", "-w", "--config", config, path]), 0)
  assert_eq(read_text(path), "a: 1\nb: \"hello\"\n")
  write_text(path, "b: hello\na: 1\n")
  assert_eq(run(["fmt", "-w", "--no-sort", "--config", config, path]), 0)
  assert_eq(read_text(path), "b: \"hello\"\na: 1\n")
}

///|
test "cli: lint --format github and --list-files" {
  assert_eq(run(["lint", "--format", "github", "examples/messy.yaml"]), 1)
  assert_eq(run(["lint", "--list-files", "examples"]), 0)
  assert_eq(run(["lint", "--list-files", "examples/does-not-exist"]), 2)
}

///|
test "cli: invalid config fails with exit 2 for lint and fmt" {
  let dir = scratch_dir()
  let config = "\{dir}/bad-config.yaml"
  let target = "\{dir}/bad-config-target.yaml"
  write_text(target, "b: 2\na: hello\n")
  write_text(config, "format:\n  sort: maybe\n")
  assert_eq(run(["fmt", "--config", config, target]), 2)
  write_text(config, "rules: [\n")
  assert_eq(run(["lint", "--config", config, target]), 2)
  write_text(config, "rules:\n  truthy: off\nformat:\n  sort: true\n")
  assert_eq(run(["fmt", "--config", config, "--no-config", target]), 0)
}

///|
test "cli: --no-config disables an explicit config for lint" {
  let dir = scratch_dir()
  let config = "\{dir}/no-config.yaml"
  let target = "\{dir}/no-config-target.yaml"
  write_text(config, "rules:\n  truthy: off\n")
  write_text(target, "---\nflag: yes\n")
  assert_eq(run(["lint", "--config", config, target]), 0)
  assert_eq(run(["lint", "--config", config, "--no-config", target]), 1)
}

///|
test "cli: boolean flags reject inline values and -- ends option parsing" {
  assert_eq(run(["lint", "--fix=yes", "examples/deployment.yaml"]), 2)
  assert_eq(run(["fmt", "--sort=false", "examples/deployment.yaml"]), 2)
  let opts = parse_opts(["--", "-dash.yaml"], [], [])
  assert_true(opts.problem is None)
  assert_eq(opts.positional.length(), 1)
  assert_eq(opts.positional[0], "-dash.yaml")
  let bogus = parse_opts(["--exclude=a", "--exclude=b"], ["--exclude"], [])
  assert_eq(bogus.values("--exclude").length(), 2)
}

///|
test "cli: oversized option numbers are rejected instead of wrapping" {
  assert_eq(
    run(["fmt", "--indent", "99999999999999", "examples/deployment.yaml"]),
    2,
  )
  assert_eq(run(["fmt", "--indent", "1001", "examples/deployment.yaml"]), 2)
  assert_eq(run(["get", "server", "examples/base.yaml", "--indent", "1001"]), 2)
  assert_eq(
    run(["get", "server", "examples/base.yaml", "--document", "99999999999999"]),
    2,
  )
}

///|
test "cli: invalid option values are usage errors" {
  let dir = scratch_dir()
  let target = "\{dir}/opts.yaml"
  write_text(target, "---\na: 1\nlist:\n  - x\n")
  assert_eq(run(["lint", "--format", "bogus", target]), 2)
  assert_eq(run(["lint", "--min-severity", "bogus", target]), 2)
  assert_eq(run(["fmt", "--layout", "bogus", target]), 2)
  assert_eq(run(["fmt", "--quotes", "bogus", target]), 2)
  assert_eq(run(["fmt", "--indent", "abc", target]), 2)
  assert_eq(run(["fmt", "--indent", "0", target]), 2)
  assert_eq(run(["get", "a", target, "--format", "bogus"]), 2)
  assert_eq(run(["get", "a", target, "--document", "abc"]), 2)
  assert_eq(run(["get", "a", target, "--document", "-1"]), 2)
  assert_eq(run(["get", "a", target, "--indent", "x"]), 2)
  assert_eq(run(["get", "a", target, "extra"]), 2)
  assert_eq(run(["set", "a", "2", target, "extra"]), 2)
  assert_eq(run(["unset", "a", target, "extra"]), 2)
  assert_eq(run(["diff", target, target, "extra"]), 2)
  assert_eq(run(["gen", target, "extra"]), 2)
  assert_eq(
    run([
      "check", "--format", "bogus", "--schema", "examples/server.schema.yaml", target,
    ]),
    2,
  )
  assert_eq(run(["info", "--format", "bogus", target]), 2)
  assert_eq(run(["gen", "--document", "abc", target]), 2)
  assert_eq(run(["set", "a", "2", target, "--document", "abc"]), 2)
  assert_eq(run(["unset", "a", target, "--document", "abc"]), 2)
}

///|
test "cli: invalid config values are rejected for lint and fmt" {
  let dir = scratch_dir()
  let target = "\{dir}/bad-values.yaml"
  write_text(target, "---\na: 1\n")
  let config = "\{dir}/bad-values.yml"
  write_text(config, "rules:\n  truthy: errorr\n")
  assert_eq(run(["lint", "--config", config, target]), 2)
  write_text(config, "rules:\n  line-length:\n    max: nope\n")
  assert_eq(run(["lint", "--config", config, target]), 2)
  write_text(config, "format:\n  layout: bogus\n")
  assert_eq(run(["fmt", "--config", config, target]), 2)
  write_text(config, "format:\n  indent: 0\n")
  assert_eq(run(["fmt", "--config", config, target]), 2)
}

///|
test "cli: lint --fix strips a BOM before adding a marker and keeps directives" {
  let dir = scratch_dir()
  let bom = "\{dir}/bom-fix.yaml"
  write_text(bom, "\u{FEFF}a: 1\n")
  assert_eq(run(["lint", "--fix", bom]), 0)
  assert_eq(read_text(bom), "---\na: 1\n")
  assert_eq(run(["get", "a", bom]), 0)
  let tag = "\{dir}/tag-fix.yaml"
  let tagged = "%TAG !e! tag:example.com,2000:app/\n---\na: 1\n"
  write_text(tag, tagged)
  assert_eq(run(["lint", tag]), 0)
  assert_eq(run(["lint", "--fix", tag]), 0)
  assert_eq(read_text(tag), tagged)
}

///|
test "cli: --raw rejects a collection and accepts a scalar" {
  let dir = scratch_dir()
  let target = "\{dir}/raw.yaml"
  write_text(target, "---\nlist:\n  - a\nnum: 7\n")
  assert_eq(run(["get", "list", target, "--raw"]), 2)
  assert_eq(run(["get", "num", target, "--raw"]), 0)
}

///|
test "cli: flow layout keeps block scalar content and trailing comments" {
  let dir = scratch_dir()
  let literal = "\{dir}/flow-literal.yaml"
  let source = "literal: |\n  a\n  b\n"
  write_text(literal, source)
  assert_eq(run(["fmt", "-w", "--layout", "flow", literal]), 0)
  assert_eq(read_text(literal), source)
  let comments = "\{dir}/flow-comments.yaml"
  let with_comments = "a: |\n  # tail\n# tail\n"
  write_text(comments, with_comments)
  assert_eq(run(["fmt", "-w", "--layout", "flow", comments]), 0)
  assert_eq(read_text(comments), with_comments)
}

///|
test "cli: wildcard set and unset edit every matching child" {
  let dir = scratch_dir()
  let target = "\{dir}/wild.yaml"
  write_text(target, "---\nlist:\n  - x: 1\n  - x: 2\n")
  assert_eq(run(["set", "list[*].x", "9", target, "-i"]), 0)
  assert_eq(read_text(target), "---\nlist:\n  - x: 9\n  - x: 9\n")
  assert_eq(run(["unset", "list[*].x", target, "-i"]), 0)
  assert_eq(read_text(target), "---\nlist:\n  - {}\n  - {}\n")
}

///|
test "cli: quoted path keys reach keys with quotes and backslashes" {
  let dir = scratch_dir()
  let target = "\{dir}/quoted-path.yaml"
  write_text(target, "\"a\\\"b.c\\\\d\": ok\n")
  assert_eq(run(["get", "\"a\\\"b.c\\\\d\"", target]), 0)
}

///|
test "cli: fmt keeps multi-document comments without a phantom document" {
  let dir = scratch_dir()
  let target = "\{dir}/multi-comment.yaml"
  write_text(target, "---\n# before a\na: 1\n---\n# before b\nb: 2\n")
  assert_eq(run(["fmt", "-w", target]), 0)
  assert_eq(read_text(target), "---\n# before a\na: 1\n---\n# before b\nb: 2\n")
  assert_eq(run(["lint", "--min-severity", "warning", target]), 0)
}

///|
test "cli: edits refuse to leave an alias without its anchor" {
  let dir = scratch_dir()
  let target = "\{dir}/dangling.yaml"
  let source = "base: &b\n  x: 1\nref: *b\n"
  write_text(target, source)
  assert_eq(run(["unset", "base", target, "-i"]), 2)
  assert_eq(read_text(target), source)
  let nested = "\{dir}/dangling-nested.yaml"
  let nested_source = "base: &b\n  x: &c 1\nref: *c\n"
  write_text(nested, nested_source)
  assert_eq(run(["set", "base", "5", nested, "-i"]), 2)
  assert_eq(read_text(nested), nested_source)
}

///|
test "cli: sequence indexes are bounded and overflow is rejected" {
  let dir = scratch_dir()
  let target = "\{dir}/index-bound.yaml"
  write_text(target, "---\nlist: []\n")
  assert_eq(run(["set", "list[100001]", "1", target]), 2)
  assert_eq(run(["get", "list[999999999999999999]", target]), 2)
  assert_eq(run(["get", "list[100001]", target]), 1)
}

///|
test "cli: set quotes an unsafe new key and keeps sibling edits readable" {
  let dir = scratch_dir()
  let target = "\{dir}/new-key.yaml"
  write_text(target, "---\nbase: 1\n")
  assert_eq(run(["set", "root.\"a: b\"", "v", target, "-i"]), 0)
  assert_eq(run(["get", "root.\"a: b\"", target]), 0)
  assert_eq(run(["lint", "--min-severity", "warning", target]), 0)
}

///|
test "cli: config ignore and --exclude filter lint, fmt and check" {
  let dir = scratch_dir()
  let base = "\{dir}/ignore-cli"
  let project = "\{base}/project"
  ensure_cli_dir(base)
  ensure_cli_dir(project)
  ensure_cli_dir("\{project}/keep")
  ensure_cli_dir("\{project}/vendor")
  ensure_cli_dir("\{project}/sub")
  let config = "\{base}/ignore-config.yml"
  write_text(config, "ignore: |\n  vendor/\n  **/skip.yaml\n")
  write_text("\{project}/keep/ok.yaml", "---\nname: ok\n")
  write_text("\{project}/vendor/bad.yaml", "flag:    yes\n")
  write_text("\{project}/sub/skip.yaml", "flag:    yes\n")
  let schema = "\{base}/schema.yaml"
  write_text(
    schema, "type: object\nrequired: [name]\nproperties:\n  name:\n    type: string\n",
  )
  // Without the config the ignored files are real findings.
  assert_eq(run(["lint", project]), 1)
  assert_eq(run(["check", "--schema", schema, project]), 1)
  assert_eq(run(["fmt", "--check", project]), 1)
  // With config ignore patterns only the clean file remains.
  assert_eq(run(["lint", "--config", config, project]), 0)
  assert_eq(run(["check", "--config", config, "--schema", schema, project]), 0)
  assert_eq(run(["fmt", "--check", "--config", config, project]), 0)
  // --no-config disables the ignore patterns.
  assert_eq(run(["lint", "--config", config, "--no-config", project]), 1)
  // Repeatable CLI --exclude works relative to the working directory.
  assert_eq(
    run(["lint", "--exclude", "vendor/", "--exclude", "sub/", project]),
    0,
  )
  assert_eq(
    run(["fmt", "--check", "--exclude", "vendor/", "--exclude", "sub/", project]),
    0,
  )
  // Negation: `!keep.yaml` re-includes a file matched by an earlier pattern.
  let base2 = "\{dir}/ignore-negation"
  let project2 = "\{base2}/project"
  ensure_cli_dir(base2)
  ensure_cli_dir(project2)
  write_text("\{project2}/keep.yaml", "flag: yes\n")
  write_text("\{project2}/drop.yaml", "flag: yes\n")
  let reinclude = "\{base2}/reinclude.yml"
  write_text(reinclude, "ignore: |\n  *.yaml\n  !keep.yaml\n")
  let drop_all = "\{base2}/drop-all.yml"
  write_text(drop_all, "ignore: |\n  *.yaml\n")
  assert_eq(run(["lint", "--config", reinclude, project2]), 1)
  assert_eq(run(["lint", "--config", drop_all, project2]), 0)
}

///|
test "cli: unknown config keys and bad ignore values are rejected" {
  let dir = scratch_dir()
  let bad = "\{dir}/bad-keys.yml"
  write_text(bad, "rulez:\n  truthy: off\n")
  assert_eq(run(["lint", "--config", bad, "examples/deployment.yaml"]), 2)
  write_text(bad, "rules:\n  line-lenght: error\n")
  assert_eq(run(["lint", "--config", bad, "examples/deployment.yaml"]), 2)
  write_text(bad, "rules:\n  line-length:\n    maxx: 10\n")
  assert_eq(run(["lint", "--config", bad, "examples/deployment.yaml"]), 2)
  write_text(bad, "format:\n  indnet: 2\n")
  assert_eq(run(["fmt", "--config", bad, "examples/deployment.yaml"]), 2)
  write_text(bad, "ignore: 3\n")
  assert_eq(run(["lint", "--config", bad, "examples/deployment.yaml"]), 2)
  write_text(bad, "ignore:\n  - ''\n")
  assert_eq(run(["lint", "--config", bad, "examples/deployment.yaml"]), 2)
}

///|
test "cli: config discovery is per target in nested projects" {
  let dir = scratch_dir()
  let root = "\{dir}/monorepo"
  let pkg_a = "\{root}/pkg-a"
  let pkg_b = "\{root}/pkg-b"
  let deep = "\{pkg_b}/deep"
  let pkg_c = "\{root}/pkg-c"
  let broken = "\{root}/broken"
  ensure_cli_dir(root)
  ensure_cli_dir(pkg_a)
  ensure_cli_dir(pkg_b)
  ensure_cli_dir(deep)
  ensure_cli_dir(pkg_c)
  ensure_cli_dir(broken)
  // Remove format targets left by an earlier run before linting the tree.
  for stale in ["\{pkg_a}/fmt.yaml", "\{pkg_b}/fmt.yaml"] {
    if @fs.path_exists(stale) {
      @fs.remove_file(stale) catch {
        _ => ()
      }
    }
  }
  // pkg-a: truthy off, ignored.yaml ignored, double quotes + sorted format.
  write_text(
    "\{pkg_a}/yamlkit.yml",
    "rules:\n  truthy: off\nignore: |\n  ignored.yaml\nformat:\n  quotes: double\n  sort: true\n",
  )
  write_text("\{pkg_a}/flag.yaml", "---\nname: ok\nflag: yes\n")
  write_text("\{pkg_a}/ignored.yaml", "flag:    yes\n")
  // pkg-b: truthy reported, single quotes and no sorting; deep overrides rules.
  write_text(
    "\{pkg_b}/yamlkit.yml",
    "rules:\n  truthy: error\nformat:\n  quotes: single\n  sort: false\n",
  )
  write_text("\{pkg_b}/flag.yaml", "---\nflag: yes\n")
  write_text("\{deep}/yamlkit.yml", "rules:\n  truthy: off\n")
  write_text("\{deep}/flag.yaml", "---\nflag: yes\n")
  // pkg-c ignores its invalid-for-schema file.
  write_text(
    "\{pkg_c}/yamlkit.yml",
    "ignore: bad.yaml\nrules:\n  truthy: off\n",
  )
  write_text("\{pkg_c}/ok.yaml", "---\nname: ok\n")
  write_text("\{pkg_c}/bad.yaml", "---\nname: 3\n")
  write_text("\{broken}/yamlkit.yml", "rulez:\n  truthy: off\n")
  write_text("\{broken}/a.yaml", "---\na: 1\n")
  // Discovery starts from each target's directory, even from this cwd.
  assert_eq(run(["lint", "\{pkg_a}/flag.yaml"]), 0)
  assert_eq(run(["lint", pkg_a]), 0)
  assert_eq(run(["lint", "\{pkg_b}/flag.yaml"]), 1)
  assert_eq(run(["lint", "\{deep}/flag.yaml"]), 0)
  // One run, several configs: pkg-a and deep are clean, pkg-b is not.
  assert_eq(run(["lint", pkg_a, deep]), 0)
  assert_eq(run(["lint", pkg_a, pkg_b]), 1)
  // A broken config anywhere in the run fails with exit 2.
  assert_eq(run(["lint", pkg_a, broken]), 2)
  // Each file is formatted with the config nearest to it.
  write_text("\{pkg_a}/fmt.yaml", "b: hi\na: 1\n")
  write_text("\{pkg_b}/fmt.yaml", "b: hi\na: 1\n")
  assert_eq(run(["fmt", "-w", "\{pkg_a}/fmt.yaml", "\{pkg_b}/fmt.yaml"]), 0)
  assert_eq(read_text("\{pkg_a}/fmt.yaml"), "a: 1\nb: \"hi\"\n")
  assert_eq(read_text("\{pkg_b}/fmt.yaml"), "b: 'hi'\na: 1\n")
  // check uses the nearest config's ignore patterns.
  let schema = "\{root}/schema.yaml"
  write_text(
    schema, "type: object\nrequired: [name]\nproperties:\n  name:\n    type: string\n",
  )
  assert_eq(run(["check", "--schema", schema, pkg_c]), 0)
  assert_eq(run(["check", "--schema", schema, "--no-config", pkg_c]), 1)
}

///|
test "cli: fmt --debug-check guards semantic preservation" {
  assert_true(format_preserves_value("a: 1\n", "---\na: 1\n"))
  assert_false(format_preserves_value("a: 1\n", "a: 2\n"))
  assert_false(format_preserves_value("a: [1, 2]\n", "a: [1, 2, 3]\n"))
  assert_true(
    format_preserves_value(
      "base: &b\n  x: 1\nuse:\n  <<: *b\n", "base: &b\n  x: 1\nuse:\n  <<: *b\n",
    ),
  )
  assert_eq(
    run(["fmt", "--debug-check", "--check", "examples/deployment.yaml"]),
    0,
  )
  let dir = scratch_dir()
  let path = "\{dir}/debug-check.yaml"
  write_text(path, "b: 2\na: 1\n")
  assert_eq(run(["fmt", "-w", "--debug-check", "--sort", path]), 0)
  assert_eq(read_text(path), "a: 1\nb: 2\n")
}

///|
test "cli: verbatim tags and explicit-key comments work end to end" {
  let dir = scratch_dir()
  let tagged = "\{dir}/verbatim-tag.yaml"
  write_text(tagged, "!<tag:yaml.org,2002:str> foo : 1\n")
  assert_eq(run(["fmt", "--debug-check", "--no-config", tagged]), 0)
  assert_eq(run(["get", "foo", tagged, "--raw"]), 0)
  let explicit = "\{dir}/explicit-key-comment.yaml"
  write_text(explicit, "? # comment\n- seq1\n: # comment\n- seq2\n")
  assert_eq(
    run(["lint", "--no-config", "--min-severity", "error", explicit]),
    0,
  )
}

///|
test "cli: YAML merge keys are visible to get and check" {
  let dir = scratch_dir()
  let target = "\{dir}/merge-cli.yaml"
  write_text(target, "base: &b\n  port: 80\nservice:\n  <<: *b\n  name: web\n")
  let schema = "\{dir}/merge-cli-schema.yaml"
  write_text(
    schema, "type: object\nrequired: [service]\nproperties:\n  service:\n    type: object\n    required: [name, port]\n    properties:\n      name: { type: string }\n      port: { type: integer }\n",
  )
  assert_eq(run(["get", "service.port", target]), 0)
  assert_eq(run(["get", "service.missing", target]), 1)
  assert_eq(run(["check", "--schema", schema, target]), 0)
  // The literal mapping still writes the merge key and anchor unchanged.
  assert_true(read_text(target).contains("<<: *b"))
}

///|
test "cli: config files accept a UTF-8 BOM" {
  let dir = "\{scratch_dir()}/bom-config"
  ensure_cli_dir(dir)
  write_text("\{dir}/yamlkit.yml", "\u{FEFF}rules:\n  truthy: off\n")
  let target = "\{dir}/a.yaml"
  write_text(target, "---\nz: yes\n")
  assert_eq(run(["lint", target]), 0)
}

///|
test "cli: diff compares one document against a stream by position" {
  let one = parse_documents("---\na: 1\n")
  let stream = parse_documents("---\na: 1\n---\nb: 2\n")
  let ops = diff_nodes(diff_root(one, true), diff_root(stream, true))
  assert_eq(ops.length(), 1)
  match ops[0] {
    Added(path, _) => assert_eq(path, "[1]")
    _ => abort("expected an addition at [1]")
  }
}

///|
test "cli: check accepts a schema with a UTF-8 BOM" {
  let dir = "\{scratch_dir()}/bom-schema"
  ensure_cli_dir(dir)
  let schema = "\{dir}/schema.yaml"
  write_text(schema, "\u{FEFF}type: object\nrequired: [a]\n")
  let data = "\{dir}/data.yaml"
  write_text(data, "---\na: 1\n")
  assert_eq(run(["check", "--no-config", "--schema", schema, data]), 0)
}

///|
test "cli: rules and version reject stray arguments" {
  assert_eq(run(["rules", "extra"]), 2)
  assert_eq(run(["rules", "--help"]), 0)
}

///|
test "cli: mixed --ignore/--exclude keep command-line order" {
  let dir = "\{scratch_dir()}/ignore-order"
  ensure_cli_dir(dir)
  let target = "\{dir}/keep.yaml"
  write_text(target, "---\na: yes\n")
  assert_eq(
    run([
      "lint", "--no-config", "--exclude", "*.yaml", "--ignore", "!keep.yaml", target,
    ]),
    1,
  )
  assert_eq(
    run([
      "lint", "--no-config", "--ignore", "!keep.yaml", "--exclude", "*.yaml", target,
    ]),
    0,
  )
}

///|
test "cli: get rejects malformed path suffixes" {
  let dir = "\{scratch_dir()}/bad-path"
  ensure_cli_dir(dir)
  let target = "\{dir}/t.yaml"
  write_text(target, "---\na:\n  b: 1\n")
  assert_eq(run(["get", "\"a\"b", target]), 2)
  assert_eq(run(["get", "[\"a\"b]", target]), 2)
  assert_eq(run(["get", "a[0]b", target]), 2)
}

///|
test "cli: set quotes malformed and empty values" {
  let dir = "\{scratch_dir()}/set-quote"
  ensure_cli_dir(dir)
  let target = "\{dir}/t.yaml"
  write_text(target, "---\na: 1\n")
  assert_eq(run(["set", "b", "[unclosed", target, "-i"]), 0)
  assert_eq(run(["set", "c", "", target, "-i"]), 0)
  assert_eq(run(["lint", "--no-config", target]), 0)
  let text = read_text(target)
  assert_true(text.contains("\"[unclosed\""))
  assert_true(text.contains("c: \"\""))
}
