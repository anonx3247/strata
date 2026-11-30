#!/bin/sh
# Runs the load app and opens N pages on it (load.py), in one process tree so
# that one guard covers both. Usage: load.sh WEB_LIVE PORT N PUSHES EVERY_SECONDS
set -u
ulimit -n 61440
"$1" load "$2" "$5" > /dev/null 2>&1 &
server=$!
until curl -s -m 1 "http://127.0.0.1:$2/" -o /dev/null; do sleep 1; done
python3 -I "$(dirname "$0")/load.py" "$2" "$3" "$4" "$server"
kill $server
