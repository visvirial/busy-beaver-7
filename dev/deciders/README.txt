BB(7) decider survey (2026-11-29). Small files only.
sample/bb7_{first,sample}1000.txt  BB7 holdout samples from github.com/thomasreus-bb/BB7-vampirs input/ (list version unknown, pre-2026-10-22)
scripts/main_bb7.cpp      = TM/main.cpp with line 146 '#define BB7' (has FAR + MitM_CTL; no TC)
scripts/mx_main_upstream.cpp = github.com/ccz181078/TM main.cpp (pushed 2026-02-06; TC + MitM_CTL, BB7 default)
scripts/bench.sh, runbench.sh  single-thread exec-mode timing on 1000 random-sample holdouts (host_a, 10 jobs in parallel)
results/bench_host_a_1thread.txt  wall time per 1000 TMs per decider config
results/far_rwl_decided_sample.txt  machines that FAR RWL_mod apparently decided (UNVERIFIED parse of err.txt order)
Remote cleanup: host_a:$SCRATCH/bb7/deciders (2026-11-29, few MB: sources, binaries, run_* dirs,
  David5768/David-BB7-GPU-Deciders sources+binaries compiled but NOT run). Recreate: scp scripts+sample, g++ -O2 -fopenmp -std=c++17;
  David repo: https://github.com/David5768/David-BB7-GPU-Deciders (nvcc -O3 -arch=sm_86 -std=c++17).
