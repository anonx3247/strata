#!/bin/bash
# Builds the prover's driver (next/tools/verify-driver/main.st) with the
# compiler's modules, through LLVM, by next2 (next/tools/self-build.sh makes
# it): next/compiler-next/.next/verify. A package holds one main, and the
# compiler's own does not have the `verify` command yet: the driver's package
# is a folder of links to the compiler's modules it needs, with the driver's main.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
source="$root/next/compiler-next"
out="$source/.next"
package="$out/verify-package"
compiler=${NEXT:-$out/next2}
rm -rf "$package"
mkdir -p "$package"
# Only the modules the driver reaches through its imports: the compiler frees
# nothing yet, and the whole package with the prover passes the guard's cap.
pending="$root/next/tools/verify-driver/main.st"
while [ -n "$pending" ]; do
  next_pending=""
  for file in $pending; do
    for name in $(sed -n 's/^use \([a-z_0-9]*\).*/\1/p' "$file" | sort -u); do
      if [ -f "$source/$name.st" ] && [ ! -e "$package/$name.st" ]; then
        ln -s "$source/$name.st" "$package/$name.st"
        next_pending="$next_pending $source/$name.st"
      fi
    done
  done
  pending=$next_pending
done
ln -s "$root/next/tools/verify-driver/main.st" "$package/main.st"
cp "$source/strata.toml" "$package/strata.toml"
command=${1:-build}
if [ "$command" = check ]; then
  run 6000 900 "$compiler" check "$package" --core "$root/next/core-next" 2>&1 | sed "s|$package/||" | head -${LINES_SHOWN:-40}
  exit "${PIPESTATUS[0]}"
fi
run 6000 900 "$compiler" build "$package" --core "$root/next/core-next" --backend llvm --runtime "$root/next/runtime/runtime.c" -o "$out/verify" > "$out/verify.log" 2>&1 || { sed "s|$package/||" "$out/verify.log" | head -${LINES_SHOWN:-40}; exit 1; }
echo "built $out/verify"
