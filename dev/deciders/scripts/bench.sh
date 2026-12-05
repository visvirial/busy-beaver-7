#!/bin/bash
# usage: bench.sh NAME EXE "CMD" SAMPLEFILE  (run from bench root; single thread exec mode)
# writes run_NAME/{in,out,err,log.txt}; appends "NAME wall_s decided N cmd" to bench_results.txt
name=$1; exe=$(readlink -f $2); cmd=$3; sample=$(readlink -f $4); root=$PWD
mkdir -p run_$name && cd run_$name
awk -v c="$cmd" '{print $1" "c}' $sample > in.txt
s=$(date +%s.%N)
$exe exec in.txt > out.txt 2> err.txt
e=$(date +%s.%N)
cd $root
echo "$name $(echo "$e - $s" | bc) decided=$(grep -c ' [NH]$' run_$name/log.txt) N=$(wc -l < $sample) cmd=$cmd" >> bench_results.txt
