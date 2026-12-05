#!/bin/bash
# grid.sh BIN_A BIN_B: option grid on q3_cyc (S3 settings) / q4_cyc (S4 settings) and raw3 (S3); A vs B, every
# non-time column and certificate line. Output runs/grid-*/.
set -uo pipefail
R=$TMPWORK/m3opt2/review_cycalgo
A=$(readlink -f "$1"); B=$(readlink -f "$2")
norm() { grep -v $'^tm\t' "$1" | awk -F'\t' -v OFS='\t' '/^#/{print;next}{$NF="T"; print}'; }
run() { # set stage tag args...
  local s=$1 st=$2 tag=$3; shift 3
  for x in A B; do
    bin=$A; [ $x = B ] && bin=$B
    TAG=$tag-$x "$R/tools/runset.sh" "$bin" "$s" "$st" "$@" > /dev/null
  done
  local da=$R/runs/$(basename "$A")-$s-$tag-A db=$R/runs/$(basename "$B")-$s-$tag-B st2=SAME
  cmp -s <(norm "$da/out.tsv") <(norm "$db/out.tsv") && cmp -s "$da/out.certs" "$db/out.certs" || st2=DIFF
  echo "$s $tag $st2 rows=$(grep -vc '^#\|^tm' "$da/out.tsv") dec=$(wc -l < "$da/out.certs") tA=$(cut -d' ' -f2 "$da/time") tB=$(cut -d' ' -f2 "$db/time")"
}
run raw3 S3 base
for s in q3_cyc:S3 q4_cyc:S4; do
  set=${s%:*}; st=${s#*:}
  run $set $st g1 --triples both --split both
  run $set $st g2 --triples last --split dp
  run $set $st g3 --cycle-factor 1.5
  run $set $st g4 --cycle-limit 20000
  run $set $st g5 --cycle-limit 300000
  run $set $st g6 --max-candidates 7
  run $set $st g7 --triples both --split both --cycle-limit 1000000
done
