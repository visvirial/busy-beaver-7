M2 FIX: gpulin v4 (2026-11-30). host_a ~/bb7m1/gpulin: gpulin (new), gpulin_m1 / gpulin_m1.cu, linref3 (new), linref3_m1 / linref3_m1.c.
Build:  /usr/local/cuda/bin/nvcc -O3 -arch=sm_86 -o gpulin gpulin.cu ; gcc -O2 -o linref3 linref3.c
md5 gpulin.cu 755907c0a54e288c06a8b714b1214f3d, linref3.c 8148a080af7ba5ea9eccd42cc0017311

Changes (spec in the linref3.c header, gpulin.cu reproduces it bit for bit)
 (a) C cycler slot is a FULL-tape snapshot (visited [L,R]) at steps 0,1,2,..,2^k < LINBUDGET, checked whenever state and
     head position repeat (GPU filters: head word + position-aware tape hash; both are functions of the tape, so the filter
     loses nothing), then an exact compare of [L,R] (cells outside the snapshot range = blank). Equivalent to bb7sim's d=0
     test, so every cycler with span <= SPANMAX is found at the same step as bb7sim. KC argument is ignored now.
 (b) Grace window: snapshots stop at 2^K (first power of two >= LINBUDGET) as before, but all existing snapshots stay
     checked (count snapshots continue) until E = max(2^K, LINEND), LINEND = MAXSTEPS by default (gpulin -E, linref3 6th arg).
     Detection after a record snapshot s >= 2^(K-1) needs s + p; s - 2^(K-1) <= one record gap <= p in the TC regime, so
     with MAXSTEPS >= 1.5 * 2^K every TC that bb7sim(LINBUDGET) finds from its 2^(K-1) snapshot is found. With
     MAXSTEPS == LINBUDGET (the planned M2 setting) the grace window is empty: such TCs can still be missed (documented).
 (c) Input: <= 7 states, missing states padded with halting transitions, lines starting with a digit or '-' are TMs
     (M1 silently dropped '-'-leading lines such as ---1RB_...), malformed lines -> status BADTM (M1 gpulin aborted, linref3
     used stale transitions). Same rules in both programs (padtest.txt).
 (d) Streaming: ring of NCHUNKS (4) chunks of CHUNK machines resident on the GPU; finished chunks are written in input order
     (stdout, or -o DIR: chunk_NNNNNN.tsv via .tmp + fsync + rename; existing chunks skipped on restart). No per-chunk tail:
     slots take machines of the next chunk while the previous one finishes. -M MEM_MB (default 6000) caps device memory
     by reducing SLOTS (memory = SLOTS*(4*(SPANMAX/8+64)+K/4+~400) + ring 104 B/machine).
 run_m2.sh INPUT WORKDIR MAXSTEPS LINBUDGET SPANMAX K [CHUNK] [MEM_MB] [gpulin options]: flock per WORKDIR, up to 6 tries
     (60 s apart), host process under systemd-run MemoryMax=16G, final check of every chunk's line count and of the
     input order (streaming cmp), WORKDIR/DONE with the status summary. Resume test (sample20k 2^26, chunk 2000, killed after
     4 chunks, restarted): concatenated chunks byte-identical to a direct run (logs/resume_test.out).

Regression (configs.txt; gpu_reg.sh, cpu_reg.sh, check_reg.sh, final_reg.sh; logs/check.out, logs/final.out)
 each config: gpulin A (defaults, stdout), gpulin B (997 slots, 100003 steps/launch, block 32, -c 1000 -n 3 -o chunks),
 linref3 (64 parts), gpulin_m1. A == B == linref3 byte-identical (all 13 fields) on all 10 configs.
 M1 -> M2 (cmp_m1.py, row by row): removed 0 everywhere; every M1 TC/CYCLER row is byte-identical in M2.
   ext    3e8/2^28/2^20      M1 258 TC 1 CYC -> M2 260 TC 1 CYC (UNKNOWN->TC 2, grace 2^28..3e8)
   r3k    3e8/2^28/2^20      identical (8 TC)
   s20k   2^24/2^24          identical (50 TC)
   s20kg  1.5*2^24/2^24      50 -> 105 TC (UNKNOWN->TC 54, OUT->TC 1)
   mutB   2^26/2^26/65536    identical (11636 TC, 829 CYC)
   mutG   2^26/2^25/65536    11630 -> 11634 TC (OUT->TC 3, UNKNOWN->TC 1)
   synA   2^20/2^19/1088, synC 2^22/2^22/4096: identical on the 18710 rows M1 had; +1290 '-'-leading rows (all HALT at step 1)
   champ  2^27/2^27/131072   34 -> 56 CYCLER (UNKNOWN->CYCLER 22), TC 764
   champG 1.5*2^27/2^27      + 2 TC (UNKNOWN->TC 2)
 certcheck: 27519 distinct TC/CYCLER certificates of all M2 outputs: OK 27519, BAD 0. hsim: 8898 distinct HALT claims, same
 step, 0 bad (note: check with awk, `join` mis-pairs keys containing '_'/'-' under the default locale).
 Champ 24 misses of the M1 review (miss24.txt) vs bb7ref (review results/C2_champ.bref.gz):
   22 cyclers (span 12.3k > KC/2 = 4096): all found in champ with the same t0 = 2^26 and p (2, 4, 70) as bb7sim.
   2 TCs (d=44, p = 47.19M / 47.20M, bb7sim t0 = 2^26, found at 1.143e8): the first right record after 2^26 is at
     9.435e7 (27M later: only 44 records per 47M-step period), so the R check needs 9.435e7 + p = 1.415e8 > 2^27.
     Not found at MAXSTEPS = 2^27 (no grace room); found in champG (MAXSTEPS 1.5*2^27) by the R slot.
   champ vs bb7ref overall: bb7ref 591 detections, M2 champ misses only those 2, champG misses 0; M2 has 231 extra.
Throughput (tp.sh, sample20k, 2^30/2^30, K 4096): see tp section below.
Files: gpulin.cu linref3.c (M2), *_m1.* (M1 copies), run_m2.sh, cmp_m1.py, configs.txt, *_reg.sh, tp.sh, padtest.txt,
 certcheck.c bb7ref.c hsim.c tocert.sh (unchanged copies), champ.txt miss24.txt, results/ (M1 and M2 outputs, gz), logs/.

Throughput at 2^30 (tp.sh, logs/tp.out, results/tp_2p30_sample20k.tgz): sample20k (20k mixed), MAXSTEPS = LINBUDGET = 2^30, K 4096
   M1 gpulin_m1  SPANMAX 2^20, 20000 slots, peak 7841 MiB:  456 s, 4.62e10 steps/s
   M2 gpulin     SPANMAX 2^20, -M 6000 -> 11234 slots, 5893 MiB: 856 s, 2.46e10 (output byte-identical to M1)
   M2 gpulin     SPANMAX 2^20, -M 9000 -> 16938 slots, 8759 MiB: 890 s, 2.37e10 (2 waves on 20k machines)
   M2 gpulin     SPANMAX 2^19, -M 6000 -> 20480 slots, 5409 MiB: 446 s, 4.72e10 (+2%; 115 OUT instead of 86: 6 TC and
                 23 UNKNOWN of the 2^20 run become OUT; all other rows identical)
 Per-slot speed is unchanged (2.31e6 steps/s/slot for M1 and M2 s19): the GPU is latency bound below ~20k slots, and the
 4th full-tape buffer (C) costs SPANMAX/8 bytes per slot. Recommendation for the full list: SPANMAX 2^19 under 6 GB
 (~4.7e10, 12.66M * 2^30 / 4.7e10 = ~80 GPU-h), then rerun only the OUT rows (~0.6%) at SPANMAX 2^20..2^21 with few slots.
 certcheck of all 378 distinct TC/CYCLER certificates of the tp runs: OK 378, BAD 0.
