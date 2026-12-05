#!/bin/bash
cd $WORK/m3opt/review_b7sim; mkdir -p ed
B=base; n=0; f=0
for sp in 4097 1024 17; do
 python3 -I edge.py fz/g_1000000_${sp}.b.tsv $sp > ed/list_$sp.txt
 while read tm t s; do
  echo "$tm" > ed/m.txt
  r=$(./cmp1.sh ed/m.txt ed/x --time-limit $t --space-limit $s); n=$((n+1))
  case $r in PASS*) ;; *) f=$((f+1)); echo "$r $tm"; cp ed/x.b.tsv ed/fail_$f.b.tsv; cp ed/x.c.tsv ed/fail_$f.c.tsv;; esac
 done < ed/list_$sp.txt
done
echo "EDGE_DONE runs=$n fails=$f"
