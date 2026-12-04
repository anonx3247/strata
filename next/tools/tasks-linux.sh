#!/bin/bash
# The task runtime's C tests (next/runtime/tests/run.sh) on Linux, in a
# container (Docker), compiled by gcc:
#   arm64    plain, under the address sanitizer (with its leak check) and the
#            thread sanitizer, and under seeds
#   x86-64   plain and under seeds. On an arm64 machine the container is
#            emulated, and the sanitizers' own runtimes do not start there.
#   tasks-linux.sh [arm64|amd64]…   (default: both)
# SEEDS=N sets how many seeds (default 200). IMAGE is the container's image
# (default gcc:14).
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
image=${IMAGE:-gcc:14}
machines=${*:-arm64 amd64}
host=$(uname -m)
failed=0
docker info > /dev/null 2>&1 || { echo "no Docker daemon answers: start one, then run this again"; exit 2; }
for machine in $machines; do
  parts="plain asan tsan seeds"
  case "$machine:$host" in
    arm64:arm64|arm64:aarch64|amd64:x86_64) ;;
    *) parts="plain seeds" ;;
  esac
  echo "linux/$machine: $parts"
  # the thread sanitizer needs the address space the default seccomp profile keeps it from asking for
  docker run --rm --platform "linux/$machine" --memory 3g --security-opt seccomp=unconfined \
    -v "$root/next/runtime":/runtime:ro -e CC=gcc -e SEEDS="${SEEDS:-200}" "$image" \
    bash /runtime/tests/run.sh $parts || failed=1
done
[ $failed -eq 0 ] && echo "linux: all passed"
exit $failed
