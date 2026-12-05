#!/bin/bash
# final_reg.sh: final binaries (accept '-'-leading TM lines). syn configs: full rerun (A, B, CPU);
# other configs: rerun A and compare with the earlier A (only the input filter changed).
G=~/bb7m1/gpulin; W=$SCRATCH/bb7m2/fix; cd $W; mkdir -p fin
while read t f ms lb sp k kc; do
  $G/gpulin $G/$f $ms $lb $sp $k $kc > fin/$t.A 2> fin/$t.A.log
  case $t in syn*)
    rm -rf fin/$t.Bdir; mkdir -p fin/$t.Bdir
    $G/gpulin -o fin/$t.Bdir -c 1000 -n 3 $G/$f $ms $lb $sp $k $kc 997 100003 32 2> fin/$t.B.log; cat fin/$t.Bdir/chunk_*.tsv > fin/$t.B
    split -n l/24 -d $G/$f fin/${t}_p_
    for p in fin/${t}_p_??; do $G/linref3 $ms $lb $sp $k $kc < $p > $p.out & done; wait
    cat fin/${t}_p_??.out > fin/$t.cpu; rm fin/${t}_p_*
    echo "$t A:$(cmp -s fin/$t.cpu fin/$t.A && echo same || echo DIFF) B:$(cmp -s fin/$t.cpu fin/$t.B && echo same || echo DIFF) rows $(wc -l < fin/$t.A) | $(cut -f2 fin/$t.A | sort | uniq -c | tr -s ' \n' ' ')"
    python3 $G/cmp_m1.py gpu/$t.M1 fin/$t.A;;
  *) echo "$t final A vs earlier A: $(cmp -s fin/$t.A gpu/$t.A && echo same || echo DIFF)";;
  esac
done < $G/configs.txt
echo FINAL_ALLDONE
