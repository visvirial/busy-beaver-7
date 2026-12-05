#!/bin/bash
# after run_gpu2: rerun OUT machines with larger SPANMAX
G=../gpulin/gpulin
while kill -0 2780169 2>/dev/null; do sleep 10; done
awk -F"\t" "\$2==\"OUT\"{print \$1}" rest_g32.tsv > r32_out.txt
echo "== e30out start $(date +%T) n=$(wc -l < e30_out.txt)"; $G e30_out.txt 1073741824 1073741824 134217728 4096 32768 86 > e30_out27.tsv 2> e30_out27.log; tail -1 e30_out27.log
if [ -s r32_out.txt ]; then n=$(wc -l < r32_out.txt); s=$(( n < 512 ? n : 512 )); echo "== r32out start $(date +%T) n=$n"; $G r32_out.txt 4294967296 4294967296 8388608 4096 32768 $s > r32_out23.tsv 2> r32_out23.log; tail -1 r32_out23.log; fi
echo "== done3 $(date +%T)"
