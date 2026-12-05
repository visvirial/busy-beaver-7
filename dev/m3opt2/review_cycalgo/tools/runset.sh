#!/bin/bash
# runset.sh BIN SET S3|S4 [EXTRA ARGS...]: run BIN on sets/SET.in (1 thread, nice 19, memory-capped scope) and
# compare against the production rows sets/SET.exp.tsv / certs sets/SET.exp.certs (all columns except time_s, every
# certificate line; both sides sorted by machine). Output runs/<binname>-SET/.
set -uo pipefail
R=$TMPWORK/m3opt2/review_cycalgo
B=$(readlink -f "$1"); S=$2; ST=$3; shift 3
case $ST in
  S3) A="--time-limit 100000000 --space-limit 262144 --max-record-mb 512" ;;
  S4) A="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100" ;;
esac
O=$R/runs/$(basename "$B")-$S${TAG:+-$TAG}; mkdir -p "$O"
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 /usr/bin/time -f "%e %U %M" -o "$O/time" \
  env ${ENVV:-} "$B" --threads 1 $A "$@" --certs "$O/out.certs" "$R/sets/$S.in" "$O/out.tsv" 2> "$O/err"
rc=$?
norm() { grep -v '^#' "$1" | grep -v $'^tm\t' | awk -F'\t' -v OFS='\t' '{$NF="T"; print}' | sort; }
st=PASS
[ $rc = 0 ] || st="FAIL rc=$rc"
if [ -f "$R/sets/$S.exp.tsv" ]; then
  n=$(norm "$O/out.tsv" | wc -l)
  d=$(diff <(norm "$O/out.tsv") <(norm "$R/sets/$S.exp.tsv") | grep -c '^[<>]')
  c=$(diff <(sort "$O/out.certs") <(sort "$R/sets/$S.exp.certs") | grep -c '^[<>]')
  nc=$(wc -l < "$O/out.certs")
  [ "$d" = 0 ] && [ "$c" = 0 ] || st="FAIL"
  echo "$S $(basename "$B") $st rows=$n rowdiff=$d certs=$nc certdiff=$c time=$(cat "$O/time")" | tee "$O/summary"
else
  echo "$S $(basename "$B") rc=$rc rows=$(norm "$O/out.tsv" | wc -l) certs=$(wc -l < "$O/out.certs") time=$(cat "$O/time")" | tee "$O/summary"
fi
