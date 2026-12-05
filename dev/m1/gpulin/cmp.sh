#!/bin/bash
# cmp.sh TMFILE MAXSTEPS LINBUDGET SPANMAX K KC TAG [SLOTS] : linref3 (15 jobs) vs gpulin, byte-identical check
f=$1; tag=$7; slots=${8:-12288}
mkdir -p runs; split -n l/15 -d $f runs/${tag}_part_
for p in runs/${tag}_part_??; do ./linref3 $2 $3 $4 $5 $6 < $p > $p.out & done
./gpulin $f $2 $3 $4 $5 $6 $slots > runs/${tag}.gpu 2> runs/${tag}.gpulog
wait
cat runs/${tag}_part_??.out > runs/${tag}.cpu; rm runs/${tag}_part_*
if cmp -s runs/${tag}.cpu runs/${tag}.gpu; then echo "$tag IDENTICAL $(wc -l < runs/${tag}.gpu) lines"; else echo "$tag DIFF $(diff runs/${tag}.cpu runs/${tag}.gpu | grep -c "^<") lines"; fi
echo "$tag status: $(cut -f2 runs/${tag}.gpu | sort | uniq -c | tr -s " \n" " ")"; echo "$tag src: $(cut -f13 runs/${tag}.gpu | sort | uniq -c | tr -s " \n" " ")"; tail -1 runs/${tag}.gpulog
