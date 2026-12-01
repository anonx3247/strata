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
#                output, and no block left at the end
#   kernel       next/tools/kernel-check.sh: the kernel's goals, the laws of
#                next/examples/laws proven from their text, none of
#                next/examples/laws-refused proven
#   next test    where there are tests: the examples with an
#                expected-tests.txt, and
#                compiler-next (the laws as tests: lexer, parser, elaborate,
#                printer and binary round trips over the samples). The
#                tests that fail must be those of the package's
#                known-failures.txt, no more and no fewer.
#   store        core, std and compiler-next copied to
#                next/target/stored, each stored as module files by one
#                `next store`, their text removed, each checked from its
#                files, and the compiler built from them: its LLVM text must
#                be next/target/next.ll, the build from text; then
#                `check --full` on each: the modules whose text does not
#                read back as the stored tree are those of
#                compiler-next/known-round-trips.txt
# A name given runs that part only: check, packages, examples, kernel, tests, store. Heavy commands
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
parts=${*:-check packages examples kernel tests store}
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
  run 4000 300 "$next" build "$folder" --core "$core" --std "$std" --runtime "$runtime" -o "$out/program" || return 1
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

# tests FOLDER [EXPECTED]: `next test` in the folder, through LLVM; against
# the expected lines (each test's, the count and the exit code) when there
# are some.
tests() {
  local folder=$1 expected=${2:-} code
  mkdir -p "$folder/.next"
  (cd "$folder" && run "$cap" 900 "$next" test . --core "$core" --std "$std" --runtime "$runtime" > .next/tests.txt 2>&1)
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
  local trial="$root/next/target/stored" package
  rm -rf "$trial"
  mkdir -p "$trial/out"
  cp -R "$core" "$trial/core" && cp -R "$std" "$trial/std" && cp -R "$root/next/compiler-next" "$trial/compiler-next" || return 1
  rm -rf "$trial/compiler-next/.next"
  for package in core std compiler-next; do
    NEXT_CORE="$trial/core" NEXT_STD="$trial/std" run "$cap" 900 "$next" store "$trial/$package" --seed '' > "$trial/$package.txt" || { cat "$trial/$package.txt"; return 1; }
  done
  find "$trial" -name '*.st' -delete
  for package in core std compiler-next; do
    NEXT_CORE="$trial/core" NEXT_STD="$trial/std" run "$cap" 600 "$next" check "$trial/$package" || return 1
  done
  NEXT_CORE="$trial/core" NEXT_STD="$trial/std" run "$cap" 900 "$next" build "$trial/compiler-next" \
    --backend llvm --runtime "$runtime" -o "$trial/out/next" || return 1
  cmp "$trial/out/next.ll" "$root/next/target/next.ll" || return 1
  # every stored module read again from its printed text (SPEC.md 2.11): the
  # modules that do not round-trip are those of known-round-trips.txt
  for package in core std compiler-next; do
    NEXT_CORE="$trial/core" NEXT_STD="$trial/std" run "$cap" 600 "$next" check "$trial/$package" --full 2>&1 \
      | grep -v '^ok: ' | sed -E -e 's/^([A-Za-z0-9_.]+) \(as stored\):.*/\1/' -e 's|^.*/([^/]+)\.strata:.*|\1|' | sed "s/^/$package /"
  done | sort -u > "$trial/round-trips.txt"
  diff -u <(grep -v '^#' "$root/next/compiler-next/known-round-trips.txt" | sort -u) "$trial/round-trips.txt"
}

for part in $parts; do
  case $part in
    check)
      step "check core and std" run 4000 300 "$next" check "$root/next/examples/run/hello" --core "$core" --std "$std"
      for package in compiler-next; do
        step "check $package" run "$cap" 600 "$next" check "$root/next/$package" --core "$core" --std "$std"
      done ;;
    packages)
      step "packages with dependencies" packages ;;
    examples)
      for folder in "$root"/next/examples/run/*/; do
        folder=${folder%/}
        [ -f "$folder/strata.toml" ] || continue
        case " $not_yet " in
          *" $(basename "$folder") "*) echo "gap   example $(basename "$folder"): the LLVM backend does not build it yet" ;;
          *) step "example $(basename "$folder")" example "$folder" ;;
        esac
      done ;;
    kernel)
      step "the kernel's goals and the laws" env NEXT="$next" "$root/next/tools/kernel-check.sh" ;;
    tests)
      for expected in "$root"/next/examples/run/*/expected-tests.txt; do
        folder=$(dirname "$expected")
        step "test the example $(basename "$folder")" tests "$folder" "$expected"
      done
      step "test compiler-next" tests "$root/next/compiler-next" ;;
    store)
      step "the compiler from its module files" stored ;;
    *) echo "check.sh: no part \`$part\` (check, packages, examples, kernel, tests, store)"; exit 2 ;;
  esac
done
exit $failed
