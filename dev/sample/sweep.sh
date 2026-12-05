#!/bin/bash
# usage: sweep.sh SAMPLE OUTDIR ; parameter sweep of main7.exe (main.cpp with #define BB7) deciders, one family per background job
sample=$1; out=$2; mkdir -p $out/cps $out/rwl $out/ng $out/mcps; cd $out
for L in 1 2 3 4 5 6 8; do for H in 0 1; do for n in 1 2 3 4 5 6 8 10 12; do echo "FAR CPS_LRU maxT 100000 LRUH $L H $H tH 0 n $n run"; done; done; done > cps/cfg.txt
for H in 1 2 3 4 6 8; do for m in 1 2 3 4 6; do for n in 1 2 3 4 6; do echo "FAR RWL_mod maxT 100000 H $H tH 0 mnc 1 mod $m n $n run"; done; done; done > rwl/cfg.txt
for k in 2 3 4 5 6; do for n in 1 2 3; do echo "MitM_CTL n $n NG maxT 100000 NG_n $k run"; done; done > ng/cfg.txt
for L in 2 3 4 6; do for n in 1 2 3; do echo "MitM_CTL n $n sim 1001 CPS_LRU maxT 30000 LRUH $L H 1 tH 1 run"; done; done > mcps/cfg.txt
for name in cps rwl ng mcps; do
  ( cd $name; s=$(date +%s.%N)
    while read c; do sed "s/\$/ $c/" $sample; done < cfg.txt > in.txt
    ../../../TM/main7.exe exec in.txt > out.txt 2> err.txt
    e=$(date +%s.%N)
    grep -A1 '^failed:' err.txt | grep -v -e '^failed:' -e '^--' > failed_lines.txt
    echo -e "$name\t$(wc -l < in.txt)\t$(wc -l < failed_lines.txt)\t$(echo "$e - $s" | bc)" > summary.tsv ) &
done
wait
cat */summary.tsv
