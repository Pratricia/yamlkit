// Copyright 2026 Pratricia
// SPDX-License-Identifier: Apache-2.0

///|
/// Everything the tool does lives in the library, so it can be tested without
/// a process around it.  This entry point only supplies the real environment.
fn main {
  let args = @env.args()
  let rest = if args.length() > 0 { args[1:].to_owned() } else { [] }
  let code = @lib.run(rest)
  @env.exit(code)
}
