#!/bin/bash
# cpu_reg.sh NJOBS: linref3 (M2 spec) for every config, input split into 64 contiguous parts, NJOBS parallel, 4 GB cap each
G=~/bb7m1/gpulin; W=$SCRATCH/bb7m2/fix; cd $W; mkdir -p parts cpu
: > jobs.txt
while read t f ms lb sp k kc; do
  split -n l/64 -d -a 2 $G/$f parts/${t}_
  for p in parts/${t}_??; do echo "$p $ms $lb $sp $k $kc"; done >> jobs.txt
done < $G/configs.txt
# longest configs first
sort -k2,2nr -s jobs.txt > jobs2.txt
xargs -P ${1:-26} -L 1 sh -c 'ulimit -v 4000000; '$G'/linref3 $1 $2 $3 $4 $5 < $0 > $0.out' < jobs2.txt
while read t f ms lb sp k kc; do cat parts/${t}_??.out > cpu/$t.cpu; done < $G/configs.txt
echo CPU_ALLDONE
