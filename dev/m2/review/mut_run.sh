#!/bin/bash
# mut_run.sh: run each mutant gpulin on several configs, report diff count vs linref3 and certcheck BAD count
R=$SCRATCH/bb7m2/review; G=~/bb7m1/gpulin; cd $R
for m in ${MUTS:-mut/g_??}; do
  for t in r2 r6 c1 v1 m1; do
    read _ f ms lb sp k le _ < <(grep "^$t " configs.txt)
    E=(); [ "$le" != "-" ] && E=(-E $le)
    $m "${E[@]}" in/$f $ms $lb $sp $k 0 > out/mut.tmp 2>/dev/null
    nd=$(paste out/mut.tmp out/$t.cpu | awk -F'\t' '{for(i=1;i<=13;i++) if ($i!=$(i+13)) {d++; break}} END{print d+0}')
    awk -F'\t' '$2=="TC"||$2=="CYCLER"{tm=$1; n=split(tm,a,"_"); for(i=n;i<7;i++) tm=tm "_------"; print tm, $4, $5, $6}' out/mut.tmp | sort -u | $G/certcheck | tail -1 > out/mut.cc
    echo "$m $t diff=$nd $(cat out/mut.cc)"
  done
done
echo MUT_ALLDONE
