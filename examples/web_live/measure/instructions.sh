#!/bin/sh
# The todos server's instructions retired for N messages (latency.py), from
# /usr/bin/time -l. Usage: instructions.sh WEB_LIVE PORT N
set -u
/usr/bin/time -l "$1" todos "$2" > /dev/null 2> "$TMPDIR/instructions-$2.txt" &
timer=$!
until curl -s -m 1 "http://127.0.0.1:$2/" -o /dev/null; do sleep 1; done
python3 -I "$(dirname "$0")/latency.py" "$2" "$3"
kill -TERM $(pgrep -P $timer)
wait $timer
grep -E "instructions retired|peak memory" "$TMPDIR/instructions-$2.txt"
