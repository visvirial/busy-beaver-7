#!/bin/bash
# cref.sh: CPU linref3 reference for every config line, 16 parts each, at most 16 jobs (host_b)
cd ~/bb7m1/review; mkdir -p parts ref
gcc -O2 -o linref3 linref3.c
while read c s ms lb sp k kc; do
  split -n l/16 -d $s.txt parts/${c}_${s}_
  for p in parts/${c}_${s}_??; do echo "$p $ms $lb $sp $k $kc"; done
done < configs.txt > jobs.txt
xargs -P 16 -L 1 sh -c './linref3 $1 $2 $3 $4 $5 < $0 > $0.out' < jobs.txt
while read c s ms lb sp k kc; do cat parts/${c}_${s}_??.out > ref/${c}_${s}.cpu; done < configs.txt
echo ALLDONE
