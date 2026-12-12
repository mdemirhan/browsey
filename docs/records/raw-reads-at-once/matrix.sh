#!/bin/bash
# usage: matrix.sh <seconds> <list> <ops...> -- <modes...> -- <threads...>
cd "$(dirname "$0")"
secs=$1; list=$2; shift 2
ops=(); modes=(); threads=()
while [ "$1" != "--" ]; do ops+=("$1"); shift; done; shift
while [ "$1" != "--" ]; do modes+=("$1"); shift; done; shift
threads=("$@")
for op in "${ops[@]}"; do for m in "${modes[@]}"; do for t in "${threads[@]}"; do
  out=$(./rawstress "$op" "$m" "$t" "$secs" "$list" ${CACHE:-0} 2>&1); rc=$?
  if [ $rc -ne 0 ]; then echo "CRASH rc=$rc op=$op mode=$m threads=$t :: $(echo "$out" | tail -2 | tr '\n' ' ')"; else echo "$out"; fi
done; done; done
