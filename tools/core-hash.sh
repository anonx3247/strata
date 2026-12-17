#!/bin/bash
# The trusted core's hash: what `strata verify compiler --core-hash` prints, the
# hash of the code hashes of verification.kernel.core's definitions (SPEC.md
# 4.1). It keys the checks the core remembers (`core.check_key`). With --write
# it rewrites compiler/verification/kernel/core_hash.strata; otherwise it prints
# it. $STRATA is the compiler (target/strata).
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
hash=$("${STRATA:-$root/target/strata}" verify compiler --core-hash --core core --std std)
[ ${#hash} -eq 16 ] || { echo "no core hash: $hash" >&2; exit 1; }
if [ "$1" = "--write" ]; then
  cat > compiler/verification/kernel/core_hash.strata <<STRATA
//! The trusted core's hash, which keys the checks it remembers (\`core.check_key\`): \`tools/core-hash.sh --write\` writes it, and \`tools/check.sh check\` refuses it when it is not that of \`verification.kernel.core\`.

/// The hash of the code hashes of the definitions of \`verification.kernel.core\`, as \`tools/core-hash.sh\` computes it.
pub fn core_hash() -> String {
  "$hash"
}
STRATA
else
  echo "$hash"
fi
