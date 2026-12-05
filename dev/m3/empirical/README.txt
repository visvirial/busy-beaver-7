M3 empirical survey (2026-11-30): behavior classification of the part of sample20k that M1/M2 do not decide (the residual). Heuristic, not a decider.
residual.txt   = sample20k − tc_all.tsv(TC/CYC 410) − halts.tsv(20) = 19,570 machines
behav.c        = 1e8-step simulator + classifier (gcc -O2 -march=native). Analyzes the record events of each side (R/L) (step and state at which a new cell is first reached):
                 LIN: q-periodic with P<=512 and Δ_P t constant / QUAD: Δ²_P t constant >0 (the record times of an exact bouncer are quadratic in k)
                 / GEO: Δ_{i+P} − aΔ_i constant (a=2..9, exact counter type). The window is the last max(4P,24)+2P records.
                 For a QUAD side, the 4 time points of records n-3P..n are re-simulated, the tape is collapsed (w^k, |w|<=64, k>=4 → (w)), and shape=1 if the skeletons match.
                 Number of literals lit in the final tape after collapse (lit/span = degree of irregularity), number of repeated blocks reps, number of records on each side (1e6,1e7,1e8).
analyze.py     = behav_all.tsv + classes20k.tsv (bb7sim span growth classes) + e30_out27.tsv -> classes_residual.tsv, summary.txt
                 Classification order: LIN→A, QUAD+shape→B1, QUAD→B2, bounded→Z, sqrt: lit/span<5% & one side log→C1, <5% & reps<=10→C2a,
                 <5%→C2b, 5-20%→D1, >=20%→D2; subsqrt: <5%→E1 else E2; log: GEO→F1 else F2; mid/linear/irregular: <5%→G1 else G2.
behav_all.tsv  = raw output (columns: tm steps span nR kindR PR CR lastR nL kindL PL CL lastL shapeR shapeL halted fullR fullL
                 cntR(1e6,1e7,1e8) cntL lit reps skeleton secs)
classes_residual.tsv = class per machine; summary.txt = tables, cross-tabulations, examples
A47.txt / A47_bb7sim_1e9.tsv = the 47 class-A machines: bb7sim Lin (budget 1e9) detects 0 of them → not true TC (the window lies within a single extension burst)
run/go.sh      = launcher for 4 parallel jobs on host_c (split with 4 parallel jobs on host_b, ~20 minutes in total, ~2.2 CPU-h). host_b /tmp/USERNAME_m3emp has been deleted.
