#!/bin/bash
# The task runtime's C tests (tasks_test.c): every test plain, under the
# address sanitizer and under the thread sanitizer, then the tests that need
# no real time under the seeded scheduler with many seeds, each seed twice.
#   run.sh [plain|asan|tsan|seeds|measure]…   (default: plain asan tsan seeds)
# The test links against core (the allocator, walks and records the runtime calls), built
# by `strata` from an empty program. SEEDS=N sets how many seeds (default 200).
# Every run goes through the guard.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
guard=/Users/neosapien/dev/strata/.claude/guard.sh
# guarded CAP_MB SECONDS COMMAND…: through the guard where there is one
guarded() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
out="${TMPDIR:-/tmp}/strata-tasks-test"
rm -rf "$out/core"
mkdir -p "$out"
# Apple's clang gives sanitized programs that hang at start on this macOS: LLVM's is used when there is one
cc=${CC:-clang}
sysroot=""
if [ -z "${CC:-}" ]; then
  for candidate in /opt/homebrew/opt/llvm/bin/clang /usr/local/opt/llvm/bin/clang; do [ -x "$candidate" ] && cc=$candidate && break; done
  [ "$cc" != clang ] && command -v xcrun > /dev/null && sysroot="-isysroot $(xcrun --show-sdk-path)"
fi
parts="${*:-plain asan tsan seeds}"
failed=0

# core's routines the runtime calls (the allocator, walks, records): the LLVM text of an empty program built by
# `strata` ($STRATA, else the repository's target/strata), split into its modules, its `main` renamed
core_parts() {
  [ -f "$out/core/part1.ll" ] && return
  local strata=${STRATA:-$root/target/strata} program="$out/core/empty"
  mkdir -p "$program"
  printf 'fn main() {\n}\n' > "$program/main.strata"
  printf '[package]\nname = "empty"\n' > "$program/strata.toml"
  (cd "$program" && guarded 3000 300 "$strata" build . --core "$root/core" --std "$root/std" --runtime "$root/runtime/runtime.c" -o "$program/empty" --emit-llvm) || { echo "build of core failed"; exit 1; }
  sed 's/@main(/@strata_empty_main(/' "$program/empty.ll" | (cd "$out/core" && awk '/^; ModuleID/ { n++ } { print > ("part" n ".ll") }')
}

build() {  # build NAME FLAGS…
  local name=$1; shift
  core_parts
  "$cc" $sysroot -O1 -g -fno-omit-frame-pointer -Wall -Wextra -Wno-unused-function -Wno-infinite-recursion -include stdarg.h "$@" "$here/tasks_test.c" "$out"/core/part*.ll -o "$out/$name" -lpthread || { echo "build $name failed"; exit 1; }
}

tests=$(cd "$here/expected" && ls | sed 's/\.txt$//')

# check NAME BINARY TEST [ENV…]: runs the test and compares its output
check() {
  local label=$1 binary=$2 test=$3; shift 3
  (for setting in "$@"; do export "$setting"; done; guarded 3000 120 "$out/$binary" "$test") > "$out/$label.out" 2> "$out/$label.err"
  local code=$?
  if [ $code -ne 0 ] || ! diff -q "$here/expected/$test.txt" "$out/$label.out" > /dev/null || grep -q -E "ERROR: |WARNING: ThreadSanitizer|runtime error" "$out/$label.err"; then
    echo "FAIL $label (exit $code)"; head -20 "$out/$label.err"; diff "$here/expected/$test.txt" "$out/$label.out" | head -5
    failed=1
  fi
}

# check_panic LABEL BINARY TEST TEXT…: the test ends with exit 3 and each text on standard error
check_panic() {
  local label=$1 binary=$2 test=$3; shift 3
  guarded 3000 60 "$out/$binary" "$test" > "$out/$label.out" 2> "$out/$label.err"
  local code=$?
  local ok=1
  [ $code -eq 3 ] || ok=0
  for text in "$@"; do grep -q -F -- "$text" "$out/$label.err" || ok=0; done
  grep -q -E "ERROR: |WARNING: ThreadSanitizer" "$out/$label.err" && ok=0
  if [ $ok -eq 0 ]; then echo "FAIL $label (exit $code)"; head -20 "$out/$label.err"; failed=1; fi
}

variant() {  # variant NAME: builds and runs every test
  local name=$1 flags=""
  [ "$name" = asan ] && flags="-fsanitize=address,undefined"
  [ "$name" = tsan ] && flags="-fsanitize=thread"
  build "test-$name" $flags
  for test in $tests; do
    local many=100000
    [ "$name" != plain ] && many=5000
    check "$name-$test" "test-$name" "$test" STRATA_CARRIERS=4 TASKS=$many
  done
  check_panic "$name-panic" "test-$name" panic "panic: the child gave up" "in panics"
  check_panic "$name-deadlock" "test-$name" deadlock "panic: a deadlock" "task 0 (the program's first) waits on the end of a scope, in test_deadlock" "waits on \`recv\` of a channel with 1 sender copy left, in " "awaits_the_channel"
  echo "$name: done"
}

seeds() {
  build test-plain
  local count=${SEEDS:-200}
  # with the virtual clock nothing waits on real time: each seed must replay the same schedule
  for test in spawn_await pipeline stress memory_regions virtual_clock blocking_order; do
    for seed in $(seq 1 "$count"); do
      check "seed-$test" test-plain "$test" STRATA_DETERMINISTIC_SCHEDULE=$seed STRATA_VIRTUAL_CLOCK=1 ORDER=1 STRATA_SCHEDULE=1
      cat "$out/seed-$test.out" "$out/seed-$test.err" > "$out/seed-$test.first"
      check "seed-$test" test-plain "$test" STRATA_DETERMINISTIC_SCHEDULE=$seed STRATA_VIRTUAL_CLOCK=1 ORDER=1 STRATA_SCHEDULE=1
      cat "$out/seed-$test.out" "$out/seed-$test.err" | cmp -s "$out/seed-$test.first" - || { echo "FAIL seed $seed of $test does not replay"; failed=1; }
    done
  done
  # a task that never waits holds a virtual clock still: these run on the real one, seeded, without the replay
  for test in race select supervised; do
    for seed in $(seq 1 $((count / 10 + 1))); do check "seed-$test" test-plain "$test" STRATA_DETERMINISTIC_SCHEDULE=$seed; done
  done
  echo "seeds: $count each"
}

for part in $parts; do
  case $part in
    plain|asan|tsan) variant "$part" ;;
    seeds) seeds ;;
    measure)
      build test-plain -O2
      for test in spawn_cost ping_pong many; do MEASURE=1 STRATA_CARRIERS=4 guarded 4000 120 "$out/test-plain" "$test" 2>&1 >/dev/null | grep measure; done ;;
  esac
done
[ $failed -eq 0 ] && echo "all passed"
exit $failed
