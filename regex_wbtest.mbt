// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
fn re(pattern : String, text : String) -> Bool {
  match compile_regex(pattern) {
    Some(program) => regex_matches(program, text)
    None => abort("pattern did not compile: \{pattern}")
  }
}

///|
test "regex: literals, anchors and search" {
  assert_true(re("^[a-z0-9-]+$", "web-01"))
  assert_false(re("^[a-z0-9-]+$", "Web"))
  assert_false(re("^[a-z0-9-]+$", "web_01"))
  assert_true(re("foo", "xxfooyy"))
  assert_false(re("^foo$", "xfoo"))
  assert_false(re("^foo$", "foox"))
  assert_true(re("^foo$", "foo"))
  assert_true(re("^$", ""))
  assert_false(re("^$", "x"))
  assert_true(re("bar", "foo\nbar"))
  assert_true(re("^a|b$", "ax"))
  assert_true(re("^a|b$", "xb"))
  assert_false(re("^a|b$", "xax"))
}

///|
test "regex: character classes and escapes" {
  assert_true(re("^[^0-9]+$", "abc"))
  assert_false(re("^[^0-9]+$", "a1c"))
  assert_true(re("\\d+", "abc123"))
  assert_false(re("^\\d+$", "12a"))
  assert_true(re("^\\w+$", "a_B9"))
  assert_false(re("^\\w+$", "a-b"))
  assert_true(re("^\\s+$", " \t\n"))
  assert_true(re("^a\\.b$", "a.b"))
  assert_false(re("^a\\.b$", "axb"))
  assert_true(re("^[a-c]+$", "abc"))
  assert_false(re("^[a-c]+$", "abd"))
  assert_true(re("^[-a]+$", "-a-"))
  assert_true(re("^[a-]+$", "a--"))
  assert_true(re("^[]]+$", "]]"))
  assert_true(re("^\\.$", "."))
  assert_true(compile_regex("[c-a]") is None)
}

///|
test "regex: groups, alternation and quantifiers" {
  assert_true(re("^(ab|cd)+$", "abcdab"))
  assert_false(re("^(ab|cd)+$", "abce"))
  assert_true(re("^(?:https?://)?example\\.com$", "https://example.com"))
  assert_true(re("^(?:https?://)?example\\.com$", "example.com"))
  assert_false(re("^(?:https?://)?example\\.com$", "ftp://example.com"))
  assert_true(re("^a{2,3}$", "aa"))
  assert_true(re("^a{2,3}$", "aaa"))
  assert_false(re("^a{2,3}$", "a"))
  assert_false(re("^a{2,3}$", "aaaa"))
  assert_true(re("^a{2,}$", "aaaaa"))
  assert_false(re("^a{2,}$", "a"))
  assert_true(re("^a{3}$", "aaa"))
  assert_false(re("^a{3}$", "aa"))
  assert_true(re("^a+?b$", "aaab"))
  assert_true(re("^colou?r$", "color"))
  assert_true(re("^colou?r$", "colour"))
  assert_true(re("^(a*)*$", "aaaa"))
  assert_true(re("^.$", "x"))
  assert_false(re("^.$", "\n"))
  assert_false(re("^.{3}$", "a\nb"))
  assert_true(re("^a{foo}$", "a{foo}"))
}

///|
test "regex: invalid patterns are rejected and hostile ones stay fast" {
  assert_true(compile_regex("(") is None)
  assert_true(compile_regex("[a") is None)
  assert_true(compile_regex("a{5,2}") is None)
  assert_true(compile_regex("\\") is None)
  assert_true(compile_regex("(?=x)") is None)
  assert_true(compile_regex("\\1") is None)
  assert_true(compile_regex("\\b") is None)
  assert_true(compile_regex("\\x41") is None)
  assert_true(compile_regex("\\p{L}") is None)
  assert_true(compile_regex("\\k<x>") is None)
  assert_true(compile_regex("a{1001}") is None)
  assert_true(compile_regex("(a{1000}){1000}") is None)
  // Classic catastrophic-backtracking shapes finish because the NFA tracks a
  // set of states instead of exploring every path.
  let long = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  assert_false(re("^(a+)+$", long + "b"))
  assert_false(re("^(a|aa)*$", long + "b"))
  assert_true(re("^(a+)+$", long))
}
