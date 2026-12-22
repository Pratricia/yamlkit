#!/usr/bin/env bash
# End-to-end check of every command.  CI runs it on the native build; locally
# it works the same way through `moon run`.
#
#   YAMLKIT="/path/to/yamlkit" ./scripts/smoke.sh
#   ./scripts/smoke.sh            # uses `moon run cmd/yamlkit --target wasm --`
set -uo pipefail

if [ -n "${YAMLKIT:-}" ]; then
  yamlkit() { "$YAMLKIT" "$@"; }
else
  # Use the script's project path so the tool still runs when a check below
  # changes into a temporary directory to exercise config discovery.
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
  repo_root="$(cd "$script_dir/.." && pwd)"
  yamlkit() {
    moon run "$repo_root/cmd/yamlkit" --target "${YAMLKIT_TARGET:-wasm}" -- "$@"
  }
fi

failures=0

fail() {
  echo "FAIL: $*" >&2
  failures=$((failures + 1))
}

expect() {
  local expected="$1"
  shift
  local actual
  actual="$("$@" 2>&1)"
  local code=$?
  if [ "$code" -ne "$expected" ]; then
    fail "$* exited $code, wanted $expected"
    echo "$actual" >&2
  fi
}

contains() {
  local needle="$1"
  shift
  local out
  out="$("$@" 2>&1)"
  case "$out" in
    *"$needle"*) ;;
    *) fail "$* did not print '$needle'" ; echo "$out" >&2 ;;
  esac
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# lint: the messy example has findings, so it exits 1.
expect 1 yamlkit lint examples/messy.yaml
contains "truthy" yamlkit lint examples/messy.yaml
contains "octal-like" yamlkit lint examples/messy.yaml

# lint --fix removes what is safe and leaves the rest.
cp examples/messy.yaml "$tmp/messy.yaml"
contains "fixed" yamlkit lint --fix "$tmp/messy.yaml"
expect 0 yamlkit lint --min-severity error "$tmp/messy.yaml"
contains "truthy" yamlkit lint "$tmp/messy.yaml"

# a clean file stays clean, and a directory is walked for YAML
expect 0 yamlkit lint examples/deployment.yaml examples/compose.yaml
expect 0 yamlkit lint .github

# formats and their machine-readable forms
contains '"rule"' yamlkit lint --format json examples/messy.yaml
contains '"ruleId"' yamlkit lint --format sarif examples/messy.yaml
contains "::warning file=examples/messy.yaml,line=2,col=1::" \
  yamlkit lint --format github examples/messy.yaml
contains "examples/messy.yaml" yamlkit lint --list-files examples/messy.yaml

# fmt: check, diff, list, config, sort, write, idempotency
expect 0 yamlkit fmt --check examples/deployment.yaml
expect 0 yamlkit fmt --debug-check --check examples/deployment.yaml
printf 'b: 2\na: x\n' > "$tmp/debug-check.yaml"
expect 0 yamlkit fmt -w --debug-check --sort --quotes double "$tmp/debug-check.yaml"
grep -qx 'a: "x"' "$tmp/debug-check.yaml" || fail "fmt --debug-check did not format"
printf 'b: 2\na: x\n' > "$tmp/before.yaml"
expect 1 yamlkit fmt --diff --sort --quotes double "$tmp/before.yaml"
contains '--- a/' yamlkit fmt --diff --sort --quotes double "$tmp/before.yaml"
contains '+a: "x"' yamlkit fmt --diff --sort --quotes double "$tmp/before.yaml"
expect 1 yamlkit fmt --list-different --sort "$tmp/before.yaml"
printf 'format:\n  indent: 2\n  quotes: double\n  sort: true\n' > "$tmp/fmt-config.yml"
expect 0 yamlkit fmt -w --config "$tmp/fmt-config.yml" "$tmp/before.yaml"
grep -qx 'a: "x"' "$tmp/before.yaml" || fail "fmt --config did not apply format options"
printf 'b: 2\na: x\n' > "$tmp/before.yaml"
expect 0 yamlkit fmt -w --no-sort --config "$tmp/fmt-config.yml" "$tmp/before.yaml"
grep -qx 'b: 2' "$tmp/before.yaml" || fail "fmt --no-sort did not override config"
yamlkit fmt --sort examples/unsorted.yaml > "$tmp/sorted.yaml" 2>/dev/null
contains "a:" cat "$tmp/sorted.yaml"
expect 0 yamlkit fmt --check --sort "$tmp/sorted.yaml"

# get
contains "8080" yamlkit get server.port examples/base.yaml
contains '"port": 8080' yamlkit get server examples/base.yaml --json
contains "localhost" yamlkit get server.host examples/base.yaml --raw
contains "test" yamlkit get 'jobs.test.steps[*].name' examples/ci.yaml --all
expect 1 yamlkit get server.nope examples/base.yaml
expect 2 yamlkit get 'a[b' examples/base.yaml

# set / unset
contains "9090" yamlkit set server.port 9090 examples/base.yaml
contains "enabled: true" yamlkit set server.tls.enabled true examples/base.yaml
out="$(yamlkit unset logging.format examples/overlay.yaml 2>&1)"
case "$out" in
  *"format: json"*) fail "unset left logging.format behind" ;;
esac

# merge / diff
contains "host: localhost" yamlkit merge examples/base.yaml examples/overlay.yaml
contains "format: json" yamlkit merge examples/base.yaml examples/overlay.yaml
expect 1 yamlkit diff examples/base.yaml examples/overlay.yaml
contains '"op":"replace"' yamlkit diff --json examples/base.yaml examples/overlay.yaml
expect 0 yamlkit diff examples/base.yaml examples/base.yaml

# check
expect 0 yamlkit check --schema examples/server.schema.yaml examples/settings.yaml
expect 1 yamlkit check --schema examples/server.schema.yaml examples/settings.bad.yaml
contains "unknown property 'extra'" \
  yamlkit check --schema examples/server.schema.yaml examples/settings.bad.yaml

# multi-document files: editing one must not drop the others
printf -- '---\nkind: Service\n---\nkind: Deployment\n' > "$tmp/stream.yaml"
expect 0 yamlkit set kind Ingress "$tmp/stream.yaml" -i
contains "kind: Deployment" cat "$tmp/stream.yaml"
expect 0 yamlkit get kind "$tmp/stream.yaml" --document 1
expect 2 yamlkit get kind "$tmp/stream.yaml" --document 9
expect 2 yamlkit merge "$tmp/stream.yaml" examples/overlay.yaml
expect 1 yamlkit diff "$tmp/stream.yaml" examples/base.yaml

# a BOM is not content, and an emoji must come back with its closing quote
printf '\xef\xbb\xbf---\nname: x\n' > "$tmp/bom.yaml"
expect 0 yamlkit lint "$tmp/bom.yaml"
printf 'emoji: 🚀\n' > "$tmp/emoji.yaml"
expect 0 yamlkit fmt -w "$tmp/emoji.yaml"
# Compare bytes: some grep builds on Windows fail to match astral text even
# when the file is correct.
printf 'emoji: 🚀\n' > "$tmp/emoji.expected"
cmp -s "$tmp/emoji.expected" "$tmp/emoji.yaml" || fail "emoji was not written back"

# comments survive a rewrite, and sorting follows the dictionary
printf -- 'z: 1\n# about a\na: 2\n' > "$tmp/comments.yaml"
contains "# about a" yamlkit fmt --sort "$tmp/comments.yaml"
yamlkit fmt --sort "$tmp/comments.yaml" > "$tmp/comments-sorted.yaml" 2>/dev/null
# `a` sorts before `z`, so the comment must come first
head -n 1 "$tmp/comments-sorted.yaml" | grep -q "# about a" || fail "comment did not move with its key"

# new text rules: bad hyphens and a trailing blank line are reported
printf -- '---\nlist:\n  -  one\n\n' > "$tmp/rules.yaml"
contains "hyphens" yamlkit lint "$tmp/rules.yaml"
contains "empty-lines" yamlkit lint "$tmp/rules.yaml"

# per-rule options and non-printable characters
printf 'rules:\n  hyphens:\n    max-spaces-after: 2\n' > "$tmp/hyphens.yml"
printf -- '---\nlist:\n  -  one\n' > "$tmp/hyphens-ok.yaml"
expect 0 yamlkit lint --config "$tmp/hyphens.yml" "$tmp/hyphens-ok.yaml"
printf -- '---\nkey: val\001ue\n' > "$tmp/ctrl.yaml"
contains "non-printable" yamlkit lint "$tmp/ctrl.yaml"
printf 'format:\n  sort: maybe\n' > "$tmp/bad-config.yml"
expect 2 yamlkit fmt --config "$tmp/bad-config.yml" examples/unsorted.yaml
expect 2 yamlkit lint --config "$tmp/bad-config.yml" examples/messy.yaml
printf 'rules:\n  truthy: errorr\n' > "$tmp/bad-severity.yml"
expect 2 yamlkit lint --config "$tmp/bad-severity.yml" examples/messy.yaml
expect 2 yamlkit fmt --indent 0 examples/unsorted.yaml
expect 2 yamlkit fmt --indent 99999999999999 examples/unsorted.yaml
expect 2 yamlkit lint --fix=yes examples/messy.yaml
expect 2 yamlkit get server examples/base.yaml --document abc

# schema regex patterns, format checks and patternProperties
printf 'type: object\npropertyNames:\n  pattern: "^[a-z][a-z-]*$"\npatternProperties:\n  "^x-":\n    type: string\n    pattern: "^[a-z]+$"\nproperties:\n  host:\n    type: string\n    format: hostname\n' > "$tmp/fmt-schema.yaml"
printf -- 'host: api.example.com\nx-env: production\n' > "$tmp/fmt-good.yaml"
expect 0 yamlkit check --schema "$tmp/fmt-schema.yaml" "$tmp/fmt-good.yaml"
printf -- 'host: -bad-.example.com\nx-env: Bad123\n' > "$tmp/fmt-bad.yaml"
contains "not a valid hostname" yamlkit check --schema "$tmp/fmt-schema.yaml" "$tmp/fmt-bad.yaml"
contains "does not match pattern" yamlkit check --schema "$tmp/fmt-schema.yaml" "$tmp/fmt-bad.yaml"

# verbatim tags and explicit-key comments do not trip the upstream parser
printf '!<tag:yaml.org,2002:str> foo : 1\n' > "$tmp/verbatim-tag.yaml"
expect 0 yamlkit fmt --debug-check --no-config "$tmp/verbatim-tag.yaml"
printf '? # comment\n- seq1\n: # comment\n- seq2\n' > "$tmp/explicit-key.yaml"
expect 0 yamlkit lint --no-config --min-severity error "$tmp/explicit-key.yaml"

# indent 4 keeps nested sequence-of-mapping semantics
printf -- '- a: 1\n  b: 2\n' > "$tmp/indent4.yaml"
expect 0 yamlkit fmt -w --debug-check --indent 4 --no-config "$tmp/indent4.yaml"
grep -q '^    a: 1$' "$tmp/indent4.yaml" || fail "indent 4 mapping was not indented"
expect 0 yamlkit fmt --check --indent 4 --no-config "$tmp/indent4.yaml"

# schema conditionals/dependencies and bounded contains
printf 'type: array\ncontains:\n  type: integer\nminContains: 2\nmaxContains: 3\n' > "$tmp/contains-schema.yaml"
printf -- '[1, 2, x]\n' > "$tmp/contains-good.yaml"
expect 0 yamlkit check --schema "$tmp/contains-schema.yaml" "$tmp/contains-good.yaml"
printf -- '[1, x]\n' > "$tmp/contains-bad.yaml"
contains "minContains" yamlkit check --schema "$tmp/contains-schema.yaml" "$tmp/contains-bad.yaml"
printf 'type: object\ndependentRequired:\n  card: [billing]\nif:\n  required: [strict]\nthen:\n  required: [token]\n' > "$tmp/cond-schema.yaml"
printf -- 'card: 1\nbilling: x\n' > "$tmp/cond-good.yaml"
expect 0 yamlkit check --schema "$tmp/cond-schema.yaml" "$tmp/cond-good.yaml"
printf -- 'strict: true\n' > "$tmp/cond-bad.yaml"
contains "token" yamlkit check --schema "$tmp/cond-schema.yaml" "$tmp/cond-bad.yaml"

# flow layout keeps block scalars and comments; trailing comments stay once
printf 'literal: |\n  a\n  b\n# tail\n' > "$tmp/flow-literal.yaml"
expect 0 yamlkit fmt -w --layout flow "$tmp/flow-literal.yaml"
contains "literal: |" cat "$tmp/flow-literal.yaml"
contains "# tail" cat "$tmp/flow-literal.yaml"
# lint --fix strips a BOM instead of moving it after `---`
printf '\xef\xbb\xbfa: 1\n' > "$tmp/bom-fix.yaml"
expect 0 yamlkit lint --fix "$tmp/bom-fix.yaml"
contains "---" cat "$tmp/bom-fix.yaml"
expect 0 yamlkit get a "$tmp/bom-fix.yaml"

# multi-document comments stay comments; edits do not leave dangling aliases
printf -- '---\n# before a\na: 1\n---\n# before b\nb: 2\n' > "$tmp/multi-comment.yaml"
expect 0 yamlkit fmt -w "$tmp/multi-comment.yaml"
grep -q '^# before a$' "$tmp/multi-comment.yaml" || fail "multi-doc comment was lost"
[ "$(grep -c '^---$' "$tmp/multi-comment.yaml")" -eq 2 ] ||
  fail "multi-doc formatting added a phantom document"
printf -- 'base: &b\n  x: 1\nref: *b\n' > "$tmp/dangling.yaml"
expect 2 yamlkit unset base "$tmp/dangling.yaml" -i
grep -q 'base: &b' "$tmp/dangling.yaml" || fail "dangling-alias guard modified the file"
expect 2 yamlkit set 'list[100001]' 1 "$tmp/multi-comment.yaml"

# comments inside a multi-line flow collection are not dropped
printf -- 'flow: {\n  # flow note\n  a: 1\n}\n' > "$tmp/flow-comment.yaml"
contains "# flow note" yamlkit fmt "$tmp/flow-comment.yaml"

# unsafe new key names are quoted, and setting the root keeps metadata
printf -- '---\nbase: 1\n' > "$tmp/newkey.yaml"
expect 0 yamlkit set 'root."a: b"' v "$tmp/newkey.yaml" -i
contains "v" yamlkit get 'root."a: b"' "$tmp/newkey.yaml"
printf -- '# top\n---\na: 1\n' > "$tmp/rootset.yaml"
contains "# top" yamlkit set '$' '{b: 2}' "$tmp/rootset.yaml"

# merge keys resolve for read/check, and quoting "<<" keeps it literal
printf -- 'base: &b\n  port: 80\nservice:\n  <<: *b\n  name: web\n' > "$tmp/merge-keys.yaml"
contains "80" yamlkit get service.port "$tmp/merge-keys.yaml" --raw
printf 'type: object\nrequired: [service]\nproperties:\n  service:\n    type: object\n    required: [port]\n    properties:\n      port: { type: integer }\n' > "$tmp/merge-schema.yaml"
expect 0 yamlkit check --schema "$tmp/merge-schema.yaml" "$tmp/merge-keys.yaml"

# config discovery walks up, ignore patterns filter, unknown keys are errors
mkdir -p "$tmp/proj/keep" "$tmp/proj/vendor" "$tmp/proj/sub"
printf -- '---\nignore: |\n  vendor/\n  **/skip.yaml\n' > "$tmp/proj/yamlkit.yml"
printf -- '---\nname: ok\n' > "$tmp/proj/keep/ok.yaml"
printf -- 'flag:    yes\n' > "$tmp/proj/vendor/bad.yaml"
printf -- 'flag:    yes\n' > "$tmp/proj/sub/skip.yaml"
printf -- 'flag:    yes\n' > "$tmp/proj/vendor/fmt.yaml"
expect 0 yamlkit lint "$tmp/proj"
if ! (cd "$tmp/proj" && yamlkit lint .); then fail "upward config discovery did not ignore files"; fi
if ! (cd "$tmp/proj/sub" && yamlkit lint .); then fail "config was not found from a subdirectory"; fi
if ! (cd "$tmp/proj" && yamlkit fmt --check .); then fail "fmt did not apply config ignore patterns"; fi
expect 1 yamlkit lint --no-config "$tmp/proj"
expect 0 yamlkit lint --no-config --exclude vendor/ --exclude sub/ "$tmp/proj"
printf 'rulez:\n  truthy: off\n' > "$tmp/unknown-config.yml"
expect 2 yamlkit lint --config "$tmp/unknown-config.yml" examples/messy.yaml

# a symlink is never rewritten in place, and directory walks skip links
printf -- '---\nb: 2\na: 1\n' > "$tmp/symlink-target.yaml"
if ln -s symlink-target.yaml "$tmp/symlink-link.yaml" 2>/dev/null &&
   [ -L "$tmp/symlink-link.yaml" ]; then
  expect 2 yamlkit fmt -w --sort "$tmp/symlink-link.yaml"
  grep -qx 'b: 2' "$tmp/symlink-target.yaml" || fail "fmt followed a symlink"
fi

# machine-readable check and info
contains '"message"' yamlkit check --schema examples/server.schema.yaml --format json examples/settings.bad.yaml
contains '"documents":1' yamlkit info --format json examples/deployment.yaml

# gen / info / rules / version
contains "pub(all) struct Deploy" yamlkit gen --name Deploy examples/deployment.yaml
contains "documents=1" yamlkit info examples/deployment.yaml
contains "duplicate-key" yamlkit rules
contains "$(grep '^version' moon.mod | cut -d'"' -f2)" yamlkit version

if [ "$failures" -ne 0 ]; then
  echo "$failures smoke check(s) failed" >&2
  exit 1
fi
echo "smoke: all checks passed"
