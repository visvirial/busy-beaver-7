#!/bin/bash
# negative-test wrapper: runs baseline bpf, then corrupts the records column of the 5th data row
D=$(dirname "$(readlink -f "$0")")/..
out=${@: -1}; "$D/bin/bpf" "$@" || exit $?
awk -F'\t' -v OFS='\t' '!/^#/ && !/^tm\t/ {n++; if (n==5) $3=$3+1} {print}' "$out" > "$out.m" && mv "$out.m" "$out"
