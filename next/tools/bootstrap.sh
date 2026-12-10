#!/bin/bash
# Builds the compiler with itself: next/compiler-next through LLVM, to
# next/target/next.
#   seed    a `next` binary: $NEXT_SEED, else this worktree's last build,
#           else ~/.cache/strata-next/seed. With none, the bootstrap stops:
#           next/README.md says how to make one from nothing.
#   stage 1 the seed builds next/compiler-next   -> next/target/stage1/next
#   stage 2 stage 1 builds it                    -> next/target/next
#   The LLVM texts of the two stages must be the same bytes. When the seed is
#   an older compiler they may differ; then stage 3 (stage 2 builds it) must
#   give stage 2's text.
# The built compiler replaces the shared seed only with NEXT_UPDATE_SEED=1. Heavy commands run under
# GUARD when there is one (NEXT_BUILD_MB is its cap for a build of the
# compiler). Each step prints its time; its output is in next/target/logs.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }

shared_seed=$HOME/.cache/strata-next/seed
seed=${NEXT_SEED:-$shared_seed}
cap=${NEXT_BUILD_MB:-4000}
source="$root/next/compiler-next"
target="$root/next/target"
logs="$target/logs"
mkdir -p "$logs" "$target/stage1" "$target/stage3"
# A worktree's own last build is its seed, before the shared one.
if [ -z "${NEXT_SEED:-}" ] && [ -x "$target/next" ]; then
  cp "$target/next" "$target/own-seed" && seed="$target/own-seed"
fi
export STRATA_JOBS=${STRATA_JOBS:-4}

# step NAME COMMAND…: runs the command, its output in the logs; prints the
# time it took, and stops the bootstrap when it fails.
step() {
  local name=$1; shift
  local start=$SECONDS
  if "$@" > "$logs/$name.log" 2>&1; then
    printf '%-44s %4d s\n' "$name" $((SECONDS - start))
  else
    printf '%-44s failed after %d s\n' "$name" $((SECONDS - start))
    grep -v '^warning' "$logs/$name.log" | tail -30
    exit 1
  fi
}

# build COMPILER FOLDER: the compiler builds next/compiler-next through LLVM
# into FOLDER/next, beside its LLVM text FOLDER/next.ll. `--backend llvm` is
# for older seeds, which built through the lab by default.
build() {
  run "$cap" 900 "$1" build "$source" --core "$root/next/core" --std "$root/next/std" \
    --backend llvm --runtime "${3:-$root/next/runtime/runtime.c}" -o "$2/next"
}

if [ ! -x "$seed" ]; then
  echo "no seed: set NEXT_SEED to a \`next\` binary, or make one from the tag next-lab-front-end (next/README.md)"
  exit 1
fi
# a seed older than core.pages' C names (strata_allocate in Strata) links stage 1 with the runtime of its time: NEXT_SEED_RUNTIME, its runtime.c
step "the seed builds stage 1" build "$seed" "$target/stage1" "${NEXT_SEED_RUNTIME:-}"
step "stage 1 builds stage 2" build "$target/stage1/next" "$target"
if cmp -s "$target/stage1/next.ll" "$target/next.ll"; then
  echo "the fixed point holds: stages 1 and 2 give the same LLVM text ($(wc -c < "$target/next.ll" | tr -d ' ') bytes)"
else
  step "stage 2 builds stage 3" build "$target/next" "$target/stage3"
  if cmp -s "$target/next.ll" "$target/stage3/next.ll"; then
    echo "the fixed point holds: stages 2 and 3 give the same LLVM text (the seed's differed)"
  else
    echo "no fixed point: the LLVM texts of stages 2 and 3 differ"
    exit 1
  fi
fi
# The shared seed serves every worktree, so a branch's build never replaces
# it: only NEXT_UPDATE_SEED=1 does (run from main after a merge).
if [ "${NEXT_UPDATE_SEED:-0}" = 1 ]; then
  mkdir -p "$(dirname "$shared_seed")" && cp "$target/next" "$shared_seed.new" && mv "$shared_seed.new" "$shared_seed"
  echo "built $target/next, now the shared seed too ($shared_seed)"
else
  echo "built $target/next (the shared seed is unchanged; NEXT_UPDATE_SEED=1 replaces it)"
fi
