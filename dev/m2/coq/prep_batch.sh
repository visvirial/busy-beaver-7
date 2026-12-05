#!/bin/bash
# prep_batch.sh BASE BATCH CHUNK_TSV [NPAR=16] [LONG_S=900]
# Plans and queues the BusyCoq proofs for the TC and CYCLER rows of one verified M2 batch.
#   BASE/plan/BATCH.tcin   TC rows: TM t0 p d L R            (gpulin certificate fields)
#   BASE/plan/BATCH.tcplan tcplan output: TM t0 p d span T_m1 T_min n p_found status sim_s
#   BASE/plan/BATCH.plan   gen_coq input: kind TM T P n0
#       TC  : T = T_min (tcplan OK) or T_m1 = t0+3p+span+1000 (tcplan NF)
#       CYC : T = t0+p+span+1000 (real step >= t0+p, so the visited region is final), n0 = p+1 (find_cycle)
#   BASE/queue/BATCH_F*.v, BASE/queue/long/BATCH_L*.v (gen_coq.py)
# tcplan HALT (never expected) aborts the batch.
set -euo pipefail
BASE=$1; B=$2; CH=$3; NPAR=${4:-16}; LONG_S=${5:-900}
BIN=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$BASE/plan" "$BASE/queue/long"
P=$BASE/plan/$B
[ -e "$P.queued" ] && { echo "$B already queued"; exit 0; }
if [ ! -s "$P.plan" ]; then   # launch 2026-11-30: resumable; .plan written, then queue files, then the .queued marker
awk -F'\t' '$2=="TC"{print $1,$4,$5,$6,$10,$11}' "$CH" > "$P.tcin"
awk -F'\t' '$2=="CYCLER"{print $1,$4,$5,$6,$10,$11}' "$CH" > "$P.cycin"
T=$(mktemp -d "$BASE/plan/tmp.$B.XXXX")
split -n r/$NPAR -d "$P.tcin" "$T/part."
for f in "$T"/part.*; do
  if [ -n "${BB7_NOSYSTEMD:-}" ]; then LIM=(prlimit --as=1073741824 --)   # 2026-12-01: rented hosts (VAST.md)
  else LIM=(systemd-run --user --scope -q -p MemoryMax=1G -p MemorySwapMax=0); fi
  "${LIM[@]}" "$BIN/tcplan" < "$f" > "$f.out" &
done
wait
cat "$T"/part.*.out > "$P.tcplan.tmp"
n_in=$(wc -l < "$P.tcin"); n_out=$(wc -l < "$P.tcplan.tmp")
[ "$n_in" = "$n_out" ] || { echo "tcplan lost rows $n_in $n_out"; exit 1; }
if awk -F'\t' '$10=="HALT"' "$P.tcplan.tmp" | grep -q .; then echo "tcplan HALT in $B"; exit 1; fi
mv "$P.tcplan.tmp" "$P.tcplan"; rm -rf "$T"
{ awk -F'\t' -v OFS='\t' '{print "TC",$1,$7,$3,0}' "$P.tcplan"
  awk -v OFS='\t' '{span=$6-$5+1; print "CYC",$1,$2+$3+span+1000,$3,$3+1}' "$P.cycin"; } > "$P.plan.tmp"
mv "$P.plan.tmp" "$P.plan"
fi
python3 "$BIN/gen_coq.py" "$P.plan" "$BASE/queue" "$B" --long-s "$LONG_S"
touch "$P.queued"
echo "$B planned: TC $(wc -l < "$P.tcin") (NF $(awk -F'\t' '$10=="NF"' "$P.tcplan" | wc -l)) CYC $(wc -l < "$P.cycin")"
