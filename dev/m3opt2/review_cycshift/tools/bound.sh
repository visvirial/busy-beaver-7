#!/bin/bash
# bound.sh NEW REF SET NMAX STAGE(3|4) : per-machine cycle-limit boundary test. For the first NMAX DECIDED machines of
#   sets/SET.prod (cycle_base_steps B = col 15) run NEW and REF (single machine, --threads 1) at --cycle-limit
#   B-1, B, B+1, B+499, a random L in [1, B) and a random L in [B/2, B); compare all non-timing columns + cert lines.
#   Parallel: env P (default 3). Output: runs/bound-SET/.
set -u
D=$TMPWORK/m3opt2/review_cycshift; NEW=$(readlink -f "$1"); REF=$(readlink -f "$2"); SET=$3; NMAX=$4; ST=$5
P=${P:-3}; OUT=$D/runs/bound-$SET; mkdir -p "$OUT/w"
if [ "$ST" = 3 ]; then A="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
else A="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"; fi
awk -F'\t' '$2=="DECIDED"{print $1, $15}' "$D/sets/$SET.prod" | head -n "$NMAX" |
python3 -c '
import sys, random
r = random.Random(7)
for i, l in enumerate(sys.stdin):
    tm, b = l.split(); b = int(b)
    ls = {b - 1, b, b + 1, b + 499, r.randint(1, max(1, b - 1)), r.randint(max(1, b // 2), max(1, b - 1))}
    for L in sorted(ls):
        if L >= 1: print(i, tm, L)
' > "$OUT/jobs.txt"
export NEW REF A OUT
one() {
  i=$1; tm=$2; L=$3; w=$OUT/w/$i.$L; echo "$tm" > $w.in
  for x in NEW REF; do
    nice -n 19 "${!x}" --threads 1 $A --cycle-limit $L --certs $w.$x.certs $w.in $w.$x.tsv 2>/dev/null || echo "RC $x $i $L"
  done
  a=$(grep -v '^#\|^tm' $w.NEW.tsv | awk -F'\t' -v OFS='\t' '{$NF="T";print}'); b=$(grep -v '^#\|^tm' $w.REF.tsv | awk -F'\t' -v OFS='\t' '{$NF="T";print}')
  if [ "$a" = "$b" ] && cmp -s $w.NEW.certs $w.REF.certs; then
    echo "PASS $i $L $(cut -f2,8,15,18,19 <<< "$a" | tr '\t' ' ')"; rm -f $w.*
  else echo "FAIL $i $tm $L"; fi
}
export -f one
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 \
  xargs -P "$P" -L 1 bash -c 'one "$@"' _ < "$OUT/jobs.txt" > "$OUT/result.txt"
echo "jobs=$(wc -l < "$OUT/jobs.txt") pass=$(grep -c ^PASS "$OUT/result.txt") fail=$(grep -c ^FAIL "$OUT/result.txt") rc=$(grep -c ^RC "$OUT/result.txt")"
