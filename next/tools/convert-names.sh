#!/bin/bash
# Converts every package's sources to the naming rules of 2026-12-01 with the
# compiler's own machinery (`next rename-parameters`: elaborate, change
# entries of `names`, print each module back to its file): a leading `_`
# stays only on a parameter meant to be positional, and no field keeps one.
# Run it with a compiler built from this commit (next/tools/bootstrap.sh).
# It is deterministic, and running it again changes nothing. Temporary: it
# leaves with compiler-next/convert_names.st once the sources are converted.
#
#   convert-names.sh [ROOT]   ROOT is the repository to convert (default:
#                             this one); NEXT is the compiler to use
#                             (default: this repository's next/target/next).
# Prints, for each package, what was renamed, and at the end the number of
# `//` and `///` lines before and after.
set -u
here=$(cd "$(dirname "$0")/../.." && pwd)
root=$(cd "${1:-$here}" && pwd)
next=${NEXT:-$here/next/target/next}
guard=${GUARD:-$here/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" 4000 600 "$@"; else "$@"; fi; }
[ -x "$next" ] || { echo "no compiler at $next: run next/tools/bootstrap.sh"; exit 1; }
cd "$root/next" || exit 1
failed=0

# The comments and doc lines of every source, counted before and after: a
# `//` comment anywhere on a line (the printer moves a field's or a
# parameter's comment to the end of its line), `///` and `//!` lines.
count() { find . -name '*.st' -not -path '*/.next/*' -not -path './target/*' -type f -print0 | xargs -0 grep -h -o -E "$1" | wc -l | tr -d ' '; }
plain='(^|[[:space:]])//([^/!]|$)'
doc='^[[:space:]]*///([^/]|$)'
module_doc='^[[:space:]]*//!'
comments_before=$(count "$plain")
docs_before=$(count "$doc")
module_docs_before=$(count "$module_doc")

# Every package is read from the sources as they are and its converted text
# written to a folder aside; the files are replaced once all are written, so
# each package is read against dependencies whose calls it still matches.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
staged=0

# package FOLDER CORE STD: converts the package in the folder.
package() {
  local out="$stage/$staged"
  staged=$((staged + 1))
  mkdir -p "$out"
  if run "$next" rename-parameters "$1" --core "$2" --std "$3" -o "$out"; then
    echo "$1" > "$out/.target"
  else
    echo "FAIL $1"
    failed=1
  fi
}

# each FOLDER CORE STD: converts every .st file of the folder as a package of
# its own, as the tests read them; a file that does not elaborate (a sample
# that is refused) is left as it is.
each() {
  local file work out
  for file in "$1"/*.st; do
    [ -f "$file" ] || continue
    work=$(mktemp -d)
    out="$stage/$staged"
    staged=$((staged + 1))
    mkdir -p "$out"
    printf 'name = "samples"\n' > "$work/strata.toml"
    cp "$file" "$work/"
    if run "$next" rename-parameters "$work" --core "$2" --std "$3" -o "$out" > "$work/log" 2>&1; then
      echo "$1" > "$out/.target"
    else
      echo "left  $file: $(grep -v '^warning' "$work/log" | head -1)"
    fi
    rm -rf "$work"
  done
}

# whole FOLDER CORE STD: converts a folder with no strata.toml as one package,
# as the tests read it.
whole() {
  local work out
  work=$(mktemp -d)
  out="$stage/$staged"
  staged=$((staged + 1))
  mkdir -p "$out"
  cp -R "$1/." "$work/"
  printf 'name = "samples"\n' > "$work/strata.toml"
  if run "$next" rename-parameters "$work" --core "$2" --std "$3" -o "$out" > "$work/log" 2>&1; then
    echo "$1" > "$out/.target"
  else
    echo "left  $1: $(grep -v '^warning' "$work/log" | head -1)"
  fi
  rm -rf "$work"
}

package core core std
package std core std
package compiler-next core std
for folder in examples/run/* examples/laws examples/laws-refused; do
  [ -f "$folder/strata.toml" ] && package "$folder" core std
done
each elaborate_samples/accepted core std
each elaborate_samples/with_std core std
each examples/print core std
for folder in elaborate_samples/packages_accepted/*; do
  [ -d "$folder" ] && whole "$folder" core std
done
[ -d kernel-check ] && package kernel-check core std

if [ $failed = 0 ]; then
  for out in "$stage"/*; do
    [ -f "$out/.target" ] || continue
    target=$(cat "$out/.target")
    for file in "$out"/*.st; do
      [ -f "$file" ] || continue
      name=$(basename "$file" | sed 's|__|/|g')
      # a file that is a link (kernel-check's modules) is the compiler's own
      [ -L "$target/$name" ] || cp "$file" "$target/$name"
    done
  done
  # The round trip over the compiler's elaboration modules passes on the
  # converted sources: it leaves the tests known to fail.
  known=compiler-next/known-failures.txt
  if [ -f "$known" ]; then
    grep -v '^print_round_trip.the_round_trip_laws_hold_for_what_elaborates_of_the_new_compilers_elaboration$' "$known" > "$known.new"
    mv "$known.new" "$known"
  fi
  echo "after this: next/tools/bootstrap.sh, then next/tools/kernel-check.sh once and"
  echo "  cp next/kernel-check/.next/refused.txt next/examples/laws-refused/expected.txt"
  echo "  (its goals name two parameters that lost their \`_\`), then next/tools/check.sh"
else
  echo "nothing was changed"
fi

echo "comments: $comments_before before, $(count "$plain") after"
echo "docs:     $docs_before before, $(count "$doc") after"
echo "module docs: $module_docs_before before, $(count "$module_doc") after"
exit $failed
