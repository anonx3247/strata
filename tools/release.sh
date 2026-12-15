#!/bin/sh
# Assembles a release of Strata for macOS on Apple silicon:
# target/release-dist/strata-macos-arm64.tar.gz and its .sha256, holding
#
#   strata/bin/strata          a script: runs lib/strata/strata with its home
#                              (STRATA_HOME, STRATA_Z3, STRATA_OPT, STRATA_LD,
#                              STRATA_SYSROOT naming what is below), unless set
#   strata/lib/strata/
#     strata                   the compiler (target/strata), which loads
#                              llvm/lib's libLLVM
#     VERSION                  its version (`strata --version`)
#     core/ std/               core's and std's module files
#     runtime/                 the C runtime's source, and it compiled for
#                              macOS 13 on: runtime.o (an object, for builds)
#                              and runtime.bc (bitcode, for --release builds),
#                              runtime-jit.o (thread locals emulated, for the JIT)
#     llvm/bin/                LLVM's lld (ld64.lld),
#     llvm/lib/                with the libraries they load (libLLVM, lld's,
#                              z3's, zstd's), found through @rpath
#     sdk/usr/lib/             the SDK's stubs of its libraries (libSystem,
#                              libz, libsqlite3, libc++, …), what executables
#                              are linked against
#     z3                       the SMT solver `verify` runs
#
# A machine running it needs neither the Xcode command-line tools nor
# Homebrew, except for `bind-c` (clang reads C headers) and programs whose
# strata.toml sets a task stack (the runtime is compiled again for them).
# The machine making it needs Homebrew's llvm, lld and z3, and the Xcode
# command-line tools.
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
mkdir -p "$ROOT/bin" "$HOME_DIR/core" "$HOME_DIR/std" "$HOME_DIR/runtime" "$HOME_DIR/llvm/bin" "$HOME_DIR/llvm/lib" "$HOME_DIR/sdk/usr/lib"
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
strip -x "$HOME_DIR/strata" 2>/dev/null || true
# the compiler runs LLVM in process: it loads the libLLVM shipped in llvm/lib
# (copied below with the libraries it loads), through @rpath
for library in $(otool -L "$HOME_DIR/strata" | tail -n +2 | awk '{print $1}' | grep '/libLLVM[.0-9]*dylib$'); do
  install_name_tool -change "$library" "@rpath/$(basename "$library")" "$HOME_DIR/strata"
done
install_name_tool -add_rpath @loader_path/llvm/lib "$HOME_DIR/strata"
codesign -f -s - "$HOME_DIR/strata" 2>/dev/null || true
if otool -L "$HOME_DIR/strata" | tail -n +2 | grep -v -E '^\s*/usr/lib/|^\s*/System/|^\s*@rpath/libLLVM[.0-9]*dylib ' >&2; then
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

step "LLVM's linker and library, with their libraries"
LLVM=${LLVM:-$(brew --prefix llvm)}
LLD=${LLD:-$(brew --prefix lld)}
for tool in "$LLD/bin/lld"; do
  cp "$(readlink -f "$tool")" "$HOME_DIR/llvm/bin/$(basename "$tool")"
done
ln -s lld "$HOME_DIR/llvm/bin/ld64.lld"
# the compiler's libLLVM, whose own libraries the closure below adds
library=$(readlink -f "$LLVM/lib/libLLVM.dylib")
cp "$library" "$HOME_DIR/llvm/lib/$(basename "$library")"
chmod 644 "$HOME_DIR/llvm/lib/$(basename "$library")"
# (`outside FILE`: the libraries FILE loads that a Mac doesn't have, by path)
outside() { otool -L "$1" | tail -n +2 | awk '{print $1}' | grep -v -E '^(/usr/lib/|/System/|@rpath/)' || true; }
# (`needs FILE`: the libraries FILE loads by @rpath)
needs() { otool -L "$1" | tail -n +2 | awk '{print $1}' | sed -n 's|^@rpath/||p'; }
# the libraries' closure: each one loaded (by a path outside the system,
# or by @rpath from Homebrew's lib folders) copied into llvm/lib
added=1
while [ "$added" = 1 ]; do
  added=0
  for file in "$HOME_DIR"/llvm/bin/lld "$HOME_DIR"/llvm/lib/*.dylib; do
    [ -f "$file" ] || continue
    for library in $(outside "$file") $(needs "$file" | while read -r name; do
        for folder in "$LLVM/lib" "$LLD/lib"; do [ -e "$folder/$name" ] && echo "$folder/$name" && break; done
      done); do
      name=$(basename "$library")
      [ -e "$HOME_DIR/llvm/lib/$name" ] && continue
      cp "$(readlink -f "$library")" "$HOME_DIR/llvm/lib/$name"
      chmod 644 "$HOME_DIR/llvm/lib/$name"
      added=1
    done
  done
done
[ -e "$HOME_DIR/llvm/lib/$(basename "$(readlink -f "$LLVM/lib/libLLVM.dylib")")" ] || { echo "release: the compiler's libLLVM is not shipped" >&2; exit 1; }
# each loads the others by @rpath: the tools from ../lib, the libraries from
# their own folder; Homebrew's paths and rpaths removed
for file in "$HOME_DIR"/llvm/bin/lld "$HOME_DIR"/llvm/lib/*.dylib; do
  chmod u+w "$file"
  for library in $(outside "$file"); do
    install_name_tool -change "$library" "@rpath/$(basename "$library")" "$file" 2>/dev/null
  done
  for path in $(otool -l "$file" | awk '/LC_RPATH/ {getline; getline; print $2}'); do
    install_name_tool -delete_rpath "$path" "$file" 2>/dev/null
  done
  case $file in
    *.dylib) install_name_tool -id "@rpath/$(basename "$file")" -add_rpath @loader_path "$file" 2>/dev/null ;;
    *) install_name_tool -add_rpath @loader_path/../lib "$file" 2>/dev/null ;;
  esac
  codesign -f -s - "$file" 2>/dev/null
  if [ -n "$(outside "$file")" ]; then
    echo "release: $file still loads $(outside "$file")" >&2
    exit 1
  fi
  for name in $(needs "$file"); do
    [ -e "$HOME_DIR/llvm/lib/$name" ] || { echo "release: $file loads @rpath/$name, not shipped" >&2; exit 1; }
  done
done

step "the runtime, compiled; the SDK's stubs"
SDK=$(xcrun --show-sdk-path)
# every library's stub, so a `link` in a [foreign] entry (`z`, `c++`, `iconv`) is found
cp -RP "$SDK"/usr/lib/*.tbd "$HOME_DIR/sdk/usr/lib/"
[ -e "$HOME_DIR/sdk/usr/lib/libSystem.tbd" ] || cp "$SDK/usr/lib/libSystem.B.tbd" "$HOME_DIR/sdk/usr/lib/libSystem.tbd"
# (the flags of compiler/backend/llvm/link.strata's runtime_object)
clang -c -O1 -fno-omit-frame-pointer -mmacosx-version-min=13.0 \
  -o "$HOME_DIR/runtime/runtime.o" "$HOME_DIR/runtime/runtime.c"
clang -c -O1 -fno-omit-frame-pointer -mmacosx-version-min=13.0 -femulated-tls \
  -o "$HOME_DIR/runtime/runtime-jit.o" "$HOME_DIR/runtime/runtime.c"
"$LLVM/bin/clang" -c -O1 -fno-omit-frame-pointer -mmacosx-version-min=13.0 -emit-llvm -isysroot "$SDK" \
  -o "$HOME_DIR/runtime/runtime.bc" "$HOME_DIR/runtime/runtime.c"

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
# Runs the compiler of this release with its home: core, std, the runtime, z3,
# LLVM's tools and the SDK's stubs.
self=$0
while [ -L "$self" ]; do
  link=$(readlink "$self")
  case $link in /*) self=$link ;; *) self=$(dirname "$self")/$link ;; esac
done
home=$(cd "$(dirname "$self")/../lib/strata" && pwd)
STRATA_HOME=${STRATA_HOME:-$home}
STRATA_Z3=${STRATA_Z3:-$home/z3}
STRATA_LD=${STRATA_LD:-$home/llvm/bin/ld64.lld}
STRATA_SYSROOT=${STRATA_SYSROOT:-$home/sdk}
export STRATA_HOME STRATA_Z3 STRATA_LD STRATA_SYSROOT
exec "$home/strata" "$@"
SCRIPT
chmod 755 "$ROOT/bin/strata"

ARCHIVE=strata-$PLATFORM.tar.gz
(cd "$DIST" && COPYFILE_DISABLE=1 tar czf "$ARCHIVE" strata && shasum -a 256 "$ARCHIVE" > "$ARCHIVE.sha256")
step "$DIST/$ARCHIVE ($(du -h "$DIST/$ARCHIVE" | cut -f1); version $VERSION)"
