#!/bin/bash
# runset.sh BPF B7 SET OUTDIR [THREADS]  -- run one corpus set (see corpus/sets.tsv) with the given binaries.
#   Writes OUTDIR/SET.tsv (+ OUTDIR/SET.certs for bouncer7), OUTDIR/SET.time (/usr/bin/time: wall user maxrss_kb), OUTDIR/SET.err
#   Must be called inside the resource scope (check.sh / mkexpected.sh do that).
set -uo pipefail
BPF=$1; B7=$2; SET=$3; OUT=$4; TH=${5:-2}
D=$(dirname "$(readlink -f "$0")")
line=$(awk -F'\t' -v s="$SET" '$1==s' "$D/corpus/sets.tsv")
[ -n "$line" ] || { echo "unknown set $SET" >&2; exit 2; }
tool=$(cut -f2 <<<"$line"); args=$(cut -f3 <<<"$line")
IN=$D/corpus/$SET.in
mkdir -p "$OUT"
if [ "$tool" = bpf ]; then
  /usr/bin/time -f "%e %U %M" -o "$OUT/$SET.time" "$BPF" --threads "$TH" $args "$IN" "$OUT/$SET.tsv" 2> "$OUT/$SET.err"
else
  /usr/bin/time -f "%e %U %M" -o "$OUT/$SET.time" "$B7" --threads "$TH" $args --certs "$OUT/$SET.certs" "$IN" "$OUT/$SET.tsv" 2> "$OUT/$SET.err"
fi
