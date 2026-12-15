#!/bin/bash
# The prover's hash: what `strata verify compiler --prover-hash` prints, the
# hash of the code hashes of compiler/verification's definitions but those of
# prover_hash.strata itself (SPEC.md 4.1): formatting and comments don't enter
# it. With --write it rewrites compiler/verification/prover_hash.strata;
# otherwise it prints it. $STRATA is the compiler (target/strata).
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
hash=$("${STRATA:-$root/target/strata}" verify compiler --prover-hash --core core --std std)
[ ${#hash} -eq 16 ] || { echo "no prover hash: $hash" >&2; exit 1; }
if [ "$1" = "--write" ]; then
  cat > compiler/verification/prover_hash.strata <<STRATA
//! The prover's hash, which keys every package's \`strata.proofs\` (SPEC.md 8.7): \`tools/prover-hash.sh --write\` writes it, and \`tools/check.sh check\` refuses it when it is not that of the other modules of \`compiler/verification\`.

/// The hash of the code hashes of the definitions of the other modules of \`compiler/verification\`, as \`tools/prover-hash.sh\` computes it.
pub fn prover_hash() -> String {
  "$hash"
}
STRATA
else
  echo "$hash"
fi
