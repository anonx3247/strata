#!/bin/bash
# usage: run3.sh LABEL ENV... -- CMD: three runs, prints output, median instructions, cycles, peak footprint, real
label=$1; shift
envs=(); while [ "$1" != "--" ]; do envs+=("$1"); shift; done; shift
for i in 1 2 3; do
  env "${envs[@]}" /usr/bin/time -l perl -e 'alarm 120; exec @ARGV' "$@" > out.$i 2> time.$i
done
med() { sort -n | sed -n 2p; }
ins=$(for i in 1 2 3; do grep "instructions retired" time.$i | awk '{print $1}'; done | med)
cyc=$(for i in 1 2 3; do grep "cycles elapsed" time.$i | awk '{print $1}'; done | med)
peak=$(for i in 1 2 3; do grep "peak memory footprint" time.$i | awk '{print $1}'; done | med)
real=$(for i in 1 2 3; do grep " real " time.$i | awk '{print $1}'; done | med)
echo "$label | out $(head -c 40 out.1 | tr '\n' ' ') | instr $ins | cycles $cyc | peak $peak | real $real"
