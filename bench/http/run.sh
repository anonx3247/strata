#!/bin/sh
# run.sh SERVER CONNECTIONS REPEATS: the server under each placement rule,
# loaded by the client (50,000 keep-alive requests, 100 in flight).
server=$1; conns=$2; repeats=$3
here=$(dirname "$0")
ulimit -n 61440
for rule in spread anywhere anywhere-tasks; do
  case $rule in
    spread) env="STRATA_PLACEMENT=spread" ;;
    anywhere) env="STRATA_PLACEMENT=anywhere" ;;
    anywhere-tasks) env="STRATA_PLACEMENT=anywhere STRATA_ANYWHERE_BY=tasks" ;;
  esac
  for i in $(seq 1 $repeats); do
    env $env STRATA_PLACEMENT_STATS=1 "$server" 2> "$here/server.err" &
    pid=$!
    sleep 0.5
    printf "%-15s " $rule
    perl -e 'alarm 120; exec @ARGV' "$here/client" 18624 $conns 50000 100
    kill $pid
    wait $pid 2>/dev/null
    grep placements "$here/server.err" | sed 's/^/                /'
  done
done
