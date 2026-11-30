#!/bin/bash
# The bootstrap of the new compiler, from the lab-built `next0` (the seed):
#   next0 (next/compiler, built by the lab's strata) checks next/compiler-next
#   next0 builds it                                  -> next1
#   next1 builds and runs next/examples/run, and their tests
#   next1 emits the lab text of its own source: the same bytes as next0's
#   next1 builds its own source                      -> next2
#   next2 emits the same bytes again (the fixed point)
# Everything is written under target/next-bootstrap, outside the package
# folder. Heavy commands run under GUARD when there is one. Each step prints
# its time. NEXT0 names a seed already built, to skip building it.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }

out="$root/target/next-bootstrap"
source="$root/next/compiler-next"
mkdir -p "$out"
export NEXT_CORE="$root/next/core"
export NEXT_STD="$root/next/std"
export STRATA_JOBS=${STRATA_JOBS:-4}

# step NAME COMMAND…: runs the command, its output in $out/NAME.log; prints
# the time it took, and stops the bootstrap when it fails.
step() {
  local name=$1; shift
  local start=$SECONDS
  if "$@" > "$out/$name.log" 2>&1; then
    printf '%-44s %4d s\n' "$name" $((SECONDS - start))
  else
    printf '%-44s failed after %d s\n' "$name" $((SECONDS - start))
    grep -v '^warning' "$out/$name.log" | tail -30
    exit 1
  fi
}

next0=${NEXT0:-}
if [ -z "$next0" ]; then
  next0="$root/next/compiler/target/next0"
  mkdir -p "$root/next/compiler/target"
  (cd "$root/next/compiler" && step "lab builds next0" run 4000 600 strata build --no-verify -o target/next0) || exit 1
fi

step "next0 checks compiler-next" run 4000 600 "$next0" check "$source"
step "next0 builds next1" run 4000 900 "$next0" build "$source" -o "$out/next1"
step "next1 checks compiler-next" run 4000 600 "$out/next1" check "$source"
step "next1 runs the examples and their tests" env NEXT="$out/next1" "$root/next/tools/run-examples.sh"
step "next0 emits compiler-next" run 4000 600 "$next0" emit "$source" -o "$out/own0.lab.st"
step "next1 emits compiler-next" run 4000 600 "$out/next1" emit "$source" -o "$out/own1.lab.st"
step "next1's text is next0's" cmp "$out/own0.lab.st" "$out/own1.lab.st"
step "next1 builds next2" run 4000 900 "$out/next1" build "$source" -o "$out/next2"
step "next2 emits compiler-next" run 4000 600 "$out/next2" emit "$source" -o "$out/own2.lab.st"
step "next2's text is next1's (the fixed point)" cmp "$out/own1.lab.st" "$out/own2.lab.st"
echo "the fixed point holds: $out/next2"
