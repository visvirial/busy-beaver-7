#!/bin/bash
# adv_run.sh: review regression. For every config line (name input MAXSTEPS LINBUDGET SPANMAX K LINEND|- STRESS_ARGS...):
#  gpulin A (defaults, stdout), gpulin S (stress: small slots / tiny launch budget / small ring, -o chunks),
#  linref3 (16 parts), then byte compare, certcheck of every TC/CYCLER, hsim of every HALT.
G=~/bb7m1/gpulin; R=$SCRATCH/bb7m2/review; cd $R; mkdir -p out
while read t f ms lb sp k le slots spl blk ch nr; do
  [ -z "$t" ] && continue; case $t in \#*) continue;; esac
  E=(); LE=""; [ "$le" != "-" ] && { E=(-E $le); LE=$le; }
  $G/gpulin "${E[@]}" in/$f $ms $lb $sp $k 0 > out/$t.A 2> out/$t.A.log || echo "$t A rc=$?"
  rm -rf out/$t.S; mkdir -p out/$t.S
  $G/gpulin "${E[@]}" -o out/$t.S -c $ch -n $nr in/$f $ms $lb $sp $k 0 $slots $spl $blk 2> out/$t.S.log || echo "$t S rc=$?"
  cat out/$t.S/chunk_*.tsv > out/$t.Scat
  rm -rf out/$t.p; mkdir -p out/$t.p
  split -n l/16 -d -a 2 in/$f out/$t.p/x_
  ls out/$t.p/x_?? | xargs -P 16 -I{} sh -c "ulimit -v 4000000; $G/linref3 $ms $lb $sp $k 0 $LE < {} > {}.o"
  cat out/$t.p/x_??.o > out/$t.cpu
  a=$(cmp -s out/$t.A out/$t.cpu && echo same || echo DIFF); b=$(cmp -s out/$t.Scat out/$t.cpu && echo same || echo DIFF)
  awk -F'\t' '$2=="TC"||$2=="CYCLER"{tm=$1; sub(/_$/,"",tm); n=split(tm,a,"_"); for(i=n;i<7;i++) tm=tm "_------"; print tm, $4, $5, $6}' out/$t.A | sort -u > out/$t.cert
  $G/certcheck < out/$t.cert > out/$t.cc 2>&1
  awk -F'\t' '$2=="HALT"{tm=$1; sub(/_$/,"",tm); n=split(tm,a,"_"); for(i=n;i<7;i++) tm=tm "_------"; print tm, $3}' out/$t.A | sort -u > out/$t.halt
  cut -d' ' -f1 out/$t.halt | $R/hsim $ms > out/$t.hs
  hb=$(awk 'NR==FNR{s[$1]=$2; next} {if ($2!="HALT" || s[$1]!=$3) bad++} END{print bad+0}' out/$t.halt out/$t.hs)
  echo "$t A=$a S=$b $(cut -f2 out/$t.A | sort | uniq -c | tr -s ' \n' ' ') | $(tail -1 out/$t.cc) | halt_bad $hb/$(wc -l < out/$t.halt)"
done < ${1:-configs.txt}
echo ADV_ALLDONE
