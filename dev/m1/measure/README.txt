MEASURE (M1 follow-up, 2026-11-30): gpulin (../gpulin, md5 gpulin.cu 8cb3fa18...) on sample20k, RTX 3080 host_a.
All GPU runs: SPANMAX 2^20, K 4096, KC 32768, 20480 slots (unless noted). classify.py -> classes20k.tsv (bb7sim growth
classes, same rules as sample/analyze_sim.py), rest.txt = the 19,242 sample machines not in ext758 (sqrt 10819, log 6359,
sub-sqrt 2064). analyze.py: per-class counts and Wilson 95% CI.

Runs (run_gpu.sh, run_gpu2.sh, run_gpu3.sh; logs *.log, run_gpu*.out):
  ext758_g28   ext758, 3e8 steps, lin 2^28: 258 TC + 1 CYC, 34 OUT (== ../gpulin/results/ext758_gpu.tsv byte-identical)
               all 253 bb7sim detections found (same d/p), 6 new (ext758_g28_new.txt), 82 s (latency bound, 1.9e9 st/s)
  s100k_g24    sample20k x5 (100k), 2^24: 4.05e10 st/s (5 waves of 20480 slots, last wave partly idle)
  rest_g28     rest, 2^28: 47 TC, 110 s, 4.69e10 st/s
  rest_g30     rest, 2^30: 99 TC, 7 HALT, 452 s, 4.55e10 st/s
  rest_g32     rest, 2^32: 124 TC, 19 HALT, 0 OUT, 1829 s, 4.49e10 st/s
  ext758_g30   ext758, 2^30: 278 TC + 1 CYC, 1 HALT, 86 OUT; e30_out27: the 86 OUT at SPANMAX 2^27: 7 TC (spans <= 2.04M)
  TC sets nest: rest28 < rest30 < rest32, ext28 < ext30; certificates of r28 TCs unchanged at 2^30.
CPU baseline (run_cpu.sh, host_a): bb7sim (-O2 -march=native) 2^28/lin 2^28 on 16 rest machines, 1 core: 1.83e8 st/s;
  15 jobs in parallel (60 machines): 1.28e8 st/s per core; linref3: 2.25e7 st/s.
Verification of every TC/CYCLER (410 = ext28 259 + rest30 99 + new2 45 (rest32 new 25, ext30 new 20) + e30out 7):
  certcheck (C, host_a): certcheck_all.out, certcheck_new2.out, certcheck_e30out.out -> 410 OK, 0 BAD
  verify_lin.py (Python, host_b 9-16 jobs, runv*.sh): 410 verified_ok, 0 bad
HALT (20 = rest32 19 + ext30 1, halts.tsv): bb7sim 4.3e9 (bb7sim_halts.out) and halt_check.py (independent Python,
  halt_check_py.out) both reach the '---' transition at exactly the gpulin step count. Steps 3.04e8 .. 3.92e9.
  NOTE: contradicts the assumption that the list was GPU-simulated to 1e12 (plan.md 0.5); these may be the parents of
  David SG's pending TNF children (unchecked).
tc_all.tsv: every TC/CYCLER found, with class, first budget, certificate, and whether bb7sim(2^28) had it.
