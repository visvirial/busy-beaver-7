#!/bin/bash
# CPU baselines: bb7sim single core on 16 machines, then 15 parallel jobs on 60 machines (4 each); linref3 single core
s=$(date +%s.%N); ./bb7sim 268435456 268435456 < cpu16.txt > cpu16_bb7sim.tsv; e=$(date +%s.%N); echo "bb7sim1 $(echo "$e - $s" | bc)"
s=$(date +%s.%N); ../gpulin/linref3 268435456 268435456 1048576 4096 32768 < cpu16.txt > cpu16_linref3.tsv; e=$(date +%s.%N); echo "linref3_1 $(echo "$e - $s" | bc)"
split -n l/15 -d <(head -60 cpu64.txt) cpar_; s=$(date +%s.%N); for p in cpar_??; do ./bb7sim 268435456 268435456 < $p > $p.out & done; wait; e=$(date +%s.%N); echo "bb7sim15 $(echo "$e - $s" | bc)"; cat cpar_??.out > cpu60_bb7sim.tsv; rm cpar_*
