#!/bin/bash
# The prover's hash: the SHA-256 (its first 16 hex digits) of each module of
# compiler/verification but prover_hash.strata itself, its path then its text, in path order. With
# --write it rewrites compiler/verification/prover_hash.strata; otherwise it prints it.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
hash=$(find compiler/verification -name '*.strata' ! -name prover_hash.strata | LC_ALL=C sort |
  while read -r file; do echo "$file"; cat "$file"; done |
  shasum -a 256 | cut -c1-16)
if [ "$1" = "--write" ]; then
  cat > compiler/verification/prover_hash.strata <<STRATA
//! The prover's hash, which keys every package's \`strata.proofs\` (SPEC.md 8.7): \`tools/prover-hash.sh --write\` writes it, and \`tools/check.sh check\` refuses it when it is not that of the other modules of \`compiler/verification\`.

/// The hash of the other modules of \`compiler/verification\`, as \`tools/prover-hash.sh\` computes it.
pub fn prover_hash() -> String {
  "$hash"
}
STRATA
else
  echo "$hash"
fi
