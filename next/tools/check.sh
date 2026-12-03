#!/bin/bash
# What to run before a pull request: builds the compiler if it is not built
# (next/tools/bootstrap.sh; BUILD=1 builds it again), then
#   next check   compiler-next, with core and std
#                (an example's check reads core and std alone)
#   packages     the sample packages with `[dependencies]`: accepted ones
#                check and run, refused ones are refused as expected
#   examples     each program of next/examples/run built through LLVM and
#                run: its output against expected.txt, its exit code against
#                exit-code.txt; then run with freed blocks poisoned: the same
#                output, and no block left at the end; an example with a
#                proven-calls.txt is verified first, and each function
#                the file names must be called through its entry that
#                checks nothing
#   fix          `next fix` on a copy of next/examples/fix/loops: the
#                invariants it writes are those of expected.txt, and with
#                them `next verify --require proven` accepts the package
#   kernel       next/tools/kernel-check.sh: the kernel's goals, the laws of
#                next/examples/laws proven from their text, none of
#                next/examples/laws-refused proven
#   next test    where there are tests: the examples with an
#                expected-tests.txt, and
#                compiler-next (the laws as tests: lexer, parser, elaborate,
#                printer and binary round trips over the samples). The
#                tests that fail must be those of the package's
#                known-failures.txt, no more and no fewer.
#   store        next/tools/store-sources.sh on copies of core, std and
#                compiler-next: each stored as module files, its text
#                removed, checked from its files, every module read back
#                from its printed text (`check --full`), the compiler built
#                from module files alone to the LLVM text of the build from
#                text, `view` of two modules of each edited back to the same
#                files; then five edits of one module at once, none lost
#   merge        a git repository of one package: `next setup-git`, two
#                branches that edit one module, `git merge` through
#                `next merge-file`: both sides' changes, one conflict, which
#                `check` and `build` refuse and an edit resolves; `git diff`
#                shows the module as code
# `store` reads every module of core, std and the compiler again (minutes):
# it is not among the parts run when none is named; run `check.sh store` at
# a level's milestone.
#   integration  `next test --integration` on the same: the plain tests and
#                the integration tests, whose capabilities are the real
#                ones (they read the samples, write files, run programs)
# A name given runs that part only: check, packages, examples, fix, kernel, tests, integration, store, merge. Heavy commands
# run under GUARD when there is one. Each step prints its time; its output is
# in next/target/logs.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }

next="$root/next/target/next"
logs="$root/next/target/logs"
cap=${NEXT_BUILD_MB:-4000}
core="$root/next/core"
std="$root/next/std"
runtime="$root/next/runtime/runtime.c"
export STRATA_JOBS=${STRATA_JOBS:-4}
if [ ! -x "$next" ] || [ "${BUILD:-}" = 1 ]; then
  "$root/next/tools/bootstrap.sh" || exit 1
fi
mkdir -p "$logs"
parts=${*:-check packages examples fix kernel tests integration merge}
integration=
# Examples the LLVM backend does not build yet, by name: none today.
not_yet=${NEXT_NOT_YET-}
failed=0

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

# example FOLDER: builds the program through LLVM, runs it with its
# arguments, and compares what it prints and its exit code.
example() {
  local folder=$1 out="$1/.next/check" code arguments=()
  mkdir -p "$out"
  if [ -f "$folder/arguments.txt" ]; then
    while IFS= read -r line; do arguments+=("$line"); done < "$folder/arguments.txt"
  fi
  # an example with a proven-calls.txt is verified first, so its build reads
  # its proofs: each name the file lists is then called through the entry
  # that checks nothing (SPEC.md 7.6: a proven check never runs)
  if [ -f "$folder/proven-calls.txt" ]; then
    run 3000 300 "$next" verify "$folder" --core "$core" --std "$std" > "$out/verify.txt" 2>&1
  fi
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" -o "$out/program" || return 1
  if [ -f "$folder/proven-calls.txt" ]; then
    while IFS= read -r line; do
      if ! grep -F "$line#" "$out/program.ll" | grep -F 'call ' | grep -qF '$proven"'; then
        echo "no call of $line goes to its entry without checks"
        return 1
      fi
    done < "$folder/proven-calls.txt"
  fi
  (cd "$folder" && perl -e 'alarm 60; exec @ARGV' ./.next/check/program ${arguments[@]+"${arguments[@]}"}) > "$out/output.txt" 2>&1
  code=$?
  diff -u "$folder/expected.txt" "$out/output.txt" || return 1
  if [ -f "$folder/exit-code.txt" ] && [ "$code" != "$(cat "$folder/exit-code.txt")" ]; then
    echo "it exits with $code, not $(cat "$folder/exit-code.txt")"
    return 1
  fi
  # counting: run again with every freed block poisoned and kept: the same
  # output, and no block left when the program ends (an exit inside it apart)
  (cd "$folder" && STRATA_POISON=1 STRATA_MEMORY=1 perl -e 'alarm 120; exec @ARGV' ./.next/check/program ${arguments[@]+"${arguments[@]}"}) > "$out/memory.txt" 2>&1
  grep -v '^memory: ' "$out/memory.txt" > "$out/poisoned.txt"
  diff -u "$folder/expected.txt" "$out/poisoned.txt" || return 1
  if ! grep -q '^memory: 0 blocks live\|^memory: .*an exit inside the program' "$out/memory.txt"; then
    echo "blocks are left when it ends: $(grep '^memory: ' "$out/memory.txt")"
    return 1
  fi
}

# `next fix` on a copy of the loops example: what it writes, and that the
# package is then proven.
fixed() {
  local out="$root/next/target/fix"
  rm -rf "$out" && mkdir -p "$out" && cp -R "$root/next/examples/fix/loops" "$out/loops" || return 1
  run 3000 300 "$next" fix "$out/loops" --core "$core" --std "$std" > "$out/fixed.txt" 2>&1
  diff -u "$root/next/examples/fix/loops/expected.txt" "$out/fixed.txt" || return 1
  run 3000 300 "$next" verify "$out/loops" --core "$core" --std "$std" --no-cache --require proven > "$out/verified.txt" 2>&1 || { tail -5 "$out/verified.txt"; return 1; }
}

# The sample packages of next/elaborate_samples/packages (SPEC.md 5.1): each
# accepted one checks, `shop` (which uses two others, one of them twice over)
# builds and prints its expected.txt, and each refused case's `app` is
# refused with the line its expected.txt holds.
packages() {
  local samples="$root/next/elaborate_samples/packages" folder out="$root/next/target/packages" bad=0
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

# next/examples/holes: `next holes` prints its expected.txt, `next doc` of
# `total` runs (what it gives is a test of command_doc), and `build` and
# `test` refuse the program, naming a hole it reaches.
holes() {
  local folder="$root/next/examples/holes" out="$root/next/target/holes" bad=0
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

# tests FOLDER [EXPECTED]: `next test` in the folder, through LLVM; against
# the expected lines (each test's, the count and the exit code) when there
# are some.
tests() {
  local folder=$1 expected=${2:-} code
  mkdir -p "$folder/.next"
  (cd "$folder" && run "$cap" 900 "$next" test . ${integration:+--integration} --core "$core" --std "$std" --runtime "$runtime" > .next/tests.txt 2>&1)
  code=$?
  if [ -n "$expected" ]; then
    # a failed test's own output (a panic and where it was) is left out
    grep -v '^ ' "$folder/.next/tests.txt" > "$folder/.next/tests-lines.txt"
    echo "exit $code" >> "$folder/.next/tests-lines.txt"
    diff -u "$expected" "$folder/.next/tests-lines.txt"
  elif [ -f "$folder/known-failures.txt" ]; then
    # the tests that fail are those the folder lists as failing, no other
    grep -v '^ok ' "$folder/.next/tests.txt"
    grep '^failed  ' "$folder/.next/tests.txt" | sed -E 's/^failed  ([^:]*):.*/\1/' | sort > "$folder/.next/failures.txt"
    grep -q ' passed, ' "$folder/.next/tests.txt" || return 1
    diff -u <(grep -v '^#' "$folder/known-failures.txt" | sort) "$folder/.next/failures.txt"
  else
    grep -v '^ok ' "$folder/.next/tests.txt"
    return $code
  fi
}

# stored: the compiler and its libraries as module files alone build the
# same compiler.
stored() {
  "$root/next/tools/store-sources.sh" --edit-back 2 "$core" "$std" "$root/next/compiler-next" || return 1
  two_edits
}

# Two edits of one module at once: the lock makes them one after the other,
# so the module holds what both added.
two_edits() {
  local folder="$root/next/target/store-sources/two-edits" name
  rm -rf "$folder" && mkdir -p "$folder" && printf 'name = "two"\n' > "$folder/strata.toml" || return 1
  printf 'pub fn first() -> Int {\n  1\n}\n' | "$next" edit "$folder" numbers --seed one || return 1
  for name in second third fourth fifth; do
    printf 'pub fn %s() -> Int {\n  2\n}\n' "$name" | "$next" edit "$folder" numbers --seed "$name" > "$folder/$name.log" 2>&1 &
  done
  wait
  for name in first second third fourth fifth; do
    "$next" view "$folder" numbers | grep -q "^pub fn $name()" || { echo "the edit that added $name is lost"; cat "$folder"/*.log; return 1; }
  done
  [ ! -e "$folder/.strata/edit.lock" ] && [ ! -L "$folder/.strata/edit.lock" ] || { echo "the lock is left"; return 1; }
}

# Two branches of a repository edit one module; git merges it through the
# driver `next setup-git` sets.
git_merge() {
  local repo="$root/next/target/git-merge"
  rm -rf "$repo" && mkdir -p "$repo/pkg" && cd "$repo" || return 1
  export NEXT_CORE="$core" NEXT_STD="$std" NEXT_RUNTIME="$runtime"
  git init -q -b main . && printf 'name = "pkg"\n' > pkg/strata.toml || return 1
  printf 'fn main() -> Int {\n  0\n}\n' > pkg/main.st
  printf 'pub fn one() -> Int {\n  1\n}\n\npub fn two() -> Int {\n  2\n}\n\npub fn three() -> Int {\n  3\n}\n' \
    | "$next" edit pkg numbers --seed '' || return 1
  "$next" setup-git pkg "$next" || return 1
  git add -A && git -c user.name=check -c user.email=check@localhost commit -qm base || return 1
  git checkout -q -b theirs
  printf 'pub fn two() -> Int {\n  22\n}\n\npub fn three() -> Int {\n  33\n}\n\npub fn four() -> Int {\n  two() + 2\n}\n' \
    | "$next" edit pkg numbers || return 1
  git -c user.name=check -c user.email=check@localhost commit -qam theirs || return 1
  git checkout -q main
  printf 'pub fn one() -> Int {\n  11\n}\n\npub fn three() -> Int {\n  30 + 3\n}\n' | "$next" edit pkg numbers || return 1
  git -c user.name=check -c user.email=check@localhost commit -qam ours || return 1
  git diff HEAD~1 | grep -q '^+  30 + 3' || { echo "git diff does not show the module as code"; return 1; }
  git -c user.name=check -c user.email=check@localhost merge theirs && { echo "the merge reports no conflict"; return 1; }
  git status --short | grep -q '^UU pkg/numbers.strata' || { echo "git does not list the module as conflicted"; return 1; }
  "$next" view pkg numbers > merged.txt || return 1
  for line in '  11' '  22' '<<<<<<< ours' '  30 + 3' '=======' '  33' '>>>>>>> theirs' 'pub fn four() -> Int {'; do
    grep -qxF -- "$line" merged.txt || { echo "the merged module lacks: $line"; cat merged.txt; return 1; }
  done
  "$next" check pkg && { echo "check accepts a conflict"; return 1; }
  "$next" build pkg --backend llvm -o "$repo/out" && { echo "build accepts a conflict"; return 1; }
  printf 'pub fn three() -> Int {\n  333\n}\n' | "$next" edit pkg numbers || return 1
  "$next" check pkg || return 1
  "$next" build pkg --backend llvm -o "$repo/out" || return 1
  git add -A && git -c user.name=check -c user.email=check@localhost commit -qm merged
}

# Two branches each edit a module of a chain `first` <- `second` <- `third`
# (each uses the one before): theirs changes an interface of `first`, ours a
# body of `second`. Merged, `second` is ours with the stamp of the old
# `first`: `check` reads it again, with `third` that uses it, and passes.
# Then a file taken whole from a branch that stored the package apart (with
# other ids) leaves a reference to nothing, and `check` names it.
git_stale() {
  local repo="$root/next/target/git-stale" commit="git -c user.name=check -c user.email=check@localhost commit -q"
  rm -rf "$repo" && mkdir -p "$repo/pkg" && cd "$repo" || return 1
  export NEXT_CORE="$core" NEXT_STD="$std"
  git init -q -b main . && printf 'name = "pkg"\n' > pkg/strata.toml || return 1
  printf 'pub type Unit = { pub size: Int }\n\npub fn unit() -> Unit {\n  Unit { size: 3 }\n}\n' > pkg/first.st
  printf 'use first.{Unit, unit}\n\npub type Box = { pub unit: Unit, pub count: Int }\n\npub fn box() -> Box {\n  Box { unit: unit(), count: 1 }\n}\n' > pkg/second.st
  printf 'use second.box\n\npub fn total() -> Int {\n  box().count + box().unit.size\n}\n' > pkg/third.st
  cp -R pkg apart
  "$next" store pkg --seed '' --remove-text > /dev/null || return 1
  "$next" setup-git pkg "$next" > /dev/null || return 1
  git add pkg && $commit -m base || return 1
  git checkout -q -b theirs
  printf 'pub fn unit(size: Int = 4) -> Unit {\n  Unit { size }\n}\n' | "$next" edit pkg first > /dev/null || return 1
  $commit -am theirs || return 1
  git checkout -q main
  printf 'pub fn box() -> Box {\n  Box { unit: unit(), count: 2 }\n}\n' | "$next" edit pkg second > /dev/null || return 1
  $commit -am ours || return 1
  git -c user.name=check -c user.email=check@localhost merge -q theirs || { echo "the merge has a conflict"; return 1; }
  "$next" check pkg > checked.txt 2>&1 || { echo "check fails after the merge:"; cat checked.txt; return 1; }
  grep -q 'checked again' checked.txt && ! grep -q ' 0 checked again' checked.txt || { echo "no stale module was read again:"; cat checked.txt; return 1; }
  "$next" view pkg second | grep -q 'count: 2' && "$next" view pkg first | grep -q 'size: Int = 4' || { echo "the merge lost a side"; return 1; }
  # the same package stored apart, with other ids: one of its files taken whole
  "$next" store apart --seed other --remove-text > /dev/null || return 1
  cp apart/first.strata pkg/first.strata
  "$next" check pkg > dangling.txt 2>&1 && { echo "check accepts a file whose ids the others do not name"; return 1; }
  grep -q 'which that module does not hold' dangling.txt || { echo "check does not name the reference to nothing:"; cat dangling.txt; return 1; }
}

for part in $parts; do
  case $part in
    check)
      step "check core and std" run 4000 300 "$next" check "$root/next/examples/run/hello" --core "$core" --std "$std"
      for package in compiler-next; do
        step "check $package" run "$cap" 600 "$next" check "$root/next/$package" --core "$core" --std "$std"
      done ;;
    packages)
      step "packages with dependencies" packages
      step "holes listed, and refused by build and test" holes ;;
    examples)
      for folder in "$root"/next/examples/run/*/; do
        folder=${folder%/}
        [ -f "$folder/strata.toml" ] || continue
        case " $not_yet " in
          *" $(basename "$folder") "*) echo "gap   example $(basename "$folder"): the LLVM backend does not build it yet" ;;
          *) step "example $(basename "$folder")" example "$folder" ;;
        esac
      done ;;
    fix)
      step "fix" fixed ;;
    kernel)
      step "the sample laws through verify" env NEXT="$next" "$root/next/tools/kernel-check.sh" ;;
    tests)
      for expected in "$root"/next/examples/run/*/expected-tests.txt; do
        folder=$(dirname "$expected")
        step "test the example $(basename "$folder")" tests "$folder" "$expected"
      done
      step "test compiler-next" tests "$root/next/compiler-next" ;;
    integration)
      integration=1
      for expected in "$root"/next/examples/run/*/expected-integration-tests.txt; do
        folder=$(dirname "$expected")
        step "integration tests of the example $(basename "$folder")" tests "$folder" "$expected"
      done
      step "integration tests of compiler-next" tests "$root/next/compiler-next"
      integration= ;;
    store)
      step "the compiler from its module files" stored ;;
    merge)
      step "git merges module files" git_merge
      step "check after a merge reads stale modules again" git_stale ;;
    *) echo "check.sh: no part \`$part\` (check, packages, examples, fix, kernel, tests, integration, store, merge)"; exit 2 ;;
  esac
done
exit $failed
