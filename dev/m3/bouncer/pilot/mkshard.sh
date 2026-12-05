#!/bin/bash
# mkshard.sh LIST K NSHARD OUT
#   LIST: residual list (one TM per line, .gz or plain). Shard K = lines with (line_no - 1) % NSHARD == K.
#   Stride sampling over the batch order: deterministic, no shuffle memory, every shard covers the whole list.
#   Full run: NSHARD=124 -> ~99.9k machines per shard (12.39M / 124). Pilot = shard 0.
set -euo pipefail
L=$1; K=$2; N=$3; O=$4
case $L in *.gz) zcat -- "$L" ;; *) cat -- "$L" ;; esac | awk -v k="$K" -v n="$N" '(NR-1)%n==k' > "$O.tmp"
mv "$O.tmp" "$O"
printf '%s\t%s\tshard %s/%s of %s\n' "$(wc -l < "$O")" "$(md5sum < "$O" | cut -c1-32)" "$K" "$N" "$L"
