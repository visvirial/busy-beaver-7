#!/bin/bash
# usage: run_decider.sh NAME SAMPLEFILE "decider args..."  (run in a work dir; uses ../../TM/main7.exe = main.cpp with #define BB7)
name=$1; sample=$2; shift 2
mkdir -p $name; cd $name
sed "s/\$/ $*/" $sample > in.txt
s=$(date +%s.%N)
../../TM/main7.exe exec in.txt > out.txt 2> err.txt
e=$(date +%s.%N)
grep -A1 '^failed:' err.txt | grep -v '^failed:' | grep -v '^--' | awk '{print $1}' > unsolved.txt
n=$(wc -l < in.txt); u=$(wc -l < unsolved.txt)
echo -e "$name\t$n\t$((n-u))\t$(echo "$e - $s" | bc)\t$*" > summary.tsv
cat summary.tsv
