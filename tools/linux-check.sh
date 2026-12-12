#!/bin/bash
# The compiler and the examples on Linux, in a container (Docker). The
# compiler's LLVM text from the bootstrap here (target/strata.ll) is
# compiled there by clang with the runtime; that compiler then runs
# tools/check.sh on a copy of the repository.
#   linux-check.sh [arm64|amd64]…   (default: arm64)
# PARTS are check.sh's parts (default: check examples). The image
# (strata-linux-clang-MACHINE: Ubuntu with clang) is built the first time.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
machines=${*:-arm64}
parts=${PARTS:-check examples}
failed=0
docker info > /dev/null 2>&1 || { echo "no Docker daemon answers: start one, then run this again"; exit 2; }
[ -f "$root/target/strata.ll" ] || { echo "no target/strata.ll: run tools/bootstrap.sh first"; exit 2; }
for machine in $machines; do
  image="strata-linux-clang-$machine"
  if ! docker image inspect "$image" > /dev/null 2>&1; then
    docker build -q --platform "linux/$machine" -t "$image" - > /dev/null <<'IMAGE' || { echo "the image $image is not built"; exit 2; }
FROM ubuntu:24.04
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends clang libc6-dev perl diffutils && rm -rf /var/lib/apt/lists/*
IMAGE
  fi
  echo "linux/$machine: $parts"
  docker run --rm --platform "linux/$machine" --memory 6g -v "$root":/repo:ro -e PARTS="$parts" "$image" bash -c '
    mkdir -p /work && tar -C /repo --exclude=target --exclude=.strata -cf - compiler core std runtime examples tools elaborate_samples kernel-check | tar -C /work -xf - || exit 1
    mkdir -p /work/target
    clang -O1 -fno-omit-frame-pointer -Wno-override-module -o /work/target/strata /repo/target/strata.ll /work/runtime/runtime.c -lpthread || { echo "the compiler is not built"; exit 1; }
    bash /work/tools/check.sh $PARTS' || failed=1
done
[ $failed -eq 0 ] && echo "linux: all passed"
exit $failed
