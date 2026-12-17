#!/bin/bash
# The prover's hashes: what `strata verify compiler --hash PART` prints for each
# part, the hash of the code hashes of the definitions of the modules of
# compiler/verification it covers (SPEC.md 4.1, 8.7): formatting and comments
# don't enter it. `prover` covers every module but prover_hash.strata itself;
# `walker`, which states the obligations, every one but those and the static
# rung's, the kernel's and fuzzing's; `static` verification.static; `smt`
# verification.smt; `kernel` verification.kernel but core_hash.strata. With --write it rewrites
# compiler/verification/prover_hash.strata; otherwise it prints them.
# $STRATA is the compiler (target/strata).
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
hash_of() {
  local hash
  hash=$("${STRATA:-$root/target/strata}" verify compiler --hash "$1" --core core --std std)
  [ ${#hash} -eq 16 ] || { echo "no $1 hash: $hash" >&2; exit 1; }
  echo "$hash"
}
prover=$(hash_of prover)
walker=$(hash_of walker)
static=$(hash_of static)
smt=$(hash_of smt)
kernel=$(hash_of kernel)
if [ "$1" = "--write" ]; then
  cat > compiler/verification/prover_hash.strata <<STRATA
//! The hashes of the prover and of its parts, which key the verdicts of every package's \`strata.proofs\` (SPEC.md 8.7): \`tools/prover-hash.sh --write\` writes them, and \`tools/check.sh check\` refuses them when they are not those of the modules they cover.

/// The hash of the code hashes of the definitions of the other modules of \`compiler/verification\`.
pub fn prover_hash() -> String {
  "$prover"
}

/// The hash of the code hashes of the definitions of the modules of \`compiler/verification\` that state obligations: all but this one, \`static\`, \`kernel\` and \`fuzz\`.
pub fn walker_hash() -> String {
  "$walker"
}

/// The hash of the code hashes of the definitions of \`verification.static\`, the static rung.
pub fn static_hash() -> String {
  "$static"
}

/// The hash of the code hashes of the definitions of \`verification.smt\`, the solver's encoding.
pub fn smt_hash() -> String {
  "$smt"
}

/// The hash of the code hashes of the definitions of \`verification.kernel\` but \`core_hash\`: the trusted core and the translator.
pub fn kernel_hash() -> String {
  "$kernel"
}
STRATA
else
  echo "prover $prover"
  echo "walker $walker"
  echo "static $static"
  echo "smt $smt"
  echo "kernel $kernel"
fi
