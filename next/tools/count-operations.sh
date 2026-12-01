#!/bin/bash
# Counts the count operations a program runs (SPEC.md 10.7's trial: the count
# operations left in hot paths after in-place updates).
#   count-operations.sh PROGRAM.ll [ARGUMENTS…]
# PROGRAM.ll is the LLVM text `next build --backend llvm -o PROGRAM` leaves
# beside the program. Its `strata.dup` and `strata.drop` are rewritten to count
# each call on a block (a word that is no block's address is not counted), the
# text is linked with the runtime, and the program is run with STRATA_COUNTS=1:
# it says the dups, the drops and the blocks allocated when it ends.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
text=$1; shift
counted="${text%.ll}.counted.ll"
python3 - "$text" "$counted" <<'PY'
import sys
s = open(sys.argv[1]).read()
for name in ("dup", "drop"):
    at = s.index("define internal void @strata.%s(" % name)
    start = s.index("counted:\n", at) + len("counted:\n")
    s = s[:start] + "  %%n = load i64, ptr @strata_counted_%ss\n  %%n1 = add i64 %%n, 1\n  store i64 %%n1, ptr @strata_counted_%ss\n" % (name, name) + s[start:]
s = s.replace("declare void @strata_start(i32, ptr)", "@strata_counted_dups = external global i64\n@strata_counted_drops = external global i64\ndeclare void @strata_start(i32, ptr)", 1)
open(sys.argv[2], "w").write(s)
PY
clang -O1 -Wno-override-module -o "${text%.ll}.counted" "$counted" "$root/next/runtime/runtime.c" || exit 1
STRATA_COUNTS=1 "${text%.ll}.counted" "$@"
