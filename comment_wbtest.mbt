// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
test "comment: block scalar scanner handles headers and ignores plain pipes" {
  let lines = block_scalar_lines("key: |\n  a: |\n  text\nnext: 1\n")
  assert_false(lines.contains(1))
  assert_true(lines.contains(2))
  assert_true(lines.contains(3))
  assert_false(lines.contains(4))
  let tagged = block_scalar_lines("key: !foo |\n  text\n")
  assert_true(tagged.contains(2))
  let anchored = block_scalar_lines("key: &a >-\n  text\n")
  assert_true(anchored.contains(2))
  let root = block_scalar_lines("--- |\n  root\n")
  assert_true(root.contains(2))
  let plain = block_scalar_lines("key: a |\nnext: 1\n")
  assert_false(plain.contains(2))
  assert_eq(plain.length(), 0)
  let explicit = block_scalar_lines(
    "key: |2-\n    indented\n    text\nnext: 1\n",
  )
  assert_true(explicit.contains(2))
  assert_true(explicit.contains(3))
  assert_false(explicit.contains(4))
  let folded = block_scalar_lines("key: >\n  line one\n  line two\nnext: 2\n")
  assert_true(folded.contains(2))
  assert_true(folded.contains(3))
  assert_false(folded.contains(4))
  // A header-looking line inside a block scalar is content, not a new header.
  let nested = block_scalar_lines("script: |\n  key: |\n  more\nnext: 1\n")
  assert_true(nested.contains(2))
  assert_true(nested.contains(3))
  assert_false(nested.contains(4))
}

///|
test "comment: parser-safe copy masks tags and comments without shifting columns" {
  let source = "!<tag:yaml.org,2002:str> foo : 1 # note\n"
  let safe = parser_safe_source(source, block_scalar_lines(source))
  assert_eq(safe.length(), source.length())
  assert_true(safe.has_prefix("!x"))
  assert_true(safe.contains("# note"))
  assert_true(safe.has_suffix("\n"))
  let question = "? # comment\n- seq1\n"
  let safe_question = parser_safe_source(question, block_scalar_lines(question))
  assert_eq(safe_question.length(), question.length())
  assert_false(safe_question.contains("#"))
  assert_true(safe_question.contains("- seq1"))
  // Block scalar content and quoted scalars are left exactly as written.
  let block = "key: |\n  !<x> # keep\n"
  let safe_block = parser_safe_source(block, block_scalar_lines(block))
  assert_eq(safe_block, block)
  let quoted = "a: \"!<x> # q\"\n"
  let safe_quoted = parser_safe_source(quoted, block_scalar_lines(quoted))
  assert_eq(safe_quoted, quoted)
  // CRLF is normalised before this pass by the caller; no trailing newline is
  // preserved when the source has none.
  let no_newline = "a: 1 # x"
  let safe_no_newline = parser_safe_source(
    no_newline,
    block_scalar_lines(no_newline),
  )
  assert_false(safe_no_newline.has_suffix("\n"))
  assert_eq(safe_no_newline.length(), no_newline.length())
}

///|
test "conformance: verbatim tags and explicit-key comments do not crash" {
  let source = "!<tag:yaml.org,2002:str> foo :\n  !<!bar> baz\n"
  let docs = parse_documents(source)
  let formatted = format_source(source, default_style())
  assert_eq(
    to_json_text(resolve_aliases(parse_documents(formatted)[0]), 2),
    to_json_text(resolve_aliases(docs[0]), 2),
  )
  let (diags, _) = lint_source(LintConfig::new(), "tag.yaml", source)
  let mut parse_errors = 0
  for d in diags {
    if d.rule == "parse-error" {
      parse_errors = parse_errors + 1
    }
  }
  assert_eq(parse_errors, 0)
  let explicit = "? # comment\n- seq1\n: # comment\n- seq2\n"
  let (diags2, _) = lint_source(LintConfig::new(), "explicit.yaml", explicit)
  parse_errors = 0
  for d in diags2 {
    if d.rule == "parse-error" {
      parse_errors = parse_errors + 1
    }
  }
  assert_eq(parse_errors, 0)
}
