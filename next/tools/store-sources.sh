#!/bin/bash
# Converts packages from `.st` text to module files (`NAME.strata`), and
# proves the conversion:
#
#   next/tools/store-sources.sh [--in-place] [--edit-back N] PACKAGE…
#
# The packages are given in dependency order (core, std, then the others). A
# package whose folder is named `core` or `std` is the core or the std of
# those after it; otherwise next/core and next/std are.
#
# Without --in-place nothing given is changed: each package is copied to
# next/target/store-sources/NAME and converted there. With --in-place the
# packages themselves are converted, and their `.st` files removed.
#
#   1  each program among the packages (a `main.st` with `fn main`) is built
#      from its text: the LLVM text to compare with
#   2  `next store PACKAGE --seed '' --remove-text`: every module stored and
#      its text removed in one write, all or nothing. The seed '' draws the
#      ids a text load draws, so the build from module files is the build
#      from text
#   3  no `.st` file is left; `next check` passes from the module files, and
#      `next check --full` reads every module back from its printed text as
#      the tree it holds
#   4  each program is built from its module files alone: the same LLVM text
#   5  `next view` of each module, given back to `next edit`, leaves every
#      module file of the package the same bytes: the same module, the same
#      ids. An edit checks every module that uses the one edited, so this is
#      the long step: --edit-back N does the first N modules of each package
#      (0 none; all by default)
#
# Heavy commands run under GUARD when there is one. Exit code 1 when a step
# fails; with --in-place a failure after step 2 leaves the package converted.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
next=${NEXT:-$root/next/target/next}
cap=${NEXT_BUILD_MB:-4000}
runtime="$root/next/runtime/runtime.c"
trial="$root/next/target/store-sources"

in_place=0
edit_back=all
packages=()
while [ $# -gt 0 ]; do
  case $1 in
    --in-place) in_place=1 ;;
    --edit-back) shift; edit_back=$1 ;;
    -*) echo "store-sources.sh: no option $1" >&2; exit 2 ;;
    *) packages+=("$(cd "$1" && pwd)") || exit 2 ;;
  esac
  shift
done
[ ${#packages[@]} -gt 0 ] || { sed -n '2,6p' "$0" >&2; exit 2; }
[ -x "$next" ] || { echo "store-sources.sh: no compiler at $next (next/tools/bootstrap.sh builds it)" >&2; exit 1; }

rm -rf "$trial"
mkdir -p "$trial/out"
fail() { echo "FAIL  $*"; exit 1; }
step() { printf 'ok    %-58s %4d s\n' "$1" $((SECONDS - started)); }

# core_of FOLDER…, std_of FOLDER…: the core and the std among these folders,
# else the repository's.
core_of() { local f; for f in "$@"; do [ "$(basename "$f")" = core ] && { echo "$f"; return; }; done; echo "$root/next/core"; }
std_of() { local f; for f in "$@"; do [ "$(basename "$f")" = std ] && { echo "$f"; return; }; done; echo "$root/next/std"; }
is_program() { [ -f "$1/main.st" ] && grep -q '^fn main' "$1/main.st"; }
# module_of PACKAGE FILE: the module a module file holds, as a selector.
module_of() {
  local path=${2#"$1"/}
  path=${path%.strata}
  path=${path%/module}
  echo "${path//\//.}"
}

# 1: the programs built from text
programs=()
for package in "${packages[@]}"; do
  if is_program "$package"; then
    started=$SECONDS
    name=$(basename "$package")
    NEXT_CORE=$(core_of "${packages[@]}") NEXT_STD=$(std_of "${packages[@]}") \
      run "$cap" 900 "$next" build "$package" --backend llvm --runtime "$runtime" -o "$trial/out/$name.text" \
      > "$trial/out/$name.text.log" 2>&1 || { tail -20 "$trial/out/$name.text.log"; fail "$name does not build from its text"; }
    programs+=("$name")
    step "$name built from text"
  fi
done

# the folders converted: the packages, or their copies
folders=()
for package in "${packages[@]}"; do
  if [ $in_place = 1 ]; then
    folders+=("$package")
  else
    name=$(basename "$package")
    [ ! -e "$trial/$name" ] || fail "two packages are named $name: convert them one run each, or --in-place"
    cp -R "$package" "$trial/$name" || exit 1
    rm -rf "$trial/$name/.next" "$trial/$name/.strata"
    folders+=("$trial/$name")
  fi
done
export NEXT_CORE=$(core_of "${folders[@]}") NEXT_STD=$(std_of "${folders[@]}")

# 2: stored, the text removed in the same write
for folder in "${folders[@]}"; do
  started=$SECONDS
  name=$(basename "$folder")
  run "$cap" 900 "$next" store "$folder" --seed '' --remove-text > "$trial/out/$name.store.log" 2>&1 \
    || { tail -20 "$trial/out/$name.store.log"; fail "$name is not stored"; }
  step "$name stored ($(grep -c '^wrote ' "$trial/out/$name.store.log") modules)"
done

# 3: no text left; checked from the files; every module read back
for folder in "${folders[@]}"; do
  started=$SECONDS
  name=$(basename "$folder")
  left=$(find "$folder" -name '*.st' -not -path '*/.next/*' | head -5)
  [ -z "$left" ] || fail "$name still has text: $left"
  run "$cap" 600 "$next" check "$folder" > "$trial/out/$name.check.log" 2>&1 \
    || { tail -20 "$trial/out/$name.check.log"; fail "$name does not check from its module files"; }
  run "$cap" 900 "$next" check "$folder" --full > "$trial/out/$name.full.log" 2>&1 \
    || { cut -c1-400 "$trial/out/$name.full.log" | tail -20; fail "a module of $name does not read back from its printed text"; }
  step "$name checks, and every module reads back from its text"
done

# 4: the programs from module files alone: the same LLVM text
for folder in "${folders[@]}"; do
  name=$(basename "$folder")
  case " ${programs[*]-} " in *" $name "*) ;; *) continue ;; esac
  started=$SECONDS
  run "$cap" 900 "$next" build "$folder" --backend llvm --runtime "$runtime" -o "$trial/out/$name.stored" \
    > "$trial/out/$name.stored.log" 2>&1 || { tail -20 "$trial/out/$name.stored.log"; fail "$name does not build from its module files"; }
  cmp "$trial/out/$name.stored.ll" "$trial/out/$name.text.ll" || fail "$name from its module files is not the LLVM text of $name from its text"
  step "$name from module files: the same LLVM text ($(wc -c < "$trial/out/$name.stored.ll" | tr -d ' ') bytes)"
done

# 5: view, edited back: every module file the same bytes
for folder in "${folders[@]}"; do
  [ "$edit_back" != 0 ] || break
  started=$SECONDS
  name=$(basename "$folder")
  rm -rf "$trial/out/$name.before" && mkdir -p "$trial/out/$name.before"
  (cd "$folder" && find . -type f -name '*.strata' -not -path './.next/*' | sort) > "$trial/out/$name.files"
  (cd "$folder" && tar cf - -T "$trial/out/$name.files") | (cd "$trial/out/$name.before" && tar xf -) || exit 1
  count=0
  while read -r file; do
    module=$(module_of . "$file")
    # a package's own module (`module.strata` at its top) has no selector
    [ "$module" != module ] || continue
    [ "$edit_back" = all ] || [ $count -lt "$edit_back" ] || break
    run "$cap" 600 "$next" view "$folder" "$module" < /dev/null > "$trial/out/$name.view.st" 2> "$trial/out/$name.edit.log" \
      || { cat "$trial/out/$name.edit.log"; fail "$name: view $module"; }
    run "$cap" 900 "$next" edit "$folder" "$module" --seed '' < "$trial/out/$name.view.st" > "$trial/out/$name.edit.log" 2>&1 \
      || { cut -c1-400 "$trial/out/$name.edit.log" | tail -20; fail "$name: the text of $module is refused by edit"; }
    while read -r other; do
      cmp -s "$folder/$other" "$trial/out/$name.before/$other" || fail "$name: view of $module edited back changed $other"
    done < "$trial/out/$name.files"
    count=$((count + 1))
  done < "$trial/out/$name.files"
  step "$name: view of $count modules edited back, every file the same"
done
echo "converted: ${folders[*]}"
