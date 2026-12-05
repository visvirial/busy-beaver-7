#!/bin/bash
# runs 10 single-thread decider benchmarks in parallel on the 1000-machine random BB7 holdout sample
cd $SCRATCH/bb7/deciders
S=bb7_sample1000.txt
./bench.sh tc1e5    mx.exe "TC maxT 100000 run" $S &
./bench.sh tc1e6    mx.exe "TC maxT 1000000 run" $S &
./bench.sh ng3      mx.exe "chr_LRUH 0 chr_H 0 MitM_CTL NG maxT 10000 NG_n 3 run" $S &
./bench.sh ng_lru   mx.exe "chr_LRUH 8 chr_H 4 MitM_CTL NG maxT 10000 NG_n 3 run" $S &
./bench.sh rwl      mx.exe "MitM_CTL RWL_mod sim 1001 maxT 10000 H 4 mod 2 n 4 run" $S &
./bench.sh cpslru   mx.exe "MitM_CTL CPS_LRU sim 1001 maxT 10000 LRUH 4 H 1 tH 0 n 3 run" $S &
./bench.sh far_cps  main.exe "FAR CPS_LRU maxT 100000 LRUH 3 H 0 tH 0 n 5 run" $S &
./bench.sh far_rwl  main.exe "FAR RWL_mod maxT 100000 H 4 mod 2 n 4 run" $S &
./bench.sh far_rwl2 main.exe "FAR RWL_mod maxT 100000 H 8 mod 3 n 8 run" $S &
./bench.sh rwl_1e5  mx.exe "MitM_CTL RWL_mod sim 1001 maxT 100000 H 6 mod 2 n 4 run" $S &
wait
echo ALLDONE >> bench_results.txt
