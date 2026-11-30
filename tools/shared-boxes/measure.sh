#!/bin/sh
# Instructions (median of 5) and allocations of each kind in cost.st:
# tools/shared-boxes/measure.sh PROGRAM N
prog=$1
n=$2
for kind in plain_write box_write box_write_shared box_write_kept plain_read box_read lend in_place; do
  m=$(n=$n; for r in 1 2 3 4 5; do /usr/bin/time -l "$prog" $kind $n 2>&1 >/dev/null | awk '/instructions retired/ {print $1}'; done | sort -n | sed -n 3p)
  a=$(STRATA_MEMORY=1 "$prog" $kind $n 2>&1 >/dev/null | awk '{print $2}')
  echo "$kind $n instructions=$m allocated=$a"
done
