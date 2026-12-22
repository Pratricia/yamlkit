// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
fn ensure_ignore_dir(path : String) -> Unit {
  if !@fs.path_exists(path) {
    @fs.create_dir(path) catch {
      _ => ()
    }
  }
}

///|
fn write_scratch(path : String, text : String) -> Unit {
  @fs.write_string_to_file(path, text) catch {
    @fs.IOError(message) => {
      println("write \{path}: \{message}")
      abort("write failed")
    }
  }
}

///|
test "paths: normalize, parent and relative" {
  assert_eq(normalize_path("a/./b//c/../d"), "a/b/d")
  assert_eq(normalize_path("C:\\proj\\x\\..\\y"), "C:/proj/y")
  assert_eq(normalize_path("/a/../../b"), "/b")
  assert_eq(normalize_path("./x"), "x")
  assert_eq(parent_dir("C:/a"), Some("C:/"))
  assert_true(parent_dir("C:/") is None)
  assert_true(parent_dir("/") is None)
  assert_eq(parent_dir("a/b"), Some("a"))
  assert_eq(parent_dir("a"), Some("."))
  assert_eq(relative_to("/proj", "/proj/src/a.yaml"), "src/a.yaml")
  assert_eq(relative_to("/proj", "/other/a.yaml"), "../other/a.yaml")
  assert_eq(relative_to("C:/proj", "C:/proj/a.yaml"), "a.yaml")
  assert_eq(relative_to("C:/a", "D:/b"), "D:/b")
}

///|
test "glob: star, double star, classes and anchors" {
  assert_true(glob_match("*.yaml", "a.yaml"))
  assert_false(glob_match("*.yaml", "a/b.yaml"))
  assert_true(glob_match("**/*.yaml", "a.yaml"))
  assert_true(glob_match("**/*.yaml", "a/b/c.yaml"))
  assert_true(glob_match("a/**/b.yaml", "a/b.yaml"))
  assert_true(glob_match("a/**/b.yaml", "a/x/y/b.yaml"))
  assert_false(glob_match("a/**/b.yaml", "a/x/y/c.yaml"))
  assert_true(glob_match("src/?.yaml", "src/a.yaml"))
  assert_false(glob_match("src/?.yaml", "src/ab.yaml"))
  assert_true(glob_match("file[0-9].yaml", "file5.yaml"))
  assert_false(glob_match("file[0-9].yaml", "filex.yaml"))
  assert_true(glob_match("[!a]*.yaml", "b.yaml"))
  assert_false(glob_match("[!a]*.yaml", "a.yaml"))
  assert_true(glob_match("vendor/**", "vendor/a/b.yaml"))
  assert_true(glob_match("[", "["))
}

///|
test "ignore: patterns, directories, anchoring and negation" {
  assert_true(is_ignored("vendor/bad.yaml", ["vendor/"]))
  assert_true(is_ignored("a/vendor/bad.yaml", ["vendor/"]))
  assert_false(is_ignored("vendorish/bad.yaml", ["vendor/"]))
  assert_true(is_ignored("a/foo.yaml", ["foo.yaml"]))
  assert_true(is_ignored("a/b/foo.yaml", ["*.yaml"]))
  assert_true(is_ignored("foo.yaml", ["/foo.yaml"]))
  assert_false(is_ignored("a/foo.yaml", ["/foo.yaml"]))
  assert_true(is_ignored("docs/a.yaml", ["docs/*.yaml"]))
  assert_false(is_ignored("x/docs/a.yaml", ["docs/*.yaml"]))
  assert_true(is_ignored("x/docs/a.yaml", ["**/docs/*.yaml"]))
  assert_false(is_ignored("a/keep.yaml", ["*.yaml", "!keep.yaml"]))
  assert_true(is_ignored("a/keep.yaml", ["*.yaml", "!keep.yaml", "keep.yaml"]))
  let config = "ignore: |\n  vendor/\n  !vendor/keep.yaml\nexclude:\n  - dist/\n  - '*.generated.yaml'\n"
  assert_true(config_error(config) is None)
  let patterns = ignore_patterns_from_yaml(config)
  assert_eq(patterns.length(), 4)
  assert_eq(patterns[0], "vendor/")
  assert_eq(patterns[1], "!vendor/keep.yaml")
  assert_eq(patterns[2], "dist/")
  assert_eq(patterns[3], "*.generated.yaml")
  assert_false(is_ignored("vendor/keep.yaml", patterns))
  assert_true(is_ignored("vendor/other.yaml", patterns))
  assert_true(is_ignored("x/dist/a.yaml", patterns))
}

///|
test "ignore: config validation rejects unknown keys and bad patterns" {
  assert_true(config_error("unknown-key: 1\n") is Some(_))
  assert_true(config_error("rules:\n  line-lenght: error\n") is Some(_))
  assert_true(config_error("rules:\n  line-length:\n    maxx: 10\n") is Some(_))
  assert_true(
    config_error("rules:\n  truthy:\n    check-keys: maybe\n") is Some(_),
  )
  assert_true(config_error("format:\n  indnet: 2\n") is Some(_))
  assert_true(config_error("ignore: 3\n") is Some(_))
  assert_true(config_error("ignore:\n  - ''\n") is Some(_))
  assert_true(config_error("exclude:\n  - 3\n") is Some(_))
  assert_true(
    config_error("max-line-length: 99999999999999999999\n") is Some(_),
  )
  assert_true(
    config_error("rules:\n  line-length:\n    max: 99999999999999999999\n")
    is Some(_),
  )
  assert_true(
    config_error(
      "max-line-length: 100\nrules:\n  trailing-spaces: error\n  line-length:\n    level: warning\n    max: 90\nformat:\n  indent: 2\n  sort: true\nignore: vendor/\n",
    )
    is None,
  )
}

///|
test "config: discovery walks up and prefers yamlkit.yml" {
  let base = ".test-tmp/discover-config-a"
  ensure_ignore_dir(".test-tmp")
  ensure_ignore_dir(base)
  ensure_ignore_dir("\{base}/b")
  ensure_ignore_dir("\{base}/b/c")
  write_scratch("\{base}/yamlkit.yml", "rules:\n  truthy: off\n")
  match discover_config_from("\{base}/b/c") {
    Some(path) =>
      assert_eq(normalize_path(path), normalize_path("\{base}/yamlkit.yml"))
    None => abort("config was not discovered")
  }
  // A closer config wins over a parent one, and dot-prefixed names work too.
  let closer = ".test-tmp/discover-config-b"
  ensure_ignore_dir(closer)
  ensure_ignore_dir("\{closer}/x")
  ensure_ignore_dir("\{closer}/x/y")
  write_scratch("\{closer}/yamlkit.yml", "rules:\n  truthy: off\n")
  write_scratch("\{closer}/x/.yamlkit.yaml", "rules:\n  truthy: off\n")
  match discover_config_from("\{closer}/x/y") {
    Some(path) =>
      assert_eq(
        normalize_path(path),
        normalize_path("\{closer}/x/.yamlkit.yaml"),
      )
    None => abort("nearest config was not discovered")
  }
}
