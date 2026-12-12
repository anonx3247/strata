#!/bin/sh
# Checks a release archive (tools/release.sh) as a user would run it:
# unpacked in a fresh folder, HOME a fresh folder, no STRATA_* variables,
# a PATH of /usr/bin and /bin (clang from the Xcode command-line tools) and
# the folder of LLVM's opt (Homebrew's llvm), with no z3 on it. Runs
# `strata --version`; then, in a folder of the user's, `check`, `run` and
# `build` (and the executable run) of hello, `test` of a package with tests,
# and `verify` of a package with a law (the shipped z3), none saying
# `error`.
#
#   tools/release-check.sh [ARCHIVE]
set -e
cd "$(dirname "$0")/.."
ARCHIVE=${1:-target/release-dist/strata-macos-arm64.tar.gz}
ARCHIVE=$(cd "$(dirname "$ARCHIVE")" && pwd)/$(basename "$ARCHIVE")
T=$(mktemp -d)
mkdir -p "$T/inst" "$T/home" "$T/bin"
(cd "$T/inst" && tar xzf "$ARCHIVE")
LLVM_BIN=${LLVM_BIN:-/opt/homebrew/opt/llvm/bin}
for f in /usr/bin/* /bin/* "$LLVM_BIN/opt" "$LLVM_BIN/llc"; do
  n=$(basename "$f")
  [ "$n" = z3 ] && continue
  [ -e "$T/bin/$n" ] || ln -s "$f" "$T/bin/$n"
done
R=$T/inst/strata
H=$T/home
clean() { env -i PATH="$T/bin" HOME="$H" TMPDIR="$H" "$@"; }
fail() { echo "release-check: $*" >&2; exit 1; }
clean sh -c 'command -v z3' && fail "the PATH has a z3"
clean "$R/bin/strata" --version | grep -q '^strata ' || fail "--version"
[ "strata $(cat "$R/lib/strata/VERSION")" = "$(clean "$R/bin/strata" --version)" ] || fail "lib/strata/VERSION isn't the compiler's --version"

mkdir -p "$H/hello" "$H/sums"
printf '[package]\nname = "hello"\n' > "$H/hello/strata.toml"
cat > "$H/hello/main.strata" <<'PROGRAM'
use std.io.Console

fn main(cap console: Console) {
  console.print("hello, world")
}
PROGRAM
printf '[package]\nname = "sums"\n' > "$H/sums/strata.toml"
cat > "$H/sums/main.strata" <<'PROGRAM'
/// The sum of two numbers.
pub fn add(_a: Int, _b: Int) -> Int {
  _a + _b
}

/// Adding is commutative.
law add_commutes(a: Int, b: Int)
  holds add(a, b) == add(b, a)

test two_and_three {
  assert add(2, 3) == 5
}
PROGRAM
cd "$H"
said() { ! grep -q -e '^error' -e 'error:' "$H/u.out" || { cat "$H/u.out" >&2; fail "$*: says error"; }; }
user() { clean "$R/bin/strata" "$@" > "$H/u.out" 2>&1 || { cat "$H/u.out" >&2; fail "$*"; }; said "$@"; }
user check hello
user run hello
grep -q '^hello, world$' "$H/u.out" || { cat "$H/u.out" >&2; fail "run hello"; }
user build hello -o "$H/hello-built"
clean "$H/hello-built" | grep -q '^hello, world$' || fail "hello built"
user test sums
grep -q '1 passed' "$H/u.out" || { cat "$H/u.out" >&2; fail "test sums"; }
user verify sums
grep -q 'proven' "$H/u.out" || { cat "$H/u.out" >&2; fail "verify sums"; }
echo "release-check: $ARCHIVE works ($T)"
