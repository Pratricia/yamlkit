// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Split text into lines without their line break.  A trailing newline does
/// not add an empty last line; `\r` is kept so a CRLF file differs from an LF
/// one and the diff tells the truth about what a rewrite will change.
fn diff_lines(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let chars = chars_of(text)
  for c in chars {
    if c == '\n' {
      out.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  if buf.to_string().length() > 0 {
    out.push(buf.to_string())
  }
  out
}

///|
/// One line of an edit script.  `old_no` is the 1-based line in the old text
/// (0 for an addition) and `new_no` the 1-based line in the new text (0 for a
/// deletion).
priv struct LineOp {
  tag : Char
  text : String
  old_no : Int32
  new_no : Int32
}

///|
/// Longest-common-subsequence edit script.  A full table is used up to four
/// million cells; past that the two texts are treated as a whole-file
/// replacement, which is still a valid diff.
fn diff_ops(
  old_lines : Array[String],
  new_lines : Array[String],
) -> Array[LineOp] {
  let n = old_lines.length()
  let m = new_lines.length()
  let ops : Array[LineOp] = []
  if n * m > 4_000_000 {
    for i in 0..<n {
      ops.push({ tag: '-', text: old_lines[i], old_no: i + 1, new_no: 0, })
    }
    for j in 0..<m {
      ops.push({ tag: '+', text: new_lines[j], old_no: 0, new_no: j + 1, })
    }
    return ops
  }
  let cols = m + 1
  let dp : Array[Int32] = Array::make((n + 1) * cols, 0)
  let mut i = n - 1
  while i >= 0 {
    let mut j = m - 1
    while j >= 0 {
      if old_lines[i] == new_lines[j] {
        dp[i * cols + j] = dp[(i + 1) * cols + j + 1] + 1
      } else {
        let down = dp[(i + 1) * cols + j]
        let right = dp[i * cols + j + 1]
        dp[i * cols + j] = if down >= right { down } else { right }
      }
      j = j - 1
    }
    i = i - 1
  }
  let mut x = 0
  let mut y = 0
  while x < n && y < m {
    if old_lines[x] == new_lines[y] {
      ops.push({ tag: ' ', text: old_lines[x], old_no: x + 1, new_no: y + 1, })
      x = x + 1
      y = y + 1
    } else if dp[(x + 1) * cols + y] >= dp[x * cols + y + 1] {
      ops.push({ tag: '-', text: old_lines[x], old_no: x + 1, new_no: 0, })
      x = x + 1
    } else {
      ops.push({ tag: '+', text: new_lines[y], old_no: 0, new_no: y + 1, })
      y = y + 1
    }
  }
  while x < n {
    ops.push({ tag: '-', text: old_lines[x], old_no: x + 1, new_no: 0, })
    x = x + 1
  }
  while y < m {
    ops.push({ tag: '+', text: new_lines[y], old_no: 0, new_no: y + 1, })
    y = y + 1
  }
  ops
}

///|
/// A unified diff between two texts, with three lines of context and the
/// usual `--- a/path` / `+++ b/path` header.  Empty when the texts are equal.
/// This is what `yamlkit fmt --diff` prints.
pub fn unified_diff(
  old_text : String,
  new_text : String,
  path : String,
) -> String {
  if old_text == new_text {
    return ""
  }
  let old_lines = diff_lines(old_text)
  let new_lines = diff_lines(new_text)
  let old_nl = old_text.has_suffix("\n")
  let new_nl = new_text.has_suffix("\n")
  let n = old_lines.length()
  let m = new_lines.length()
  let ops = diff_ops(old_lines, new_lines)
  let mut has_change = false
  for op in ops {
    if op.tag != ' ' {
      has_change = true
    }
  }
  if !has_change {
    // The only difference is the trailing newline.  Mark the last line as
    // replaced so the diff shows the missing-newline marker instead of
    // staying empty.
    if ops.length() > 0 && old_nl != new_nl {
      let last = ops.length() - 1
      let text = ops[last].text
      ops[last] = { tag: '-', text, old_no: n, new_no: 0, }
      ops.push({ tag: '+', text, old_no: 0, new_no: m, })
    } else {
      return ""
    }
  }
  // Group changed lines into hunks; two changes share a hunk when their
  // context ranges touch.
  let hunks : Array[(Int32, Int32)] = []
  for idx in 0..<ops.length() {
    if ops[idx].tag != ' ' {
      let s = if idx > 3 { idx - 3 } else { 0 }
      let e = if idx + 4 < ops.length() { idx + 4 } else { ops.length() }
      if hunks.length() == 0 {
        hunks.push((s, e))
      } else {
        let (ps, pe) = hunks[hunks.length() - 1]
        if s > pe {
          hunks.push((s, e))
        } else if e > pe {
          hunks[hunks.length() - 1] = (ps, e)
        }
      }
    }
  }
  let buf = StringBuilder()
  buf.write_string("--- a/" + path + "\n")
  buf.write_string("+++ b/" + path + "\n")
  for hunk in hunks {
    let (s, e) = hunk
    let mut old_count = 0
    let mut new_count = 0
    let mut old_before = 0
    let mut new_before = 0
    for k in 0..<s {
      if ops[k].old_no > 0 {
        old_before = ops[k].old_no
      }
      if ops[k].new_no > 0 {
        new_before = ops[k].new_no
      }
    }
    let mut old_start = 0
    let mut new_start = 0
    let mut first_old = true
    let mut first_new = true
    for k in s..<e {
      let op = ops[k]
      if op.tag != '+' {
        old_count = old_count + 1
        if first_old {
          old_start = op.old_no
          first_old = false
        }
      }
      if op.tag != '-' {
        new_count = new_count + 1
        if first_new {
          new_start = op.new_no
          first_new = false
        }
      }
    }
    if old_count == 0 {
      old_start = old_before
    }
    if new_count == 0 {
      new_start = new_before
    }
    buf.write_string(
      "@@ -\{old_start},\{old_count} +\{new_start},\{new_count} @@\n",
    )
    for k in s..<e {
      let op = ops[k]
      buf.write_char(op.tag)
      buf.write_string(op.text)
      buf.write_char('\n')
      let old_missing = op.tag != '+' && op.old_no == n && !old_nl
      let new_missing = op.tag != '-' && op.new_no == m && !new_nl
      // A context line that ends both files without a newline needs one
      // marker, not one for each side.
      if old_missing || new_missing {
        buf.write_string("\\ No newline at end of file\n")
      }
    }
  }
  buf.to_string()
}
