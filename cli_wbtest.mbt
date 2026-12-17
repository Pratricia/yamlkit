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
    "---\nserver:\n  port: 9090\n  tls:\n    enabled: true\nlogging:\n  {}\n",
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
