#!/bin/bash
# Builds the compiler with itself: compiler through LLVM, to
# target/strata.
#   seed    a `strata` binary: $STRATA_SEED, else this worktree's last build,
#           else ~/.cache/strata-next/seed. With none, the bootstrap stops:
#           README.md says how to make one from nothing.
#   stage 1 the seed builds compiler   -> target/stage1/strata
#   stage 2 stage 1 builds it                    -> target/strata
#   then stage 2 builds it again linked whole (`--whole`) -> target/strata
#   The LLVM texts of the two stages must be the same bytes. When the seed is
#   an older compiler they may differ; then stage 3 (stage 2 builds it) must
#   give stage 2's text, else stage 4 (stage 3 builds it) must give stage 3's,
#   and stage 3 is the build.
# The built compiler replaces the shared seed only with STRATA_UPDATE_SEED=1. Heavy commands run under
# GUARD when there is one (STRATA_BUILD_MB is its cap for a build of the
# compiler). Each step prints its time; its output is in target/logs.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }

shared_seed=$HOME/.cache/strata-next/seed
seed=${STRATA_SEED:-$shared_seed}
cap=${STRATA_BUILD_MB:-4000}
source="$root/compiler"
target="$root/target"
logs="$target/logs"
mkdir -p "$logs" "$target/stage1" "$target/stage3"
# A worktree's own last build is its seed, before the shared one.
if [ -z "${STRATA_SEED:-}" ] && [ -x "$target/strata" ]; then
  cp "$target/strata" "$target/own-seed" && seed="$target/own-seed"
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

# build COMPILER FOLDER [RUNTIME] [FLAG]: the compiler builds compiler through
# LLVM into FOLDER/strata, beside its LLVM text FOLDER/strata.ll when FLAG is
# `--emit-llvm`.
# `--backend llvm` is for older seeds, which built through the lab by default.
build() {
  run "$cap" 900 "$1" build "$source" --core "$root/core" --std "$root/std" \
    --backend llvm --runtime "${3:-$root/runtime/runtime.c}" ${4:+"$4"} -o "$2/strata"
}

if [ ! -x "$seed" ]; then
  echo "no seed: set STRATA_SEED to a \`strata\` binary, or make one from the tag next-lab-front-end (README.md)"
  exit 1
fi
# a seed older than core.pages' C names (strata_allocate in Strata) links stage 1 with the runtime of its time: STRATA_SEED_RUNTIME, its runtime.c
step "the seed builds stage 1" build "$seed" "$target/stage1" "${STRATA_SEED_RUNTIME:-}" --emit-llvm
step "stage 1 builds stage 2" build "$target/stage1/strata" "$target" "" --emit-llvm
if cmp -s "$target/stage1/strata.ll" "$target/strata.ll"; then
  echo "the fixed point holds: stages 1 and 2 give the same LLVM text ($(wc -c < "$target/strata.ll" | tr -d ' ') bytes)"
else
  step "stage 2 builds stage 3" build "$target/strata" "$target/stage3" "" --emit-llvm
  if cmp -s "$target/strata.ll" "$target/stage3/strata.ll"; then
    echo "the fixed point holds: stages 2 and 3 give the same LLVM text (the seed's differed)"
  else
    # a change to the compiler's data layout reaches the program identity one stage late
    mkdir -p "$target/stage4"
    step "stage 3 builds stage 4" build "$target/stage3/strata" "$target/stage4" "" --emit-llvm
    if cmp -s "$target/stage3/strata.ll" "$target/stage4/strata.ll"; then
      cp "$target/stage3/strata" "$target/strata" && cp "$target/stage3/strata.ll" "$target/strata.ll"
      echo "the fixed point holds: stages 3 and 4 give the same LLVM text (stage 3 is the build)"
    else
      echo "no fixed point: the LLVM texts of stages 3 and 4 differ"
      exit 1
    fi
  fi
fi
# a native-built compiler must give the LLVM text the LLVM-built one gives, so a native seed builds the same release
mkdir -p "$target/native/again"
step "stage 2 builds itself natively" run "$cap" 900 env STRATA_BACKEND=native "$target/strata" build "$source" --core "$root/core" --std "$root/std" \
  --runtime "$root/runtime/runtime.c" -o "$target/native/strata"
step "the native build builds stage 2 again" build "$target/native/strata" "$target/native/again" "" --emit-llvm
if cmp -s "$target/strata.ll" "$target/native/again/strata.ll"; then
  echo "the native build is stable: its LLVM text is stage 2's"
  rm -rf "$target/native"
else
  echo "unstable: the native-built compiler gives other LLVM text than stage 2 ($target/native/again/strata.ll)"
  exit 1
fi
# The fixed point is of the module-by-module (dev) build; the compiler kept is
# stage 2 built again linked whole (`--whole`): LLVM's passes over the whole
# program, inlining across modules. target/strata.ll stays stage 2's text.
mkdir -p "$target/whole"
step "stage 2 builds itself linked whole" run "${STRATA_WHOLE_MB:-12000}" 900 "$target/strata" build "$source" \
  --core "$root/core" --std "$root/std" --runtime "$root/runtime/runtime.c" --whole -o "$target/whole/strata"
mv "$target/whole/strata" "$target/strata"
# The shared seed serves every worktree, so a branch's build never replaces
# it: only STRATA_UPDATE_SEED=1 does (run from main after a merge).
if [ "${STRATA_UPDATE_SEED:-0}" = 1 ]; then
  mkdir -p "$(dirname "$shared_seed")" && cp "$target/strata" "$shared_seed.new" && mv "$shared_seed.new" "$shared_seed"
  echo "built $target/strata, now the shared seed too ($shared_seed)"
else
  echo "built $target/strata (the shared seed is unchanged; STRATA_UPDATE_SEED=1 replaces it)"
fi
