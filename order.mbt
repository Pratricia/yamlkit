// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Compare two strings the way a reader expects: character by character, and a
/// prefix sorts before the longer string.  MoonBit's `String::compare` orders
/// by length before content (`"b"` compares greater than `"aa"`), which would
/// sort `kind` before `apiVersion` and is not what a key order means.
pub fn compare_text(a : StringView, b : StringView) -> Int32 {
  let left : Array[Char] = []
  for c in a {
    left.push(c)
  }
  let right : Array[Char] = []
  for c in b {
    right.push(c)
  }
  let common = if left.length() < right.length() {
    left.length()
  } else {
    right.length()
  }
  let mut i = 0
  while i < common {
    if left[i] != right[i] {
      return if left[i] < right[i] { -1 } else { 1 }
    }
    i = i + 1
  }
  if left.length() < right.length() {
    -1
  } else if left.length() > right.length() {
    1
  } else {
    0
  }
}

///|
/// `a` sorts before or with `b`.
pub fn text_leq(a : StringView, b : StringView) -> Bool {
  compare_text(a, b) <= 0
}

///|
/// `a` sorts after `b`.
pub fn text_gt(a : StringView, b : StringView) -> Bool {
  compare_text(a, b) > 0
}
