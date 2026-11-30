#!/bin/bash
# The handler-arena follow-up: each variant three times (instructions,
# cycles, peak) and once with STRATA_MEMORY=1 (objects), into results.txt.
B=$1; M=$(dirname $0)/measure.sh
run() {
  l=$1; p=$2; shift 2
  for i in 1 2 3; do echo "$l $(env "$@" /Users/neosapien/dev/strata/.claude/guard.sh 2000 300 bash $M $B/$p $B/main_client 2>&1 | grep instr | sed 's/max-rss [0-9]*//')"; done
  echo "$l counts $(env "$@" MEM=1 /Users/neosapien/dev/strata/.claude/guard.sh 2000 300 bash $M $B/$p $B/main_client 2>&1 | grep -o 'memory: [0-9]* alloc.*live' | head -1)"
}
run handler-arena server X=1
run off server STRATA_ARENAS=off
run frozen+handler-arena server_frozen X=1
run frozen,off server_frozen STRATA_ARENAS=off
run example-arena server_handler_arena X=1
run big,handler-arena server_big X=1
run big,off server_big STRATA_ARENAS=off
run frozen,big,handler-arena server_frozen_big X=1
run frozen,big,off server_frozen_big STRATA_ARENAS=off
run frozen,off,slow-counts server_frozen STRATA_ARENAS=off STRATA_SLOW_COUNTS=on
for v in server server_frozen server_handler_arena; do
  echo "check $v $(MEM=check /Users/neosapien/dev/strata/.claude/guard.sh 2000 300 bash $M $B/$v $B/main_client 2>&1 | grep -E -o 'ok [0-9]+ of 2000|memory: [^|]*live|memory: [a-z].*' | head -3 | tr '\n' ' ')"
done
echo finished
