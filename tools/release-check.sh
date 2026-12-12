#!/bin/sh
# Checks a release archive (tools/release.sh) as a user would run it:
# unpacked in a fresh folder, HOME a fresh folder, no STRATA_* variables,
# a PATH of /usr/bin and /bin without the developer tools (clang, cc, ld,
# xcrun and the others the Xcode command-line tools put there) and without
# Homebrew, no z3 on it. Checks first that nothing shipped loads a library
# outside the system and the release (otool -L). Runs
# `strata --version`; then, in a folder of the user's, `check`, `run` and
# `build` and `build --release` (and the executables run) of hello, `test` of a package with tests,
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
# (the Xcode command-line tools' programs in /usr/bin: shims that need them)
developer_tools=" clang clang++ cc c++ gcc g++ ld as ar lipo nm otool strip libtool xcrun xcode-select xcodebuild make cpp llvm-gcc dsymutil codesign_allocate "
for f in /usr/bin/* /bin/*; do
  n=$(basename "$f")
  case $developer_tools in *" $n "*) continue ;; esac
  [ "$n" = z3 ] && continue
  [ -e "$T/bin/$n" ] || ln -s "$f" "$T/bin/$n"
done
R=$T/inst/strata
H=$T/home
# every Mach-O file shipped loads only the system's libraries and the release's
for f in $(find "$R" -type f); do
  file "$f" | grep -q Mach-O || continue
  outside=$(otool -L "$f" | tail -n +2 | awk '{print $1}' | grep -v -E '^(/usr/lib/|/System/|@rpath/)' || true)
  [ -z "$outside" ] || fail "$f loads $outside"
  ! otool -l "$f" | grep -A2 LC_RPATH | grep -q /opt/homebrew || fail "$f searches Homebrew's folders"
done
clean() { env -i PATH="$T/bin" HOME="$H" TMPDIR="$H" "$@"; }
fail() { echo "release-check: $*" >&2; exit 1; }
# the SDK's stubs of system libraries a [foreign] entry may link, beyond libSystem
for library in System z sqlite3 c++ iconv; do
  [ -e "$R/lib/strata/sdk/usr/lib/lib$library.tbd" ] || fail "no stub of lib$library in sdk/usr/lib"
done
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
user build hello --release -o "$H/hello-release"
clean "$H/hello-release" | grep -q '^hello, world$' || fail "hello built --release"
clean sh -c 'command -v clang || command -v xcrun || command -v opt' && fail "the PATH has developer tools"
[ ! -d "$H/.cache/strata-runtime" ] || fail "the runtime was compiled on the user's machine"
user test sums
grep -q '1 passed' "$H/u.out" || { cat "$H/u.out" >&2; fail "test sums"; }
user verify sums
grep -q 'proven' "$H/u.out" || { cat "$H/u.out" >&2; fail "verify sums"; }
echo "release-check: $ARCHIVE works without developer tools or Homebrew ($T)"
