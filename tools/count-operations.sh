#!/bin/bash
# Counts the count operations a program runs (SPEC.md 10.7's trial: the count
# operations left in hot paths after in-place updates).
#   count-operations.sh PROGRAM.ll [ARGUMENTS…]
# PROGRAM.ll is the LLVM text `strata build --backend llvm -o PROGRAM` leaves
# beside the program. Its `strata.dup` and `strata.drop` are rewritten to count
# each call on a block (a word that is no block's address is not counted), the
# text is linked with the runtime, and the program is run with STRATA_COUNTS=1:
# it says the dups, the drops and the blocks allocated when it ends, then the
# routines whose code dups and drops most and the release routines the drops
# name most (one operation in 61 is charged to its routine).
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
text=$1; shift
counted="${text%.ll}.counted.ll"
python3 - "$text" "$counted" <<'PY'
import sys
s = open(sys.argv[1]).read()
at = s.index("\ndefine internal void @strata.dup(")
start = s.index("\n", s.index("counted:", at)) + 1
s = s[:start] + "  call void @strata_count_dup()\n" + s[start:]
at = s.index("\ndefine internal void @strata.drop(")
start = s.index("\n", s.index("counted:", at)) + 1
s = s[:start] + "  %r = ptrtoint ptr %release to i64\n  call void @strata_count_drop(i64 %r)\n" + s[start:]
# a frame record in each, so that the routine the operation is in can be found
import re
s = re.sub(r"(?m)^define internal void @strata\.dup\(i64 %v\) [^{]*\{", 'define internal void @strata.dup(i64 %v) noinline "frame-pointer"="all" {', s, count=1)
s = re.sub(r"(?m)^define internal void @strata\.drop\(i64 %v, ptr %release\) [^{]*\{", 'define internal void @strata.drop(i64 %v, ptr %release) noinline "frame-pointer"="all" {', s, count=1)
s = s.replace("\ndeclare void @strata_start(i32, ptr)", "\ndeclare void @strata_count_dup()\ndeclare void @strata_count_drop(i64)\ndeclare void @strata_start(i32, ptr)", 1)
open(sys.argv[2], "w").write(s)
PY
clang -O1 -Wno-override-module -o "${text%.ll}.counted" "$counted" "$root/runtime/runtime.c" || exit 1
[ "${COUNT_BUILD_ONLY:-}" = 1 ] && exit 0
STRATA_COUNTS=1 "${text%.ll}.counted" "$@"
