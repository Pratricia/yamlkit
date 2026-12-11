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
