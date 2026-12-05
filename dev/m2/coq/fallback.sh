#!/bin/bash
# fallback.sh BASE: requeue failed TC lemmas with the M1 budget T_m1 = t0+3p+span+1000 (from BASE/plan/*.tcplan).
# Rows already at T >= T_m1 (or CYC rows) are final failures -> BASE/final_fail.tsv (TM kind T P n0 status file).
# Processed fail files -> fail/handled/.
# launch 2026-11-30: one requeue per fail file, tagged <failfile>_FB<time>, so every file name still starts with its
# batch label (bNNN_ / rNNN_) and progress can be counted per batch.
set -eu
BASE=$1; BIN=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$BASE/fail/handled"
ls "$BASE"/fail/*.tsv >/dev/null 2>&1 || { echo "no failures"; exit 0; }
TM1=$(mktemp "$BASE/plan/tm1.XXXX")
cat "$BASE"/plan/*.tcplan | awk -F'\t' -v OFS='\t' '{print $1,$6}' > "$TM1"
tot=0
for ff in "$BASE"/fail/*.tsv; do
  n=$(basename "$ff" .tsv); tag=${n}_FB$(date +%Y%m%d%H%M%S)
  awk -F'\t' -v OFS='\t' -v FN="$n" 'NR==FNR{tm1[$1]=$2; next}
    { if($2=="TC" && ($1 in tm1) && $3+0 < tm1[$1]+0) print "TC",$1,tm1[$1],$4,0 > "/dev/stdout"; else print $0,FN > "/dev/stderr" }' \
    "$TM1" "$ff" > "$BASE/plan/$tag.plan" 2>> "$BASE/final_fail.tsv"
  mv "$ff" "$BASE/fail/handled/"
  k=$(wc -l < "$BASE/plan/$tag.plan"); tot=$((tot + k))
  if [ "$k" -gt 0 ]; then python3 "$BIN/gen_coq.py" "$BASE/plan/$tag.plan" "$BASE/queue" "$tag" --long-s 600; else rm -f "$BASE/plan/$tag.plan"; fi
done
rm -f "$TM1"
echo "requeued $tot; final failures so far: $(wc -l < "$BASE/final_fail.tsv" 2>/dev/null || echo 0)"
