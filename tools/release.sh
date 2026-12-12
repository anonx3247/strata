#!/bin/sh
# Assembles a release of Strata for macOS on Apple silicon:
# target/release-dist/strata-macos-arm64.tar.gz and its .sha256, holding
#
#   strata/bin/strata          a script: runs lib/strata/strata with
#                              STRATA_HOME set to lib/strata and STRATA_Z3
#                              to lib/strata/z3, unless they are set
#   strata/lib/strata/
#     strata                   the compiler (target/strata)
#     VERSION                  its version (`strata --version`)
#     core/ std/               core's and std's module files
#     runtime/                 the C runtime's source, compiled by clang at
#                              a program's first build
#     z3                       the SMT solver `verify` runs
#
# A machine running it needs clang (the Xcode command-line tools) and LLVM's
# opt and llc (Homebrew's llvm, or $STRATA_OPT): builds go through them.
#
#   tools/release.sh                the compiler is target/strata
#                                   (tools/bootstrap.sh makes it when it
#                                   isn't there)
#   COMPILER=EXE tools/release.sh   with a compiler already built
#   Z3=PATH                         the z3 to ship (default: z3 on the PATH)
set -e
cd "$(dirname "$0")/.."
REPO=$(pwd)
PLATFORM=macos-arm64
DIST=$REPO/target/release-dist
ROOT=$DIST/strata
HOME_DIR=$ROOT/lib/strata
rm -rf "$ROOT"
mkdir -p "$ROOT/bin" "$HOME_DIR/core" "$HOME_DIR/std" "$HOME_DIR/runtime"
step() { echo "release: $*" >&2; }

if [ -z "${COMPILER:-}" ]; then
  if [ ! -x target/strata ]; then
    step "building the compiler (tools/bootstrap.sh)"
    tools/bootstrap.sh >"$DIST/compiler-build.log" 2>&1 \
      || { tail -20 "$DIST/compiler-build.log" >&2; exit 1; }
  fi
  COMPILER=target/strata
fi
VERSION=$("$COMPILER" --version | sed -n 's/^strata //p')
[ -n "$VERSION" ] || { echo "release: $COMPILER --version says no version" >&2; exit 1; }
cp "$COMPILER" "$HOME_DIR/strata"
strip -x "$HOME_DIR/strata" 2>/dev/null && codesign -f -s - "$HOME_DIR/strata" 2>/dev/null || true
if otool -L "$HOME_DIR/strata" | tail -n +2 | grep -v -E '^\s*/usr/lib/|^\s*/System/' >&2; then
  echo "release: the compiler links libraries a Mac doesn't have (above)" >&2
  exit 1
fi
echo "$VERSION" > "$HOME_DIR/VERSION"

step "core, std, runtime"
# (module files and strata.toml, folders kept; no caches)
for package in core std; do
  (cd "$package" && find . \( -name '*.strata' -o -name strata.toml \) -not -path '*/.*/*' | cpio -pdm --quiet "$HOME_DIR/$package")
done
cp runtime/*.c "$HOME_DIR/runtime/"
ls runtime/*.h > /dev/null 2>&1 && cp runtime/*.h "$HOME_DIR/runtime/"

step "z3"
Z3=${Z3:-$(command -v z3)}
[ -n "$Z3" ] || { echo "release: no z3 (set Z3)" >&2; exit 1; }
Z3=$(readlink -f "$Z3")
if otool -L "$Z3" | tail -n +2 | grep -v -E '^\s*/usr/lib/|^\s*/System/' >&2; then
  echo "release: $Z3 links libraries a Mac doesn't have (above)" >&2
  exit 1
fi
cp "$Z3" "$HOME_DIR/z3"
chmod 755 "$HOME_DIR/z3"

cat > "$ROOT/bin/strata" <<'SCRIPT'
#!/bin/sh
# Runs the compiler of this release with its home: core, std, the runtime and z3.
self=$0
while [ -L "$self" ]; do
  link=$(readlink "$self")
  case $link in /*) self=$link ;; *) self=$(dirname "$self")/$link ;; esac
done
home=$(cd "$(dirname "$self")/../lib/strata" && pwd)
STRATA_HOME=${STRATA_HOME:-$home}
STRATA_Z3=${STRATA_Z3:-$home/z3}
export STRATA_HOME STRATA_Z3
exec "$home/strata" "$@"
SCRIPT
chmod 755 "$ROOT/bin/strata"

ARCHIVE=strata-$PLATFORM.tar.gz
(cd "$DIST" && COPYFILE_DISABLE=1 tar czf "$ARCHIVE" strata && shasum -a 256 "$ARCHIVE" > "$ARCHIVE.sha256")
step "$DIST/$ARCHIVE ($(du -h "$DIST/$ARCHIVE" | cut -f1); version $VERSION)"
