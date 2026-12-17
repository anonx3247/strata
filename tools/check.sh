#!/bin/bash
# What to run before a pull request: builds the compiler if it is not built
# (tools/bootstrap.sh; BUILD=1 builds it again), then
#   check        compiler, with core and std
#                (an example's check reads core and std alone); before it,
#                `strata fmt --check` on core, std and compiler read from
#                text: each file must be in the built
#                compiler's canonical form
#   packages     the sample packages with `[dependencies]`: accepted ones
#                check and run, refused ones are refused as expected
#   examples     each program of examples/run built through LLVM and
#                run: its output against expected.txt, its exit code against
#                exit-code.txt; then run with freed blocks poisoned: the same
#                output, and no block left at the end; then as it first
#                ran, with the blocks counted: none left; an example with a
#                proven-calls.txt is verified first, and each function
#                the file names must be called through its entry that
#                checks nothing
#   kernel       tools/kernel-check.sh: the kernel's goals, the laws of
#                examples/laws proven from their text, none of
#                examples/laws-refused proven
#   tests        where there are tests: the examples with an
#                expected-tests.txt, and
#                compiler (the laws as tests: lexer, parser, elaborate,
#                printer round trips over the samples). The
#                tests that fail must be those of the package's
#                known-failures.txt, no more and no fewer.
#                A plain test's tasks run in the order a seed gives: the
#                example `seeded` under six seeds, each twice.
#   storage      text is the source: five edits of one module at once,
#                none lost; a file out of canonical form is read by `check`
#                and `build` as written, left as it is, refused by
#                `fmt --check` and reprinted by `fmt`; two branches of
#                a git repository merged as text: both sides' changes
#                checked; the same through `strata merge-file` once
#                `strata setup-git` set it as the driver, and a definition
#                changed on both sides left with git's markers
#   reproducible an example built twice, from copies in two folders of
#                other names, to executables of other names: the same bytes
#                (SPEC.md 8.8); and once with `--release`; an example
#                with a foreign library built before its binding is
#                generated and after: the same LLVM text
#   release      `build --release`: an unused member of a sum refused (a
#                plain build warns); verify runs first, its verdicts kept
#                and its proven checks left out; with `--json` the output is
#                the JSON line alone; `--certify` writes a certificate
#   integration  `strata test --integration` on the same: the plain tests and
#                the integration tests, whose capabilities are the real
#                ones (they read the samples, write files, run programs)
# A name given runs that part only: check, packages, examples, kernel, tests, integration, storage. Heavy commands
# run under GUARD when there is one. Each step prints its time; its output is
# in target/logs.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }

next="$root/target/strata"
logs="$root/target/logs"
cap=${STRATA_BUILD_MB:-4000}
core="$root/core"
std="$root/std"
runtime="$root/runtime/runtime.c"
export STRATA_JOBS=${STRATA_JOBS:-4}
# every build checks its lowered program is well formed (`--check-mir`)
export STRATA_CHECK_MIR=1
if [ ! -x "$next" ] || [ "${BUILD:-}" = 1 ]; then
  "$root/tools/bootstrap.sh" || exit 1
fi
mkdir -p "$logs"
parts=${*:-check packages examples invariants fuzz verdicts kernel tests integration storage reproducible release}
integration=
# Examples the LLVM backend does not build yet, by name: none today.
not_yet=${STRATA_NOT_YET-}
failed=0

# core, std and compiler read from their text alone by the built
# compiler's `fmt --check`: a file the printer would write
# another way fails the step, so a change to the printer comes with its
# reprint.
in_form() {
  local out="$root/target/form" package
  rm -rf "$out" && mkdir -p "$out" || return 1
  for package in core std compiler; do
    mkdir "$out/$package" || return 1
    (cd "$root/$package" && find . \( -name '*.strata' -o -name '*.h' \) -not -path '*/.*/*' | cpio -pdm --quiet "$out/$package") || return 1
    [ ! -f "$root/$package/strata.toml" ] || cp "$root/$package/strata.toml" "$out/$package/" || return 1
    run "$cap" 900 "$next" fmt "$out/$package" --check --core "$out/core" --std "$out/std" || { echo "run: strata fmt $package"; return 1; }
  done
}

# step NAME COMMAND…: runs the command, its output in the logs; prints the
# time it took, or the end of its output when it fails.
step() {
  local name=$1; shift
  local start=$SECONDS
  if "$@" > "$logs/$name.log" 2>&1; then
    printf 'ok    %-40s %4d s\n' "$name" $((SECONDS - start))
  else
    printf 'FAIL  %-40s %4d s\n' "$name" $((SECONDS - start))
    grep -v '^warning' "$logs/$name.log" | tail -30
    failed=1
  fi
}

# `strata fix --invariants` on a copy of the loops example: what it writes is
# expected.txt, and the package is then proven.
invariants() {
  local out="$root/target/fix"
  rm -rf "$out" && mkdir -p "$out" && cp -R "$root/examples/fix/loops" "$out/loops" || return 1
  run 3000 300 "$next" fix "$out/loops" --invariants --core "$core" --std "$std" > "$out/fixed.txt" 2>&1
  diff -u "$root/examples/fix/loops/expected.txt" "$out/fixed.txt" || return 1
  run 3000 300 "$next" verify "$out/loops" --core "$core" --std "$std" --require proven > "$out/verified.txt" 2>&1 || { tail -5 "$out/verified.txt"; return 1; }
}

# `strata fix` on a copy of the constructors example: what it prints, the
# files it leaves and what the program then prints are expected.txt.
constructors() {
  local out="$root/target/fix-constructors"
  rm -rf "$out" && mkdir -p "$out" && cp -R "$root/examples/fix/constructors" "$out/c" || return 1
  {
    run 3000 300 "$next" fix "$out/c" --core "$core" --std "$std" 2>&1 | sed "s|$out/||"
    cat "$out/c/main.strata" "$out/c/shapes.strata"
    run 3000 300 "$next" run "$out/c" --core "$core" --std "$std" --runtime "$runtime" 2>&1
  } > "$out/fixed.txt"
  diff -u "$root/examples/fix/constructors/expected.txt" "$out/fixed.txt"
}

# `strata advise` on the arena_copies example, as text and as JSON: expected.txt; `advise --frozen` on frozen_held_outside: its expected.txt.
advised() {
  local folder="$root/examples/advise/arena_copies" out="$root/target/advise"
  rm -rf "$out" && mkdir -p "$out" || return 1
  {
    (cd "$root" && run 3000 300 "$next" advise examples/advise/arena_copies --core "$core" --std "$std" 2>&1)
    (cd "$root" && run 3000 300 "$next" advise examples/advise/arena_copies --core "$core" --std "$std" --json 2>&1)
  } > "$out/advised.txt"
  diff -u "$folder/expected.txt" "$out/advised.txt" || return 1
  local frozen="$root/examples/advise/frozen_held_outside"
  (cd "$root" && run 3000 300 "$next" advise examples/advise/frozen_held_outside --frozen --core "$core" --std "$std" 2>&1) > "$out/frozen.txt"
  diff -u "$frozen/expected.txt" "$out/frozen.txt"
}

# `strata verify` on a copy of the fuzz example: its lines, the traces of the
# failed cases left out, are those of expected.txt (a failed check refuted, a
# case stopped at its one second), and it exits with 1.
# pure_binding: `verify` on examples/run/pure_externs fuzzes the `ensures`
# of the `pure` extern its c_bindings module writes, in the binding, and
# accepts it (SPEC.md 11.1).
pure_binding() {
  local folder="$root/examples/run/pure_externs" out="$root/target/pure_binding"
  rm -rf "$out" && mkdir -p "$out" || return 1
  run 3000 300 "$next" verify "$folder" --core "$core" --std "$std" --runtime "$runtime" --seed 7 --runs 50 > "$out/verify.txt" 2>&1 || { cat "$out/verify.txt"; return 1; }
  grep -qF 'abs_foreign: fuzzed: 50 cases from seed 7, no failure' "$out/verify.txt" || { echo "the pure extern is not fuzzed"; cat "$out/verify.txt"; return 1; }
}

fuzzed() {
  local out="$root/target/fuzz"
  rm -rf "$out" && mkdir -p "$out" && cp -R "$root/examples/fuzz/cases" "$out/cases" || return 1
  run 3000 300 "$next" verify "$out/cases" --core "$core" --std "$std" --runtime "$runtime" --seed 7 --runs 50 --case-seconds 1 > "$out/all.txt" 2>&1
  [ $? = 1 ] || { echo "verify did not exit with 1"; return 1; }
  grep -v '^  ' "$out/all.txt" > "$out/fuzzed.txt"
  diff -u "$root/examples/fuzz/cases/expected.txt" "$out/fuzzed.txt" || return 1
}

# verdicts FOLDER: `strata verify` on a copy of the package, with no fuzzing and
# no cache, prints the lines of its expected.txt, which ends with the exit code.
verdicts() {
  local name=$(basename "$1") out="$root/target/verify"
  rm -rf "$out/$name" && mkdir -p "$out" && cp -R "$1" "$out/$name" || return 1
  rm -f "$out/$name/expected.txt"
  run 3000 300 "$next" verify "$out/$name" --core "$core" --std "$std" --no-fuzz --no-cache > "$out/$name.txt" 2>&1
  echo "exit $?" >> "$out/$name.txt"
  diff -u "$1/expected.txt" "$out/$name.txt" || return 1
}

# prover_hash: compiler/verification/prover_hash.strata holds the hashes tools/prover-hash.sh
# computes, so a change to a part of the prover reopens the verdicts that part gave.
prover_hash() {
  local part hash
  STRATA="$next" "$root/tools/prover-hash.sh" | while read -r part hash; do
    grep -q "\"$hash\"" "$root/compiler/verification/prover_hash.strata" ||
      { echo "stale $part hash: run tools/prover-hash.sh --write"; exit 1; }
  done
}

# core_hash: compiler/verification/kernel/core_hash.strata holds the hash
# tools/core-hash.sh computes, so a change to the trusted core forgets its checks.
core_hash() {
  grep -q "\"$(STRATA="$next" "$root/tools/core-hash.sh")\"" "$root/compiler/verification/kernel/core_hash.strata" ||
    { echo "stale: run tools/core-hash.sh --write"; return 1; }
}

# example FOLDER: builds the program through LLVM, runs it with its
# arguments, and compares what it prints and its exit code.
example() {
  local folder=$1 out="$1/.strata/check" code arguments=() flags=()
  mkdir -p "$out"
  if [ -f "$folder/arguments.txt" ]; then
    while IFS= read -r line; do arguments+=("$line"); done < "$folder/arguments.txt"
  fi
  # build-flags.txt: flags of the build, one a line (`--check-invariants`)
  if [ -f "$folder/build-flags.txt" ]; then
    while IFS= read -r line; do flags+=("$line"); done < "$folder/build-flags.txt"
  fi
  # an example with a proven-calls.txt is verified first, so its build reads
  # its proofs: each name the file lists is then called through the entry
  # that checks nothing (SPEC.md 7.6: a proven check never runs)
  # (proven-ensures.txt and checked-ensures.txt likewise; verify-first.txt
  # for a build that refuses what is not proven, a split among tasks)
  local verified=
  for listed in proven-calls proven-ensures checked-ensures verify-first; do
    [ -f "$folder/$listed.txt" ] && verified=1
  done
  if [ -n "$verified" ]; then
    run 3000 300 "$next" verify "$folder" --core "$core" --std "$std" > "$out/verify.txt" 2>&1
    # proven checks are read in the LLVM text, written with --emit-llvm
    flags+=(--emit-llvm)
  fi
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" ${flags[@]+"${flags[@]}"} -o "$out/program" || return 1
  if [ -f "$folder/proven-calls.txt" ]; then
    while IFS= read -r line; do
      if ! grep -F "$line#" "$out/program.ll" | grep -E 'call |invoke ' | grep -qF '$proven"'; then
        echo "no call of $line goes to its entry without checks"
        return 1
      fi
    done < "$folder/proven-calls.txt"
  fi
  # each function proven-ensures.txt lists neither checks its `ensures` nor
  # computes its condition (no `==` of lists); each checked-ensures.txt lists checks it
  if [ -f "$folder/proven-ensures.txt" ]; then
    while IFS= read -r line; do
      if ensures_body "$out/program.ll" "$line" | grep -qE 'ensures_failed|\.eq#'; then
        echo "$line checks or computes its proven \`ensures\`"
        return 1
      fi
    done < "$folder/proven-ensures.txt"
  fi
  if [ -f "$folder/checked-ensures.txt" ]; then
    while IFS= read -r line; do
      if ! ensures_body "$out/program.ll" "$line" | grep -q 'ensures_failed'; then
        echo "$line does not check its unproven \`ensures\`"
        return 1
      fi
    done < "$folder/checked-ensures.txt"
  fi
  (cd "$folder" && perl -e 'alarm 60; exec @ARGV' ./.strata/check/program ${arguments[@]+"${arguments[@]}"}) > "$out/output.txt" 2>&1
  code=$?
  diff -u "$folder/expected.txt" "$out/output.txt" || return 1
  if [ -f "$folder/exit-code.txt" ] && [ "$code" != "$(cat "$folder/exit-code.txt")" ]; then
    echo "it exits with $code, not $(cat "$folder/exit-code.txt")"
    return 1
  fi
  # counting: run again with every freed block poisoned and kept: the same
  # output, and no block left when the program ends (an exit inside it apart)
  (cd "$folder" && STRATA_POISON=1 STRATA_MEMORY=1 perl -e 'alarm 120; exec @ARGV' ./.strata/check/program ${arguments[@]+"${arguments[@]}"}) > "$out/memory.txt" 2>&1
  grep -v '^memory: ' "$out/memory.txt" > "$out/poisoned.txt"
  diff -u "$folder/expected.txt" "$out/poisoned.txt" || return 1
  if ! grep -q '^memory: 0 blocks live\|^memory: .*an exit inside the program' "$out/memory.txt"; then
    echo "blocks are left when it ends: $(grep '^memory: ' "$out/memory.txt")"
    return 1
  fi  # and once more as a program runs, freed memory used again: a block tallied
  # in another heap than its own, or an arena that kept its memory, is a
  # block left
  (cd "$folder" && STRATA_MEMORY=1 perl -e 'alarm 120; exec @ARGV' ./.strata/check/program ${arguments[@]+"${arguments[@]}"}) > "$out/plain-memory.txt" 2>&1
  grep -v '^memory: ' "$out/plain-memory.txt" > "$out/plain.txt"
  diff -u "$folder/expected.txt" "$out/plain.txt" || return 1
  if ! grep -q '^memory: 0 blocks live\|^memory: .*an exit inside the program' "$out/plain-memory.txt"; then
    echo "blocks are left when it ends, with freed memory used again: $(grep '^memory: ' "$out/plain-memory.txt")"
    return 1
  fi
}

# ensures_body LLVM FUNCTION: the LLVM text of the function's definition, each
# use of its module's text "an `ensures` is false" written `ensures_failed`.
ensures_body() {
  awk -v name=":$2#" '
    /^; ModuleID/ { split("", failed) }
    /^@text\.[0-9]+ = .*c"an `ensures` is false/ { failed[$1] = 1 }
    index($0, "define ") == 1 && index($0, name) { inside = 1 }
    inside {
      line = $0
      for (text in failed) {
        while ((at = index(line, text ",")) > 0) {
          line = substr(line, 1, at - 1) "ensures_failed," substr(line, at + length(text) + 1)
        }
      }
      print line
    }
    inside && /^}/ { inside = 0 }
  ' "$1"
}

# reproducible EXAMPLE [FLAGS…]: the example copied into two folders of other
# names, each built with FLAGS to an executable of another name: the two are
# the same bytes.
reproducible() {
  local scratch first second
  scratch=$(mktemp -d) || return 1
  first="$scratch/one/$(basename "$1")" second="$scratch/two/elsewhere"
  mkdir -p "$scratch/one" "$scratch/two"
  cp -R "$1" "$first" && cp -R "$1" "$second" || return 1
  rm -rf "$first/.strata" "$second/.strata"
  run 4000 300 "$next" build "$first" --core "$core" --std "$std" --runtime "$runtime" "${@:2}" -o "$scratch/one/program" || return 1
  run 4000 300 "$next" build "$second" --core "$core" --std "$std" --runtime "$runtime" "${@:2}" -o "$scratch/two/other" || return 1
  if ! cmp "$scratch/one/program" "$scratch/two/other"; then
    rm -rf "$scratch"
    return 1
  fi
  rm -rf "$scratch"
}

# first_build EXAMPLE: the example copied with no generated binding, built
# twice in the same folder: the first build generates its foreign libraries'
# bindings, the second reads them; the two LLVM texts are the same bytes, the
# bindings' modules numbered alike whether or not they were there (SPEC.md 3.1).
first_build() {
  local scratch
  scratch=$(mktemp -d) || return 1
  cp -R "$1" "$scratch/example" || return 1
  rm -rf "$scratch/example/.strata" "$scratch/example/.strata"
  run 4000 300 "$next" build "$scratch/example" --core "$core" --std "$std" --runtime "$runtime" --emit-llvm -o "$scratch/first" || { rm -rf "$scratch"; return 1; }
  run 4000 300 "$next" build "$scratch/example" --core "$core" --std "$std" --runtime "$runtime" --emit-llvm -o "$scratch/second" || { rm -rf "$scratch"; return 1; }
  if ! cmp "$scratch/first.ll" "$scratch/second.ll"; then
    diff "$scratch/first.ll" "$scratch/second.ll" | head -20
    rm -rf "$scratch"
    return 1
  fi
  rm -rf "$scratch"
}

# release_unused: a program with a member of a sum used nowhere builds with a
# warning, and `build --release` refuses it, naming the member (SPEC.md R4).
release_tarball() {
  local log
  log=$(mktemp) || return 1
  if (cd "$root" && tools/release.sh && tools/release-check.sh) > "$log" 2>&1; then
    rm -f "$log"
  else
    tail -20 "$log"; rm -f "$log"; return 1
  fi
}

release_unused() {
  local scratch
  scratch=$(mktemp -d) || return 1
  mkdir "$scratch/unused"
  printf '[package]\nname = "unused"\n' > "$scratch/unused/strata.toml"
  printf 'use std.io.Console\n\n/// A side.\ntype Side =\n  | Left\n  | Right\n\n/// Prints a side.\nfn main(cap console: Console) {\n  side := Left\n  if side is Left {\n    console.print("left")\n  }\n}\n' > "$scratch/unused/main.strata"
  run 4000 300 "$next" build "$scratch/unused" --core "$core" --std "$std" --runtime "$runtime" -o "$scratch/plain" > "$scratch/plain.txt" 2>&1 || { cat "$scratch/plain.txt"; rm -rf "$scratch"; return 1; }
  grep -q '^warning: .*`Right`' "$scratch/plain.txt" || { echo "a plain build does not warn of Right:"; cat "$scratch/plain.txt"; rm -rf "$scratch"; return 1; }
  if run 4000 300 "$next" build "$scratch/unused" --core "$core" --std "$std" --runtime "$runtime" --release --no-verify -o "$scratch/release" > "$scratch/release.txt" 2>&1; then
    echo "build --release accepts an unused member"; rm -rf "$scratch"; return 1
  fi
  grep -q '^error: .*`Right`' "$scratch/release.txt" || { echo "build --release refuses it without naming Right:"; cat "$scratch/release.txt"; rm -rf "$scratch"; return 1; }
  rm -rf "$scratch"
}

# release_verifies: `build --release` of checks_at_call with no strata.proofs
# verifies it first: the file is written, and each call proven-calls.txt names
# goes to the entry that checks nothing; with `--json` the build prints its
# JSON line alone.
release_verifies() {
  local scratch folder line
  scratch=$(mktemp -d) || return 1
  folder="$scratch/checks_at_call"
  cp -R "$root/examples/run/checks_at_call" "$folder" || return 1
  rm -rf "$folder/.strata" "$folder/strata.proofs"
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" --release --emit-llvm --json -o "$scratch/program" > "$scratch/output.txt" 2> "$scratch/errors.txt" || { cat "$scratch/errors.txt"; rm -rf "$scratch"; return 1; }
  [ -f "$folder/strata.proofs" ] || { echo "no strata.proofs written"; rm -rf "$scratch"; return 1; }
  if [ "$(cat "$scratch/output.txt")" != "{\"built\": \"$scratch/program\"}" ]; then
    echo "the output is not the JSON line alone:"; cat "$scratch/output.txt"; rm -rf "$scratch"; return 1
  fi
  while IFS= read -r line; do
    if ! grep -F "$line#" "$scratch/program.ll" | grep -E 'call |invoke ' | grep -qF '$proven"'; then
      echo "no call of $line goes to its entry without checks"; rm -rf "$scratch"; return 1
    fi
  done < "$folder/proven-calls.txt"
  rm -rf "$scratch"
}

# release_certifies: `build --release --certify` of checks_at_call writes
# program.certificate, a certificate's file (SPEC.md 8.8) naming the compiler;
# `--certify` without `--release` is refused.
release_certifies() {
  local scratch folder
  scratch=$(mktemp -d) || return 1
  folder="$scratch/checks_at_call"
  cp -R "$root/examples/run/checks_at_call" "$folder" || return 1
  rm -rf "$folder/.strata" "$folder/strata.proofs"
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" --release --certify -o "$scratch/program" > "$scratch/output.txt" 2>&1 || { cat "$scratch/output.txt"; rm -rf "$scratch"; return 1; }
  [ "$(head -c 8 "$scratch/program.certificate" | od -An -tx1 | tr -d ' \n')" = 5354524154410201 ] || { echo "program.certificate is not a certificate"; rm -rf "$scratch"; return 1; }
  grep -q 'next 0.1' "$scratch/program.certificate" || { echo "the certificate names no compiler version"; rm -rf "$scratch"; return 1; }
  if "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" --certify -o "$scratch/plain" > /dev/null 2>&1; then
    echo "--certify without --release is accepted"; rm -rf "$scratch"; return 1
  fi
  rm -rf "$scratch"
}

# release_checks_certificate: a certificate written by `build --release
# --certify` of checks_at_call is checked: the program built again is the
# same bytes and every proof replays; with one byte of the executable's
# SHA-256 changed it is refused, naming the SHA-256 (SPEC.md 8.8).
release_checks_certificate() {
  local scratch folder
  scratch=$(mktemp -d) || return 1
  folder="$scratch/checks_at_call"
  cp -R "$root/examples/run/checks_at_call" "$folder" || return 1
  rm -rf "$folder/.strata" "$folder/strata.proofs"
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" --release --certify -o "$scratch/program" > "$scratch/output.txt" 2>&1 || { cat "$scratch/output.txt"; rm -rf "$scratch"; return 1; }
  run 4000 300 "$next" check-certificate "$folder" "$scratch/program.certificate" --core "$core" --std "$std" --runtime "$runtime" > "$scratch/check.txt" 2>&1 || { echo "the certificate is refused:"; cat "$scratch/check.txt"; rm -rf "$scratch"; return 1; }
  grep -q 'proofs replay' "$scratch/check.txt" || { echo "check-certificate says nothing replays:"; cat "$scratch/check.txt"; rm -rf "$scratch"; return 1; }
  perl -0777 -pi -e 'substr($_, 9, 1) = chr(ord(substr($_, 9, 1)) ^ 1)' "$scratch/program.certificate"
  if run 4000 300 "$next" check-certificate "$folder" "$scratch/program.certificate" --core "$core" --std "$std" --runtime "$runtime" > "$scratch/tampered.txt" 2>&1; then
    echo "a certificate with a byte changed is accepted"; rm -rf "$scratch"; return 1
  fi
  grep -q 'SHA-256 differs' "$scratch/tampered.txt" || { echo "the changed byte is refused for another reason:"; cat "$scratch/tampered.txt"; rm -rf "$scratch"; return 1; }
  rm -rf "$scratch"
}

# release_replays_facts: a certificate's proof by the solver replays on the
# facts it lists alone, and a proof by the kernel from its source; with the
# term hash of one listed fact changed, that proof does not replay.
release_replays_facts() {
  local scratch folder term
  scratch=$(mktemp -d) || return 1
  folder="$scratch/facts"
  mkdir -p "$folder" && printf '[package]\nname = "facts"\n' > "$folder/strata.toml"
  cat > "$folder/main.strata" <<'SOURCE'
//! A proof by the solver on two facts, and one by the kernel.

use std.io.Console

fn scaled(x: Int, y: Int) -> Int
  requires x > 3 && y > 3 {
  assert x * y > 9
  x * y
}

/// Induction over an integer.
law doubled_at_least(n, start: Int)
  requires n >= 0 && start >= 0
  holds n + n + start >= n
  by {
    if n <= 0 {
      arithmetic
    } else {
      doubled_at_least(n: n - 1, start)
      arithmetic
    }
  }

fn main(cap console: Console) {
  console.print(f"{scaled(x: 5, y: 6)}")
}
SOURCE
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" --release --certify -o "$scratch/program" > "$scratch/output.txt" 2>&1 || { cat "$scratch/output.txt"; rm -rf "$scratch"; return 1; }
  grep -q 'assert: proven \[z3\] by 2 facts' "$scratch/output.txt" || { echo "the assert is not proven by the solver on two facts:"; cat "$scratch/output.txt"; rm -rf "$scratch"; return 1; }
  grep -q 'law: proven \[kernel\]' "$scratch/output.txt" || { echo "the law is not proven by the kernel:"; cat "$scratch/output.txt"; rm -rf "$scratch"; return 1; }
  run 4000 300 "$next" check-certificate "$folder" "$scratch/program.certificate" --core "$core" --std "$std" --runtime "$runtime" > "$scratch/check.txt" 2>&1 || { echo "the certificate is refused:"; cat "$scratch/check.txt"; rm -rf "$scratch"; return 1; }
  term=$(strings -n 16 "$scratch/program.certificate" | grep -E '^[0-9a-f]{16}$' | head -1)
  [ -n "$term" ] || { echo "the certificate lists no fact's term hash"; rm -rf "$scratch"; return 1; }
  TERM_HASH="$term" perl -0777 -pi -e 's/$ENV{TERM_HASH}/substr($ENV{TERM_HASH}, 0, 15) . (substr($ENV{TERM_HASH}, 15) eq "0" ? "1" : "0")/e' "$scratch/program.certificate"
  if run 4000 300 "$next" check-certificate "$folder" "$scratch/program.certificate" --core "$core" --std "$std" --runtime "$runtime" > "$scratch/changed.txt" 2>&1; then
    echo "a certificate with a fact changed is accepted"; rm -rf "$scratch"; return 1
  fi
  grep -q 'rung 2 does not replay' "$scratch/changed.txt" || { echo "the changed fact is refused for another reason:"; cat "$scratch/changed.txt"; rm -rf "$scratch"; return 1; }
  rm -rf "$scratch"
}

# release_replays_dependency: a program built with `--check-invariants`
# whose dependency `bounds` has proofs of its own: `build --release --certify`
# writes them into the certificate with the invariants recorded, and
# check-certificate builds the same bytes again and replays the dependency's
# proofs on the dependency's code (SPEC.md 8.8).
release_replays_dependency() {
  local scratch folder
  scratch=$(mktemp -d) || return 1
  folder="$scratch/app"
  mkdir -p "$folder/bounds"
  printf '[package]\nname = "app"\n\n[dependencies]\nbounds = { path = "bounds" }\n' > "$folder/strata.toml"
  printf '[package]\nname = "bounds"\n' > "$folder/bounds/strata.toml"
  cat > "$folder/bounds/bounds.strata" <<'SOURCE'
//! A loop with an invariant, and an assert the solver proves.

/// The sum of 0 up to `n`, at least `n`.
pub fn sum_to(n: Int) -> Int
  requires n >= 0 {
  mut total := 0
  mut at := 0
  while at < n
    invariant at <= n && total >= at
    decreases n - at {
    at += 1
    total += at
  }
  assert total >= 0
  total
}
SOURCE
  cat > "$folder/main.strata" <<'SOURCE'
//! Calls its dependency.

use std.io.Console
use bounds.bounds.sum_to

fn main(cap console: Console) {
  console.print(f"{sum_to(n: 4)}")
}
SOURCE
  run 4000 300 "$next" verify "$folder/bounds" --core "$core" --std "$std" > "$scratch/verify.txt" 2>&1
  [ -f "$folder/bounds/strata.proofs" ] || { echo "verify wrote no proofs for the dependency:"; cat "$scratch/verify.txt"; rm -rf "$scratch"; return 1; }
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" --release --certify --check-invariants -o "$scratch/program" > "$scratch/output.txt" 2>&1 || { cat "$scratch/output.txt"; rm -rf "$scratch"; return 1; }
  grep -q 'bounds:' "$scratch/program.certificate" || { echo "the certificate holds no proof of the dependency"; rm -rf "$scratch"; return 1; }
  run 4000 300 "$next" check-certificate "$folder" "$scratch/program.certificate" --core "$core" --std "$std" --runtime "$runtime" > "$scratch/check.txt" 2>&1 || { echo "the certificate is refused:"; cat "$scratch/check.txt"; rm -rf "$scratch"; return 1; }
  grep -q 'proofs replay' "$scratch/check.txt" || { echo "check-certificate says nothing replays:"; cat "$scratch/check.txt"; rm -rf "$scratch"; return 1; }
  rm -rf "$scratch"
}

# The sample packages of elaborate_samples/packages (SPEC.md 5.1): each
# accepted one checks, `shop` (which uses two others, one of them twice over)
# builds and prints its expected.txt, and each refused case's `app` is
# refused with the line its expected.txt holds.
packages() {
  local samples="$root/elaborate_samples/packages" folder out="$root/target/packages" bad=0
  mkdir -p "$out"
  for folder in "$samples"/accepted/*/; do
    run 4000 300 "$next" check "${folder%/}" --core "$core" --std "$std" || bad=1
  done
  run 4000 300 "$next" build "$samples/accepted/shop" --core "$core" --std "$std" --runtime "$runtime" -o "$out/shop" || return 1
  "$out/shop" > "$out/shop.txt" 2>&1
  diff -u "$samples/accepted/shop/expected.txt" "$out/shop.txt" || bad=1
  for folder in "$samples"/refused/*/; do
    folder=${folder%/}
    if "$next" check "$folder/app" --core "$core" --std "$std" > "$out/refused.txt" 2>&1; then
      echo "$(basename "$folder"): it is accepted"
      bad=1
    elif ! grep -qF "$(cat "$folder/expected.txt")" "$out/refused.txt"; then
      echo "$(basename "$folder"): refused with another message"
      cat "$out/refused.txt"
      bad=1
    fi
  done
  return $bad
}

# examples/holes: `strata holes` prints its expected.txt, `strata doc` of
# `total` runs (what it gives is a test of command_doc), and `build` and
# `test` refuse the program, naming a hole it reaches.
# binding_stamp: a library's cached binding is made again when a header its
# header includes changes, as a system header does when the SDK changes: the
# stamp is of what clang's preprocessor gives, not the header's own text alone.
binding_stamp() {
  local out="$root/target/binding_stamp"
  rm -rf "$out"; mkdir -p "$out"
  printf '[package]\nname = "stamped"\n\n[foreign]\nouter = { c = "outer.h" }\n' > "$out/strata.toml"
  printf '//! Reads the binding.\n\nfn main() {}\n' > "$out/main.strata"
  printf '#include "inner.h"\nint outer_value(void);\n' > "$out/outer.h"
  printf 'int inner_value(void);\n' > "$out/inner.h"
  run 4000 300 "$next" check "$out" --core "$core" --std "$std" || return 1
  local first; first=$(cat "$out/.strata/foreign/outer/stamp") || return 1
  run 4000 300 "$next" check "$out" --core "$core" --std "$std" || return 1
  [ "$first" = "$(cat "$out/.strata/foreign/outer/stamp")" ] || { echo "the stamp changed with nothing changed"; return 1; }
  printf 'long inner_value(void);\n' > "$out/inner.h"
  run 4000 300 "$next" check "$out" --core "$core" --std "$std" || return 1
  [ "$first" != "$(cat "$out/.strata/foreign/outer/stamp")" ] || { echo "an included header changed and the stamp did not"; return 1; }
}

# bind_c: `strata bind-c` on examples/bind_c/sample.h gives
# binding.strata, and that binding checks as a module of a package.
bind_c() {
  local folder="$root/examples/bind_c" out="$root/target/bind_c"
  rm -rf "$out"; mkdir -p "$out/package"
  "$next" bind-c "$folder/sample.h" > "$out/binding.strata" 2>&1 || return 1
  diff "$folder/binding.strata" "$out/binding.strata" || return 1
  printf '[package]\nname = "bound"\n' > "$out/package/strata.toml"
  cp "$out/binding.strata" "$out/package/sample.strata"
  printf '//! Reads the binding.\n\nfn main() {}\n' > "$out/package/main.strata"
  "$next" check "$out/package" --core "$core" --std "$std"
}

# std_binding: std/posix.strata is `strata bind-c` of sys/socket.h, netdb.h and
# unistd.h with the C bindings tools/bindings/posix-c-bindings.strata, reprinted by
# `strata fmt`: std is built from it without clang.
std_binding() {
  local out="$root/target/std_binding"
  rm -rf "$out"; mkdir -p "$out" || return 1
  printf '[package]\nname = "binding"\n' > "$out/strata.toml"
  "$next" bind-c "sys/socket.h,netdb.h,unistd.h" --library posix \
    --c-bindings "$root/tools/bindings/posix-c-bindings.strata" -o "$out/posix.strata" || return 1
  "$next" fmt "$out" --core "$core" --std "$std" > /dev/null 2>&1
  diff "$root/std/posix.strata" "$out/posix.strata"
}

# llvm_binding: compiler/backend/llvm/llvm_c.strata is `strata bind-c` of
# Homebrew LLVM's llvm-c/Core.h, of the functions tools/bindings/llvm-builder-functions.txt
# lists, with the C bindings tools/bindings/llvm-c-bindings.strata, reprinted by `strata fmt`.
llvm_binding() {
  local out="$root/target/llvm_binding"
  rm -rf "$out"; mkdir -p "$out" || return 1
  printf '[package]\nname = "binding"\n' > "$out/strata.toml"
  CPATH=/opt/homebrew/opt/llvm/include "$next" bind-c llvm-c/Core.h --library LLVM \
    --only "$root/tools/bindings/llvm-builder-functions.txt" \
    --c-bindings "$root/tools/bindings/llvm-c-bindings.strata" -o "$out/llvm_c.strata" || return 1
  "$next" fmt "$out" --core "$core" --std "$std" > /dev/null 2>&1
  diff "$root/compiler/backend/llvm/llvm_c.strata" "$out/llvm_c.strata"
}

holes() {
  local folder="$root/examples/holes" out="$root/target/holes" bad=0
  mkdir -p "$out"
  "$next" holes "$folder" --core "$core" --std "$std" > "$out/holes.txt" 2>&1 || bad=1
  diff -u "$folder/expected.txt" "$out/holes.txt" || bad=1
  if "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" -o "$out/program" > "$out/build.txt" 2>&1; then
    echo "build accepts a program that reaches a hole"; bad=1
  fi
  "$next" doc "$folder" total > "$out/doc.txt" 2>&1 || bad=1
  grep -q 'reaches the hole `?taxed`' "$out/build.txt" || { echo "build does not name the hole"; cat "$out/build.txt"; bad=1; }
  if (cd "$folder" && "$next" test . --core "$core" --std "$std" --runtime "$runtime" -o "$out/tests" > "$out/test.txt" 2>&1); then
    echo "test accepts tests that reach a hole"; bad=1
  fi
  grep -q 'reaches the hole `?taxed`' "$out/test.txt" || { echo "test does not name the hole"; cat "$out/test.txt"; bad=1; }
  return $bad
}

# tests FOLDER [EXPECTED]: `strata test` in the folder, through LLVM; against
# the expected lines (each test's, the count and the exit code) when there
# are some.
tests() {
  local folder=$1 expected=${2:-} code
  mkdir -p "$folder/.strata"
  (cd "$folder" && run "$cap" 900 "$next" test . ${integration:+--integration} --core "$core" --std "$std" --runtime "$runtime" > .strata/tests.txt 2>&1)
  code=$?
  if [ -n "$expected" ]; then
    # a failed test's own output (a panic and where it was) is left out
    grep -v '^ ' "$folder/.strata/tests.txt" > "$folder/.strata/tests-lines.txt"
    echo "exit $code" >> "$folder/.strata/tests-lines.txt"
    diff -u "$expected" "$folder/.strata/tests-lines.txt"
  elif [ -f "$folder/known-failures.txt" ]; then
    # the tests that fail are those the folder lists as failing, no other
    grep -v '^ok ' "$folder/.strata/tests.txt"
    grep '^failed  ' "$folder/.strata/tests.txt" | sed -E 's/^failed  ([^:]*):.*/\1/' | sort > "$folder/.strata/failures.txt"
    grep -q ' passed, ' "$folder/.strata/tests.txt" || return 1
    # of the listed tests, those this run holds: a plain run holds no integration test
    grep -E '^(ok|failed)  ' "$folder/.strata/tests.txt" | sed -E 's/^(ok|failed)  +([^:]*).*/\2/' | sort > "$folder/.strata/ran.txt"
    diff -u <(grep -v '^#' "$folder/known-failures.txt" | sort | comm -12 - "$folder/.strata/ran.txt") "$folder/.strata/failures.txt"
  else
    grep -v '^ok ' "$folder/.strata/tests.txt"
    return $code
  fi
}

# The example `seeded`, whose one test passes or fails by the order of two
# tasks: a seed run twice gives one verdict, some seed of 1 to 6 passes and
# some fails, and a failed run names its seed.
seeds() {
  local folder="$root/examples/run/seeded" seed first second passed=0 refused=0
  mkdir -p "$folder/.strata"
  for seed in 1 2 3 4 5 6; do
    first=$(cd "$folder" && "$next" test . --seed $seed --core "$core" --std "$std" --runtime "$runtime" 2>&1)
    second=$(cd "$folder" && "$next" test . --seed $seed --core "$core" --std "$std" --runtime "$runtime" 2>&1)
    [ "$first" = "$second" ] || { echo "seed $seed gives two outputs:"; echo "$first"; echo "$second"; return 1; }
    case "$first" in
      "ok "*) passed=1 ;;
      "failed "*) refused=1
        echo "$first" | grep -qF "the seed is $seed: \`--seed $seed\` replays this order" || { echo "the failed run of seed $seed does not name it:"; echo "$first"; return 1; } ;;
      *) echo "seed $seed: $first"; return 1 ;;
    esac
  done
  [ $passed = 1 ] && [ $refused = 1 ] || { echo "the seeds 1 to 6 give one order only (passed: $passed, failed: $refused)"; return 1; }
}

# Five edits of one module at once: the lock makes them one after the other,
# so the module holds what each added.
two_edits() {
  local folder="$root/target/storage/two-edits" name
  rm -rf "$folder" && mkdir -p "$folder" && printf 'name = "two"\n' > "$folder/strata.toml" || return 1
  export STRATA_CORE="$core" STRATA_STD="$std" STRATA_RUNTIME="$runtime"
  printf 'pub fn first() -> Int {\n  1\n}\n' | "$next" edit "$folder" numbers --seed one || return 1
  for name in second third fourth fifth; do
    printf 'pub fn %s() -> Int {\n  2\n}\n' "$name" | "$next" edit "$folder" numbers --seed "$name" > "$folder/$name.log" 2>&1 &
  done
  wait
  for name in first second third fourth fifth; do
    grep -q "^pub fn $name()" "$folder/numbers.strata" || { echo "the edit that added $name is lost"; cat "$folder"/*.log; return 1; }
  done
  [ ! -e "$folder/.strata/edit.lock" ] && [ ! -L "$folder/.strata/edit.lock" ] || { echo "the lock is left"; return 1; }
}

# A module file out of canonical form: `check` and `build` read it as it is
# and leave it so; `fmt --check` names it and writes nothing; `fmt` reprints
# it, and `fmt --check` then passes.
canonical() {
  local folder="$root/target/storage/canonical"
  rm -rf "$folder" && mkdir -p "$folder/.strata" && printf 'name = "form"\n' > "$folder/strata.toml" || return 1
  export STRATA_CORE="$core" STRATA_STD="$std" STRATA_RUNTIME="$runtime"
  printf 'fn main() -> Int { 0 }\n' > "$folder/main.strata"
  "$next" check "$folder" || { echo "check refuses a file out of canonical form"; return 1; }
  "$next" build "$folder" --backend llvm -o "$folder/.strata/out" || return 1
  printf 'fn main() -> Int { 0 }\n' | cmp -s - "$folder/main.strata" || { echo "build changed the file:"; cat "$folder/main.strata"; return 1; }
  "$next" fmt "$folder" --check > "$folder/fmt.txt" 2>&1 && { echo "fmt --check accepts a file out of canonical form"; return 1; }
  grep -q 'main.strata: not in canonical form' "$folder/fmt.txt" || { echo "fmt --check does not name the file:"; cat "$folder/fmt.txt"; return 1; }
  printf 'fn main() -> Int { 0 }\n' | cmp -s - "$folder/main.strata" || { echo "fmt --check wrote the file"; return 1; }
  "$next" fmt "$folder" | grep -q 'reprinted .*main.strata' || { echo "fmt does not reprint the file"; return 1; }
  printf 'fn main() -> Int {\n  0\n}\n' | cmp -s - "$folder/main.strata" || { echo "fmt wrote:"; cat "$folder/main.strata"; return 1; }
  "$next" fmt "$folder" --check || return 1
  "$next" check "$folder" || return 1
}

# Two branches of a repository each edit a module of a chain `first` <-
# `second` <- `third` (each uses the one before): theirs changes an
# interface of `first` and a body of `numbers`, ours a body of `second` and
# another body of `numbers`. git merges the files as text; `check` reads the
# merged package and passes. Nothing of `.strata/` is committed.
git_text() {
  local repo="$root/target/storage/git-text" commit="git -c user.name=check -c user.email=check@localhost commit -q"
  rm -rf "$repo" && mkdir -p "$repo/pkg" && cd "$repo" || return 1
  export STRATA_CORE="$core" STRATA_STD="$std" STRATA_RUNTIME="$runtime"
  git init -q -b main . && printf 'name = "pkg"\n' > pkg/strata.toml && printf '.strata/\n' > .gitignore || return 1
  printf 'pub type Unit = { pub size: Int }\n\npub fn unit() -> Unit {\n  Unit { size: 3 }\n}\n' > pkg/first.strata
  printf 'use first.{Unit, unit}\n\npub type Box = { pub unit: Unit, pub count: Int }\n\npub fn box() -> Box {\n  Box { unit: unit(), count: 1 }\n}\n' > pkg/second.strata
  printf 'use second.box\n\npub fn total() -> Int {\n  box().count + box().unit.size\n}\n' > pkg/third.strata
  printf 'pub fn one() -> Int {\n  1\n}\n\npub fn two() -> Int {\n  2\n}\n\npub fn three() -> Int {\n  3\n}\n' > pkg/numbers.strata
  "$next" check pkg > /dev/null || { echo "the package does not check as written"; "$next" check pkg; return 1; }
  git add -A && $commit -m base || return 1
  git ls-files | grep -q '^pkg/.strata' && { echo "a file of .strata/ is committed"; return 1; }
  git checkout -q -b theirs
  printf 'pub fn unit(size: Int = 4) -> Unit {\n  Unit { size }\n}\n' | "$next" edit pkg first > /dev/null || return 1
  printf 'pub fn three() -> Int {\n  33\n}\n\npub fn four() -> Int {\n  three() + 1\n}\n' | "$next" edit pkg numbers > /dev/null || return 1
  $commit -am theirs || return 1
  git checkout -q main
  printf 'pub fn box() -> Box {\n  Box { unit: unit(), count: 2 }\n}\n' | "$next" edit pkg second > /dev/null || return 1
  printf 'pub fn one() -> Int {\n  11\n}\n' | "$next" edit pkg numbers > /dev/null || return 1
  $commit -am ours || return 1
  git diff HEAD~1 | grep -q '^+  11' || { echo "git diff does not show the module as text"; return 1; }
  git -c user.name=check -c user.email=check@localhost merge -q theirs || { echo "the merge has a conflict"; return 1; }
  "$next" check pkg > checked.txt 2>&1 || { echo "check fails after the merge:"; cat checked.txt; return 1; }
  grep -q 'count: 2' pkg/second.strata && grep -q 'size: Int = 4' pkg/first.strata || { echo "the merge lost a side"; return 1; }
  grep -q '^  11$' pkg/numbers.strata && grep -q '^  33$' pkg/numbers.strata || { echo "the merge lost a side of numbers"; return 1; }
}

# The same through `strata merge-file`, once `strata setup-git` set it as git's
# driver: changes to different definitions are all taken; a definition
# changed on both sides is left to git's own merge, with its markers.
git_driver() {
  local repo="$root/target/storage/git-driver" commit="git -c user.name=check -c user.email=check@localhost commit -q"
  rm -rf "$repo" && mkdir -p "$repo/pkg" && cd "$repo" || return 1
  export STRATA_CORE="$core" STRATA_STD="$std" STRATA_RUNTIME="$runtime"
  git init -q -b main . && printf 'name = "pkg"\n' > pkg/strata.toml && printf '.strata/\n' > .gitignore || return 1
  printf 'pub fn one() -> Int {\n  1\n}\n\npub fn two() -> Int {\n  2\n}\n\npub fn three() -> Int {\n  3\n}\n' > pkg/numbers.strata
  "$next" setup-git pkg "$next" > /dev/null || return 1
  git add -A && $commit -m base || return 1
  git checkout -q -b theirs
  printf 'pub fn one() -> Int {\n  1\n}\n\npub fn two() -> Int {\n  22\n}\n\npub fn three() -> Int {\n  33\n}\n\npub fn four() -> Int {\n  two() + 2\n}\n' > pkg/numbers.strata
  $commit -am theirs || return 1
  git checkout -q main
  printf 'pub fn one() -> Int {\n  11\n}\n\npub fn two() -> Int {\n  2\n}\n\npub fn three() -> Int {\n  3\n}\n' > pkg/numbers.strata
  $commit -am ours || return 1
  git -c user.name=check -c user.email=check@localhost merge -q theirs || { echo "the driver leaves a conflict where the sides change different definitions"; return 1; }
  printf 'pub fn one() -> Int {\n  11\n}\n\npub fn two() -> Int {\n  22\n}\n\npub fn three() -> Int {\n  33\n}\n\npub fn four() -> Int {\n  two() + 2\n}\n' | cmp -s - pkg/numbers.strata || { echo "the merge is:"; cat pkg/numbers.strata; return 1; }
  "$next" check pkg > /dev/null || { echo "the merged package does not check"; return 1; }
  git checkout -q -b other theirs~1
  printf 'pub fn one() -> Int {\n  111\n}\n\npub fn two() -> Int {\n  2\n}\n\npub fn three() -> Int {\n  3\n}\n' > pkg/numbers.strata
  $commit -am other || return 1
  git -c user.name=check -c user.email=check@localhost merge -q main > /dev/null 2>&1 && { echo "a definition changed on both sides merges with no conflict"; return 1; }
  git status --short | grep -q '^UU pkg/numbers.strata' || { echo "git does not list the module as conflicted"; return 1; }
  grep -q '^<<<<<<<' pkg/numbers.strata || { echo "the file holds no marker"; return 1; }
  "$next" check pkg > /dev/null 2>&1 && { echo "check accepts a file with markers"; return 1; }
  return 0
}

for part in $parts; do
  case $part in
    check)
      step "core, std and compiler are in canonical form" in_form
      step "the prover hash is current" prover_hash
      step "the core hash is current" core_hash
      step "check core and std" run 4000 300 "$next" check "$root/examples/run/hello" --core "$core" --std "$std"
      for package in compiler; do
        step "check $package" run "$cap" 600 "$next" check "$root/$package" --core "$core" --std "$std"
      done ;;
    packages)
      step "packages with dependencies" packages
      step "holes listed, and refused by build and test" holes
      step "bind-c reads a header into a binding that checks" bind_c
      step "a binding's stamp follows the headers its header includes" binding_stamp
      step "the std binding posix is what bind-c generates" std_binding
      step "the compiler's LLVM binding is what bind-c generates" llvm_binding ;;
    examples)
      for folder in "$root"/examples/run/*/; do
        folder=${folder%/}
        [ -f "$folder/strata.toml" ] || continue
        case " $not_yet " in
          *" $(basename "$folder") "*) echo "gap   example $(basename "$folder"): the LLVM backend does not build it yet" ;;
          *) step "example $(basename "$folder")" example "$folder" ;;
        esac
      done
      step "advise reports arena copies" advised ;;
    invariants)
      step "fix --invariants" invariants
      step "fix writes constructors as literals" constructors ;;
    fuzz)
      step "fuzz" fuzzed
      step "a binding's pure extern is fuzzed" pure_binding ;;
    verdicts)
      for folder in "$root"/examples/verify/*/; do
        step "verdicts of $(basename "$folder")" verdicts "${folder%/}"
      done ;;
    kernel)
      step "the sample laws through verify" env NEXT="$next" "$root/tools/kernel-check.sh" ;;
    tests)
      for expected in "$root"/examples/run/*/expected-tests.txt; do
        folder=$(dirname "$expected")
        step "test the example $(basename "$folder")" tests "$folder" "$expected"
      done
      step "a seed gives one order of tasks" seeds
      step "test compiler" tests "$root/compiler" ;;
    integration)
      integration=1
      for expected in "$root"/examples/run/*/expected-integration-tests.txt; do
        folder=$(dirname "$expected")
        step "integration tests of the example $(basename "$folder")" tests "$folder" "$expected"
      done
      step "integration tests of compiler" tests "$root/compiler"
      integration= ;;
    storage)
      step "five edits at once" two_edits
      step "check and build read as written, fmt reprints" canonical
      step "git merges module files as text" git_text
      step "git merges through merge-file" git_driver ;;
    reproducible)
      for example in hello collections foreign_library; do
        step "the example $example built twice is the same bytes" reproducible "$root/examples/run/$example"
      done
      step "the example text_lengths built before and after its binding is generated is the same LLVM text" first_build "$root/examples/run/text_lengths"
      step "the example collections built twice with --release is the same bytes" reproducible "$root/examples/run/collections" --release --no-verify ;;
    release)
      step "build --release refuses an unused member" release_unused
      step "build --release verifies first" release_verifies
      step "build --release --certify writes a certificate" release_certifies
      step "check-certificate accepts it, and refuses it with a byte changed" release_checks_certificate
      step "check-certificate replays the solver on the listed facts alone" release_replays_facts
      step "check-certificate replays a dependency's proofs, invariants checked" release_replays_dependency
      step "the release tarball works with no developer tools on the PATH" release_tarball ;;
    *) echo "check.sh: no part \`$part\` (check, packages, examples, invariants, fuzz, verdicts, kernel, tests, integration, storage, reproducible, release)"; exit 2 ;;
  esac
done
exit $failed
