#!/bin/bash
# vsprod.sh BIN SET... : run BIN on sets/SET.in with production settings (r3_* = S3, r4_* = S4) and compare every
#   non-timing column (keyed by tm, sorted) and every certificate line with the production results (sets/SET.prod/.certs).
#   Env TH (threads, default 3), OUT. nice 19, MemoryMax=16G scope.
set -u
D=$TMPWORK/m3opt2/review_cycshift; BIN=$(readlink -f "$1"); shift; TH=${TH:-3}
OUT=${OUT:-$D/runs/vsprod-$(basename "$BIN")}; mkdir -p "$OUT"
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
fail=0
for s in "$@"; do
  case $s in [rv]3_*) A=$S3 ;; [rv]4_*) A=$S4 ;; esac
  /usr/bin/time -f "%e %U" -o "$OUT/$s.time" systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 \
    "$BIN" --threads $TH $A ${EXTRA:-} --certs "$OUT/$s.certs" "$D/sets/$s.in" "$OUT/$s.tsv" 2> "$OUT/$s.err"
  rc=$?
  a=$(grep -v '^#\|^tm' "$OUT/$s.tsv" | awk -F'\t' -v OFS='\t' '{$NF="T"; print}' | sort | md5sum)
  b=$(awk -F'\t' -v OFS='\t' '{$NF="T"; print}' "$D/sets/$s.prod" | sort | md5sum)
  c=$(sort "$OUT/$s.certs" | md5sum); d=$(sort "$D/sets/$s.certs" | md5sum)
  n=$(grep -vc '^#\|^tm' "$OUT/$s.tsv"); nc=$(wc -l < "$OUT/$s.certs")
  if [ $rc = 0 ] && [ "$a" = "$b" ] && [ "$c" = "$d" ]; then st=PASS; else st=FAIL; fail=1; fi
  echo "$st $s rows=$n certs=$nc rc=$rc time=$(cat "$OUT/$s.time")"
done
[ $fail = 0 ] && echo "VSPROD ALL PASS" || echo "VSPROD SOME FAILED"
