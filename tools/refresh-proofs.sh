#!/bin/bash
# refresh-proofs.sh PACKAGE [MODULE...]: refreshes PACKAGE/strata.proofs by
# running `strata verify PACKAGE MODULE --no-fuzz` for each module (each of
# the package's when none is named, a folder's own module after its others), one after another under
# .claude/guard.sh with a limit of $PROOF_SECONDS (300) seconds each. A
# verdict kept for unchanged code is reused, so a refresh costs about what
# changed. A module that runs out of time keeps none of its new verdicts and
# is named at the end.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
package=$1; shift
next=${STRATA:-$root/target/strata}
guard=$root/.claude/guard.sh
[ -x "$guard" ] || guard=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)/../.claude/guard.sh
seconds=${PROOF_SECONDS:-300}
if [ $# -eq 0 ]; then
  set -- $(cd "$root/$package" && find . -name '*.strata' ! -path './.strata/*' | sed -e 's#^\./##' -e 's#/module\.strata$##' -e 's#\.strata$##' -e 's#/#.#g' | LC_ALL=C sort -r)
fi
late=()
for module in "$@"; do
  start=$(date +%s)
  "$guard" 6000 "$seconds" "$next" verify "$root/$package" "$module" --no-fuzz \
    --core "$root/core" --std "$root/std" > "$root/target/proofs-$module.txt" 2>&1
  code=$?
  echo "$module: exit $code, $(( $(date +%s) - start )) s, $(tail -1 "$root/target/proofs-$module.txt")"
  [ $code -ge 128 ] && late+=("$module")
done
[ ${#late[@]} -eq 0 ] || echo "out of time: ${late[*]}"
