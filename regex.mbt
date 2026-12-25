// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// A small regular-expression engine for the JSON Schema `pattern` and
/// `patternProperties` keywords.
///
/// It supports the common subset used in configuration schemas: literals,
/// `.`, `^`/`$`, character classes and ranges, `\d`/`\w`/`\s` (and negated
/// forms), escapes, groups `(...)` / `(?:...)`, alternation `|`, and the
/// quantifiers `*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}` (a trailing `?` for a
/// lazy quantifier is accepted but does not change whether a match exists).
///
/// Patterns are compiled to a Thompson NFA and simulated with a set of active
/// states, so matching is linear in the text length and cannot backtrack
/// exponentially on hostile patterns. Quantifier bounds and program size are
/// capped so a schema cannot make compilation allocate without limit.

///|
priv enum ReNode {
  ReEmpty
  ReLiteral(Char)
  ReAny
  ReClass(Array[(Char, Char)], Bool)
  ReStart
  ReEnd
  ReConcat(Array[ReNode])
  ReAlt(Array[ReNode])
  ReRepeat(ReNode, Int32, Int32)
}

///|
/// One compiled instruction. Index 0 is always `RMatch`.
priv enum ReInst {
  RMatch
  RChar(Char, Int32)
  RAny(Int32)
  RClass(Array[(Char, Char)], Bool, Int32)
  RSplit(Int32, Int32)
  RJump(Int32)
  RStart(Int32)
  REnd(Int32)
}

///|
priv struct RegexProgram {
  insts : Array[ReInst]
  start : Int32
}

///|
priv struct RegexParser {
  chars : Array[Char]
  mut pos : Int32
  mut failed : Bool
}

///|
fn RegexParser::new(pattern : String) -> RegexParser {
  { chars: chars_of(pattern), pos: 0, failed: false, }
}

///|
fn RegexParser::peek(self : RegexParser) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn RegexParser::peek_at(self : RegexParser, offset : Int32) -> Char? {
  let index = self.pos + offset
  if index >= 0 && index < self.chars.length() {
    Some(self.chars[index])
  } else {
    None
  }
}

///|
fn digit_ranges() -> Array[(Char, Char)] {
  [('0', '9')]
}

///|
fn word_ranges() -> Array[(Char, Char)] {
  [('A', 'Z'), ('a', 'z'), ('0', '9'), ('_', '_')]
}

///|
fn space_ranges() -> Array[(Char, Char)] {
  [
    (' ', ' '),
    ('\t', '\t'),
    ('\n', '\n'),
    ('\r', '\r'),
    ('\u{000B}', '\u{000B}'),
    ('\u{000C}', '\u{000C}'),
  ]
}

///|
fn regex_escape_char(c : Char) -> Char? {
  match c {
    'n' => Some('\n')
    'r' => Some('\r')
    't' => Some('\t')
    'f' => Some('\u{000C}')
    'v' => Some('\u{000B}')
    _ => None
  }
}

///|
/// Parse one escape sequence after the backslash has been consumed.  Returns
/// the ranges it matches together with whether it is a single literal char.
fn regex_parse_escape_ranges(parser : RegexParser) -> Array[(Char, Char)] {
  match parser.peek() {
    None => {
      parser.failed = true
      []
    }
    Some(c) => {
      parser.pos = parser.pos + 1
      match c {
        'd' => digit_ranges()
        'D' => [('\u{0000}', '/'), (':', '\u{10FFFF}')]
        'w' => word_ranges()
        'W' =>
          [
            ('\u{0000}', '/'),
            (':', '@'),
            ('[', '^'),
            ('`', '`'),
            ('{', '\u{10FFFF}'),
          ]
        's' => space_ranges()
        'S' =>
          [
            ('\u{0000}', '\u{0008}'),
            ('\u{000E}', '\u{001F}'),
            ('!', '\u{10FFFF}'),
          ]
        _ =>
          match regex_escape_char(c) {
            Some(literal) => [(literal, literal)]
            None =>
              // Escaped punctuation is a literal.  Escaped ASCII letters
              // and digits are regex features outside this subset (`\b`,
              // `\1`, `\xNN`, `\p{...}`, ...), not literal letters: silently
              // treating them as literals would match the wrong text.
              if c.is_ascii_alphabetic() || (c >= '0' && c <= '9') {
                parser.failed = true
                []
              } else {
                [(c, c)]
              }
          }
      }
    }
  }
}

///|
fn regex_parse_class(parser : RegexParser) -> ReNode {
  parser.pos = parser.pos + 1
  let mut negated = false
  match parser.peek() {
    Some('^') => {
      negated = true
      parser.pos = parser.pos + 1
    }
    _ => ()
  }
  let ranges : Array[(Char, Char)] = []
  let mut first = true
  while true {
    match parser.peek() {
      None => {
        parser.failed = true
        return ReEmpty
      }
      Some(']') =>
        if first {
          ranges.push((']', ']'))
          parser.pos = parser.pos + 1
          first = false
        } else {
          parser.pos = parser.pos + 1
          break
        }
      Some('\\') => {
        first = false
        parser.pos = parser.pos + 1
        let element = regex_parse_escape_ranges(parser)
        if parser.failed {
          return ReEmpty
        }
        push_class_ranges(parser, ranges, element)
      }
      Some(c) => {
        first = false
        parser.pos = parser.pos + 1
        // A `-` at the start or just before `]` is an ordinary character.
        if c == '-' && (ranges.length() == 0 || parser.peek() == Some(']')) {
          ranges.push((c, c))
        } else if parser.peek() == Some('-') &&
          parser.peek_at(1) != Some(']') &&
          parser.peek_at(1) != None {
          parser.pos = parser.pos + 1
          match parser.peek() {
            Some('\\') => {
              parser.pos = parser.pos + 1
              let second = regex_parse_escape_ranges(parser)
              if parser.failed {
                return ReEmpty
              }
              if second.length() == 1 && second[0].0 == second[0].1 {
                if c > second[0].0 {
                  parser.failed = true
                  return ReEmpty
                }
                ranges.push((c, second[0].0))
              } else {
                ranges.push((c, c))
                ranges.push(('-', '-'))
                for r in second {
                  ranges.push(r)
                }
              }
            }
            Some(next) => {
              parser.pos = parser.pos + 1
              if c > next {
                parser.failed = true
                return ReEmpty
              }
              ranges.push((c, next))
            }
            None => {
              parser.failed = true
              return ReEmpty
            }
          }
        } else {
          ranges.push((c, c))
        }
      }
    }
  }
  ReClass(ranges, negated)
}

///|
fn push_class_ranges(
  parser : RegexParser,
  ranges : Array[(Char, Char)],
  element : Array[(Char, Char)],
) -> Unit {
  if element.length() == 1 &&
    element[0].0 == element[0].1 &&
    parser.peek() == Some('-') &&
    parser.peek_at(1) != Some(']') &&
    parser.peek_at(1) != None {
    parser.pos = parser.pos + 1
    let start = element[0].0
    match parser.peek() {
      Some('\\') => {
        parser.pos = parser.pos + 1
        let second = regex_parse_escape_ranges(parser)
        if parser.failed {
          return
        }
        if second.length() == 1 && second[0].0 == second[0].1 {
          if start > second[0].0 {
            parser.failed = true
          } else {
            ranges.push((start, second[0].0))
          }
        } else {
          ranges.push((start, start))
          ranges.push(('-', '-'))
          for r in second {
            ranges.push(r)
          }
        }
      }
      Some(next) => {
        parser.pos = parser.pos + 1
        if start > next {
          parser.failed = true
        } else {
          ranges.push((start, next))
        }
      }
      None => parser.failed = true
    }
  } else {
    for range in element {
      ranges.push(range)
    }
  }
}

///|
fn regex_parse_atom(parser : RegexParser) -> ReNode {
  match parser.peek() {
    None => ReEmpty
    Some('(') => {
      parser.pos = parser.pos + 1
      match parser.peek() {
        Some('?') =>
          if parser.peek_at(1) == Some(':') {
            parser.pos = parser.pos + 2
          } else {
            // Lookarounds, named groups and flags are outside the subset.
            parser.failed = true
            return ReEmpty
          }
        _ => ()
      }
      let inner = regex_parse_alt(parser)
      match parser.peek() {
        Some(')') => parser.pos = parser.pos + 1
        _ => {
          parser.failed = true
          return ReEmpty
        }
      }
      inner
    }
    Some('[') => regex_parse_class(parser)
    Some('.') => {
      parser.pos = parser.pos + 1
      ReAny
    }
    Some('^') => {
      parser.pos = parser.pos + 1
      ReStart
    }
    Some('$') => {
      parser.pos = parser.pos + 1
      ReEnd
    }
    Some('\\') => {
      parser.pos = parser.pos + 1
      let ranges = regex_parse_escape_ranges(parser)
      if parser.failed {
        return ReEmpty
      }
      if ranges.length() == 1 && ranges[0].0 == ranges[0].1 {
        ReLiteral(ranges[0].0)
      } else {
        ReClass(ranges, false)
      }
    }
    Some('*') | Some('+') | Some('?') => {
      parser.failed = true
      ReEmpty
    }
    Some(c) => {
      parser.pos = parser.pos + 1
      ReLiteral(c)
    }
  }
}

///|
fn regex_parse_number(parser : RegexParser) -> (Int32, Bool, Bool) {
  let mut value = 0
  let mut digits = 0
  let mut too_large = false
  while true {
    match parser.peek() {
      Some(c) =>
        if c >= '0' && c <= '9' {
          parser.pos = parser.pos + 1
          digits = digits + 1
          value = value * 10 + (c.to_int() - '0'.to_int())
          if value > 1000 {
            too_large = true
          }
        } else {
          break
        }
      None => break
    }
  }
  (value, digits > 0, too_large)
}

///|
fn regex_parse_repeat(parser : RegexParser) -> ReNode {
  let atom = regex_parse_atom(parser)
  if parser.failed {
    return atom
  }
  match parser.peek() {
    Some('*') => {
      parser.pos = parser.pos + 1
      if parser.peek() == Some('?') {
        parser.pos = parser.pos + 1
      }
      ReRepeat(atom, 0, -1)
    }
    Some('+') => {
      parser.pos = parser.pos + 1
      if parser.peek() == Some('?') {
        parser.pos = parser.pos + 1
      }
      ReRepeat(atom, 1, -1)
    }
    Some('?') => {
      parser.pos = parser.pos + 1
      if parser.peek() == Some('?') {
        parser.pos = parser.pos + 1
      }
      ReRepeat(atom, 0, 1)
    }
    Some('{') => {
      let saved = parser.pos
      parser.pos = parser.pos + 1
      let (min_count, has_min, min_large) = regex_parse_number(parser)
      if !has_min {
        parser.pos = saved
        return atom
      }
      if min_large {
        parser.failed = true
        return ReEmpty
      }
      match parser.peek() {
        Some('}') => {
          parser.pos = parser.pos + 1
          if parser.peek() == Some('?') {
            parser.pos = parser.pos + 1
          }
          ReRepeat(atom, min_count, min_count)
        }
        Some(',') => {
          parser.pos = parser.pos + 1
          match parser.peek() {
            Some('}') => {
              parser.pos = parser.pos + 1
              if parser.peek() == Some('?') {
                parser.pos = parser.pos + 1
              }
              ReRepeat(atom, min_count, -1)
            }
            _ => {
              let (max_count, has_max, max_large) = regex_parse_number(parser)
              if !has_max || parser.peek() != Some('}') {
                parser.pos = saved
                return atom
              }
              if max_large {
                parser.failed = true
                return ReEmpty
              }
              parser.pos = parser.pos + 1
              if parser.peek() == Some('?') {
                parser.pos = parser.pos + 1
              }
              if max_count < min_count {
                parser.failed = true
                return ReEmpty
              }
              ReRepeat(atom, min_count, max_count)
            }
          }
        }
        _ => {
          parser.pos = saved
          atom
        }
      }
    }
    _ => atom
  }
}

///|
fn regex_parse_concat(parser : RegexParser) -> ReNode {
  let parts : Array[ReNode] = []
  while !parser.failed {
    match parser.peek() {
      None => break
      Some('|') => break
      Some(')') => break
      _ => parts.push(regex_parse_repeat(parser))
    }
  }
  if parts.length() == 0 {
    ReEmpty
  } else if parts.length() == 1 {
    parts[0]
  } else {
    ReConcat(parts)
  }
}

///|
fn regex_parse_alt(parser : RegexParser) -> ReNode {
  let options : Array[ReNode] = [regex_parse_concat(parser)]
  while !parser.failed && parser.peek() == Some('|') {
    parser.pos = parser.pos + 1
    options.push(regex_parse_concat(parser))
  }
  if options.length() == 1 {
    options[0]
  } else {
    ReAlt(options)
  }
}

///|
priv struct RegexCompiler {
  prog : Array[ReInst]
  mut overflow : Bool
}

///|
fn regex_emit(comp : RegexCompiler, inst : ReInst) -> Int32 {
  if comp.prog.length() >= 50_000 {
    comp.overflow = true
    return 0
  }
  comp.prog.push(inst)
  comp.prog.length() - 1
}

///|
fn regex_compile_node(
  node : ReNode,
  comp : RegexCompiler,
  next : Int32,
) -> Int32 {
  if comp.overflow {
    return next
  }
  match node {
    ReEmpty => next
    ReLiteral(c) => regex_emit(comp, RChar(c, next))
    ReAny => regex_emit(comp, RAny(next))
    ReClass(ranges, negated) => regex_emit(comp, RClass(ranges, negated, next))
    ReStart => regex_emit(comp, RStart(next))
    ReEnd => regex_emit(comp, REnd(next))
    ReConcat(parts) => {
      let mut pc = next
      let mut i = parts.length() - 1
      while i >= 0 {
        pc = regex_compile_node(parts[i], comp, pc)
        i = i - 1
      }
      pc
    }
    ReAlt(options) => {
      if options.length() == 0 {
        return next
      }
      let starts : Array[Int32] = []
      for option in options {
        starts.push(regex_compile_node(option, comp, next))
      }
      let mut pc = starts[starts.length() - 1]
      let mut i = starts.length() - 2
      while i >= 0 {
        pc = regex_emit(comp, RSplit(starts[i], pc))
        i = i - 1
      }
      pc
    }
    ReRepeat(inner, min_count, max_count) => {
      let mut pc = next
      if max_count < 0 {
        let split_index = regex_emit(comp, RJump(0))
        if comp.overflow {
          return next
        }
        let body = regex_compile_node(inner, comp, split_index)
        if comp.overflow {
          return next
        }
        comp.prog[split_index] = RSplit(body, pc)
        pc = split_index
      } else {
        let mut optional = max_count - min_count
        while optional > 0 && !comp.overflow {
          let body = regex_compile_node(inner, comp, pc)
          if comp.overflow {
            return next
          }
          pc = regex_emit(comp, RSplit(body, pc))
          optional = optional - 1
        }
      }
      let mut mandatory = min_count
      while mandatory > 0 && !comp.overflow {
        pc = regex_compile_node(inner, comp, pc)
        mandatory = mandatory - 1
      }
      pc
    }
  }
}

///|
/// Compile a pattern, or `None` when it uses unsupported syntax, has an
/// unbalanced group/class, an inverted range, or exceeds the size limits.
fn compile_regex(pattern : String) -> RegexProgram? {
  let parser = RegexParser::new(pattern)
  let ast = regex_parse_alt(parser)
  if parser.failed || parser.pos != parser.chars.length() {
    return None
  }
  let comp : RegexCompiler = { prog: [RMatch], overflow: false, }
  let start = regex_compile_node(ast, comp, 0)
  if comp.overflow {
    return None
  }
  Some({ insts: comp.prog, start, })
}

///|
fn regex_char_in_class(
  c : Char,
  ranges : Array[(Char, Char)],
  negated : Bool,
) -> Bool {
  let mut hit = false
  for range in ranges {
    if c >= range.0 && c <= range.1 {
      hit = true
      break
    }
  }
  if negated {
    !hit
  } else {
    hit
  }
}

///|
fn regex_bool_array(size : Int32) -> Array[Bool] {
  let out : Array[Bool] = []
  for _i in 0..<size {
    out.push(false)
  }
  out
}

///|
/// Add `start_pc` and its epsilon closure at `pos` to `states`, marking
/// visited instruction indices in `seen` so epsilon cycles terminate.
fn regex_add_state(
  insts : Array[ReInst],
  start_pc : Int32,
  pos : Int32,
  length : Int32,
  seen : Array[Bool],
  states : Array[Int32],
) -> Unit {
  let stack : Array[Int32] = [start_pc]
  while stack.length() > 0 {
    let pc = stack.pop().unwrap()
    if pc < 0 || pc >= insts.length() || seen[pc] {
      continue
    }
    seen[pc] = true
    match insts[pc] {
      RSplit(a, b) => {
        stack.push(a)
        stack.push(b)
      }
      RJump(next) => stack.push(next)
      RStart(next) => if pos == 0 { stack.push(next) }
      REnd(next) => if pos == length { stack.push(next) }
      _ => states.push(pc)
    }
  }
}

///|
fn regex_states_have_match(
  insts : Array[ReInst],
  states : Array[Int32],
) -> Bool {
  for pc in states {
    match insts[pc] {
      RMatch => return true
      _ => ()
    }
  }
  false
}

///|
/// Whether `text` contains a match for `program`.  Unanchored search is
/// modeled by injecting the start state at every text position, and active
/// states are advanced as a set, so the work is O(len(text) * program size).
fn regex_matches(program : RegexProgram, text : String) -> Bool {
  let insts = program.insts
  let total = insts.length()
  let chars = chars_of(text)
  let length = chars.length()
  let states : Array[Int32] = []
  let seen = regex_bool_array(total)
  regex_add_state(insts, program.start, 0, length, seen, states)
  if regex_states_have_match(insts, states) {
    return true
  }
  for i in 0..<length {
    let c = chars[i]
    let next_states : Array[Int32] = []
    let next_seen = regex_bool_array(total)
    // A new match may start after any character.
    regex_add_state(insts, program.start, i + 1, length, next_seen, next_states)
    for pc in states {
      match insts[pc] {
        RChar(expected, target) =>
          if c == expected {
            regex_add_state(
              insts,
              target,
              i + 1,
              length,
              next_seen,
              next_states,
            )
          }
        RAny(target) =>
          if c != '\n' && c != '\r' {
            regex_add_state(
              insts,
              target,
              i + 1,
              length,
              next_seen,
              next_states,
            )
          }
        RClass(ranges, negated, target) =>
          if regex_char_in_class(c, ranges, negated) {
            regex_add_state(
              insts,
              target,
              i + 1,
              length,
              next_seen,
              next_states,
            )
          }
        _ => ()
      }
    }
    if regex_states_have_match(insts, next_states) {
      return true
    }
    states.clear()
    for pc in next_states {
      states.push(pc)
    }
  }
  false
}
