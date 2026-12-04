#!/bin/bash
# The checks of the task runtime (SPEC.md 9.16: its laws are tested):
#   c          next/runtime/tests/run.sh: the C tests plain, under the address
#              and thread sanitizers, and under the seeded scheduler
#   sanitized  each example next/examples/run/tasks_* built through LLVM, its
#              LLVM text linked with the runtime under the address sanitizer
#              and under the thread sanitizer, and run: the expected output,
#              and no report of a sanitizer
#   seeds      each example that waits on no real time run under SEEDS seeds
#              of the seeded scheduler (default 200): the expected output with
#              every seed, and each seed twice gives one order of tasks
# A name given runs that part only. Heavy commands run under the guard.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
next="$root/next/target/next"
core="$root/next/core"
std="$root/next/std"
runtime="$root/next/runtime/runtime.c"
out="$root/next/target/tasks-check"
mkdir -p "$out"
# Apple's clang gives sanitized programs that hang at start on some systems: LLVM's is used when there is one
cc=clang
sysroot=""
for candidate in /opt/homebrew/opt/llvm/bin/clang /usr/local/opt/llvm/bin/clang; do [ -x "$candidate" ] && cc=$candidate && break; done
[ "$cc" != clang ] && command -v xcrun > /dev/null && sysroot="-isysroot $(xcrun --show-sdk-path)"
parts=${*:-c sanitized seeds}
failed=0
# the examples that end on their own, with exit code 0
examples="tasks_shared tasks_lambda tasks_reply tasks_ping_pong tasks_pipeline tasks_select tasks_race tasks_supervised tasks_placed tasks_memory tasks_stress"
# those that wait on no real time and start no thread of their own: one seed gives one order
seeded="tasks_shared tasks_lambda tasks_reply tasks_ping_pong tasks_pipeline tasks_select tasks_supervised tasks_memory tasks_stress"

build() {  # build NAME: the example's program and LLVM text in $out
  run 4000 300 "$next" build "$root/next/examples/run/$1" --core "$core" --std "$std" --backend llvm --runtime "$runtime" -o "$out/$1" > "$out/$1.build" 2>&1 || { echo "FAIL build $1"; tail -5 "$out/$1.build"; failed=1; return 1; }
}

for part in $parts; do
  case $part in
    c)
      "$root/next/runtime/tests/run.sh" || failed=1 ;;
    sanitized)
      for name in $examples; do
        build "$name" || continue
        for kind in address thread; do
          # the thread sanitizer's own runtime never returns with a thread 200000 calls deep (tasks_placed); with 2000 it passes
          [ "$name" = tasks_placed ] && [ "$kind" = thread ] && { echo "gap   $name under the thread sanitizer: the sanitizer hangs on its 200000 calls deep"; continue; }
          $cc $sysroot -O1 -g -fsanitize=$kind -Wno-override-module -o "$out/$name.$kind" "$out/$name.ll" "$runtime" 2> "$out/$name.$kind.build" || { echo "FAIL link $name under $kind"; tail -5 "$out/$name.$kind.build"; failed=1; continue; }
          (cd "$root/next/examples/run/$name" && run 3000 300 "$out/$name.$kind" > "$out/$name.$kind.out" 2> "$out/$name.$kind.err")
          code=$?
          if [ $code -ne 0 ] || ! diff -q "$root/next/examples/run/$name/expected.txt" "$out/$name.$kind.out" > /dev/null || grep -q -E "ERROR: |WARNING: ThreadSanitizer|runtime error" "$out/$name.$kind.err"; then
            echo "FAIL $name under the $kind sanitizer (exit $code)"; head -30 "$out/$name.$kind.err"; failed=1
          else
            echo "ok    $name under the $kind sanitizer"
          fi
        done
      done ;;
    seeds)
      count=${SEEDS:-200}
      for name in $seeded; do
        build "$name" || continue
        bad=0
        for seed in $(seq 1 "$count"); do
          first=$(cd "$root/next/examples/run/$name" && STRATA_SEED=$seed STRATA_SCHEDULE=1 perl -e 'alarm 60; exec @ARGV' "$out/$name" 2>&1)
          again=$(cd "$root/next/examples/run/$name" && STRATA_SEED=$seed STRATA_SCHEDULE=1 perl -e 'alarm 60; exec @ARGV' "$out/$name" 2>&1)
          if [ "$first" != "$again" ]; then echo "FAIL $name: seed $seed does not replay"; bad=1; fi
          if [ "$(echo "$first" | grep -v '^schedule: ')" != "$(cat "$root/next/examples/run/$name/expected.txt")" ]; then echo "FAIL $name: seed $seed gives another output"; echo "$first" | head -5; bad=1; fi
        done
        orders=$(for seed in $(seq 1 "$count"); do (cd "$root/next/examples/run/$name" && STRATA_SEED=$seed STRATA_SCHEDULE=1 "$out/$name" 2>&1 | grep '^schedule: '); done | sort -u | wc -l | tr -d ' ')
        if [ $bad -eq 0 ]; then echo "ok    $name under $count seeds: $orders orders of tasks"; else failed=1; fi
      done ;;
    *) echo "tasks-check.sh: no part \`$part\` (c, sanitized, seeds)"; exit 2 ;;
  esac
done
[ $failed -eq 0 ] && echo "all passed"
exit $failed
