# Audit: compiler-next/command/ and next/tools/ (light pass)

## 1. medium, CONFIRMED: pre-commit hook breaks on paths with spaces
compiler-next/command/merge.strata:296-303 (hook_text)
Defect: `for folder in $(git diff ... | sort -u)` word-splits on whitespace, and the compiler path `_next` is pasted in unquoted.
Scenario: a repo at `~/My Projects/app` or a package folder `my pkg/` gives `next check "My"`, `next check "pkg"`. Those fail or check the wrong folders, and when the compiler path has a space the commit is blocked for everyone.
Fix: read the folders with `while IFS= read -r folder; do ...; done`, and shell-quote `_next` when writing the hook.

## 2. low, PLAUSIBLE: the hook never treats the repository root as a package
merge.strata:302: the loop stops at `.` before it tests `./strata.toml`.
Scenario: the repo root is the package (strata.toml at the top) and the staged file is `src/a.strata`. The hook runs `check src` on the bare folder, not on the package, so it may miss imports or report errors that are not real.
Fix: after the loop, test `[ -f "$folder/strata.toml" ]` with folder=`.` too, which the existing `if` already does. Only the `while` condition needs to let `.` through once.

## 3. low, CONFIRMED: tasks-check.sh's "orders" pass runs with no time limit
next/tools/tasks-check.sh:71. The replay loop (66-67) runs each program under `alarm 60`, but the third run per seed that counts orders does not.
Scenario: a seed that deadlocks under STRATA_SCHEDULE=1 is reported FAIL by the first loop, and then hangs the script forever in the orders loop.
Fix: wrap it in `perl -e 'alarm 60; exec @ARGV'` too, or derive the orders from `$first`, which is already captured.

## 4. low, PLAUSIBLE: build `run` maps a program's exit code into the compiler's own codes
compiler-next/command/build.strata:102 with line.strata:50. A program exit code outside 0-255 (for example a signal reported as a negative code) becomes 1. Nothing stops a program from exiting with 4 itself, which is the same code `run` uses for "not built" (build.strata:214).
Scenario: a script cannot tell "the build failed" from "the program exited 4". This is the documented design (SPEC 14.5); only the signal-to-1 mapping hides crashes. Low.

No clear exit-code or cleanup bugs found in bootstrap.sh, check.sh, kernel-check.sh, linux-check.sh or count-operations.sh. Every `rm -rf` targets a quoted path under next/target, and failures propagate through `step` and `failed`.
