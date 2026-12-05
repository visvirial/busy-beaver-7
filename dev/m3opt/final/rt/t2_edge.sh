#!/bin/bash
# review_b7sim edge.sh: Halted/OOS rows at T-1,T,T+1 (base run live)
cd $WORK/m3opt/final/rt; mkdir -p o; R=$WORK/m3opt/review_b7sim; n=0; f=0
for sp in 4097 1024 17; do
 while read tm t s; do
  echo "$tm" > o/edge_m.txt
  r=$(./cmp1.sh o/edge_m.txt o/edge --time-limit $t --space-limit $s); n=$((n+1))
  case $r in PASS*) ;; *) f=$((f+1)); echo "$r $tm $t $s";; esac
 done < $R/ed/list_$sp.txt
done
echo "T2_DONE runs=$n fails=$f"
