#!/bin/sh
# Checks that compiler/ builds with the latest release, as stage 1 of
# tools/bootstrap.sh does from a release, with an empty cache.
#
#   tools/seed-check.sh                    seed: the latest release (downloaded)
#   STRATA_SEED=EXE tools/seed-check.sh    seed: EXE
#
# A downloaded release is checked against its SHA-256 and unpacked into
# target/seed-check. Takes about as long as one build of compiler/ (80 s),
# plus the download. Run it before merging a change to compiler/.
set -e
cd "$(dirname "$0")/.."
root=$(pwd)
[ -f target/lld/liblld.a ] || tools/build-lld.sh

work=$root/target/seed-check
rm -rf "$work"
mkdir -p "$work"
if [ -n "$STRATA_SEED" ]; then
  seed=$STRATA_SEED
else
  url=https://github.com/anonx3247/strata/releases/latest/download/strata-macos-arm64.tar.gz
  echo "downloading the latest release ($url)" >&2
  curl -fsSL "$url" -o "$work/strata.tar.gz"
  curl -fsSL "$url.sha256" -o "$work/strata.tar.gz.sha256"
  want=$(cut -d' ' -f1 < "$work/strata.tar.gz.sha256")
  got=$(shasum -a 256 "$work/strata.tar.gz" | cut -d' ' -f1)
  [ "$want" = "$got" ] || { echo "the release's SHA-256 is $got, not $want" >&2; exit 1; }
  tar xzf "$work/strata.tar.gz" -C "$work"
  seed=$work/strata/bin/strata
fi
echo "seed: $seed ($("$seed" --version))" >&2

# (the seed's home: links to this repository's core/, std/, runtime/ and
# compiler/, as in tools/bootstrap.sh)
home=$work/home
mkdir -p "$home"
ln -s "$root/core" "$home/core"
ln -s "$root/std" "$home/std"
ln -s "$root/runtime" "$home/runtime"
ln -s "$root/compiler" "$home/compiler"
mkdir -p "$work/cache"
if STRATA_CACHE=$work/cache STRATA_HOME=$home "$seed" build "$root/compiler" --no-verify --release -o "$work/strata" > "$work/build.log" 2>&1; then
  rm -rf "$work"
  echo "compiler/ builds with $seed"
else
  grep -v '^warning' "$work/build.log" >&2 || true
  echo "compiler/ doesn't build with $seed (its output: $work/build.log)" >&2
  exit 1
fi
