m3/gpu/proto (2026-12-01): prototype and validation of bpf, an exact "candidates = 0" pre-filter for bouncer7

Files
  bpf.c / bpf        C implementation (gcc -O3 -march=x86-64-v3 -pthread -o bpf bpf.c).
                     Reproduces bouncer7's RecordDetect (time/space limit, max_record_bytes) and find_progressions exactly,
                     keeping only (steps, state, dir) per record (no tape copy, no split).
                     Output: tm reason records sim_steps candidates t_sim t_enum [cand_forward t_forward]
                     --first  stop the enumeration at the first candidate (for the production filter; candidates is 0/1)
                     --check  also run a literal port of find_progressions (count_progressions) and print it alongside
                     --nomacro naive simulation, one step at a time (reference implementation)
  val/               full validation of all 19,570 residual machines (host_c 2 threads, MemoryMax=8G scope). run_val.sh, *.tsv, *.err
  analysis/validate.py, validate_out.txt   comparison with the S2/S3 labels and extrapolation to the full list

Two speedups (both give exactly the same output, checked on all machines)
 1. macro step: the tape is bit-packed, and an aligned 8-cell window is crossed with a single table lookup (7 states x 256 x 8 head positions).
    Used only when the window and the exit cells on both sides are inside the visited interval [left,right] (no record can happen there).
    At the edges, just before the time limit, and for halts / loops over 1000 steps inside the window, one step at a time. 3.15 ns/step -> 0.31-0.36 ns/step (host_c).
 2. Closed form of find_progressions: (k, i mod k) yields a candidate <=> the "last 4 records" of that residue class
    (e-3k, e-2k, e-k, e; e in [R-k, R-1]) have the same (state, dir) and equal second differences.
    Proof: if a candidate is produced, the last 4 points are contained in that progression. Conversely, when the last 4 points satisfy the condition, let s be
    the start of the largest trailing progression of that residue class. The points i (i ≡ s) visited by the forward scan do not jump over s:
    if a scan run covers i..i+(L+2)k and the next i' = i+(L+1)k > s, then s, s+k, s+2k are in the run and the second differences match,
    and the run continues to the end (breaking in the middle would contradict the trailing progression), so a candidate is produced there.
    A simple O(R^2/18) loop. Matches the forward port on all 19,570 machines x S2/S3, down to the counts.

Validation results are in analysis/validate_out.txt. A GPU version (Step 2) was not built (reason in the report: with the CPU version the full-list cost of the
pre-filter dropped to 114 core-h, so the most a GPU could save is less than that).

================================================================================
Review (2026-12-01, adversarial review. Work and raw data in m3/gpu/review/)
================================================================================
Verdict: the conclusion of the 3 reports (cpuprof / mapping / proto) that "there is no point running M3 (S3 = 1e8) on GPU" is supported.
However, the GPU-side numbers are about 3x too pessimistic, and the CPU side is optimistic since it is based on host_c (2 threads, turbo). The conclusion does not change.

1. Re-checking recall (bpf.c rebuilt in review/; the binary is byte-identical to proto/bpf. host_c 2 threads, MemoryMax=8G scope)
   | Target | Setting | Machines | decided | Missed (cand=0) | Mismatches |
   |---|---|---:|---:|---:|---:|
   | all S3 decided | S3 (1e8/262144/512MB) | 563 | 563 | 0 | 0 |
   | all S2 decided | S2 (1e7/65536/256MB) | 299 | 299 | 0 | 0 |
   | all S1 decided | upstream (250000/1024) | 36 | 36 | 0 | 0 |
   | random residual 2,000 (r2000.txt) | S3 | 2,000 | 53 | 0 | 0 (records/sim_steps/reason/candidates all match) |
   | same, --first | S3 | 2,000 | 53 | 0 | keep/drop decisions all match (drops 1,067 machines = 53.4%) |
   | known BB5 bouncers | upstream | 971 | 971 | 0 | 0 |
   | rand5 (port/tests) | upstream | 200,000 | 114,657 | 0 | 0 (the 73,607 halts also match as Halted) |
   | rand6 (port/tests) | 1e5/4096 | 200,000 | 117,977 | 0 | 0 |
   | big5 (port/tests) | upstream | 2,000,000 | 1,147,531 | 0 | 9 (below) |
   0 missed out of 1,382,147 decided machines in total. Candidate counts of the closed form and the forward port also match on all machines.
   - The 9 mismatches in big5: all are OutOfSpace UNDECIDED, with bpf giving more candidates (964→965 etc.). An independent Python implementation (review/fp.py)
     agreed with bpf. The cause is that bouncer7's (= upstream beaver's) move_head does pos.wrapping_sub(1) at the left end, which becomes usize::MAX,
     and finally creates one spurious "R direction" record. bpf counts it as L.
     → bpf is exactly equivalent only for settings where OutOfSpace cannot happen. In S2/S3 (and the S4 = 1e9/1M/2GB proposed by gap), max_record_bytes gives
       span ≤ sqrt(2·max_record_bytes)+1 (S3: ≤ 32,769 < 262,144/2), so OutOfSpace cannot occur and exact equivalence holds.
       Be careful when using bpf with a smaller space_limit (in theory a spurious record could still make only bouncer7 produce a candidate).
   - Bonus: ran mapping/clean (the split-patch version) on rand5 200k and the 971 known BB5 machines with upstream settings; all columns match port's existing output
     (except time columns; including the certificate columns). This covers the main part of the known-BB5-solutions test that mapping listed as "not done" (halt/ch300 not done).

2. Recomputing the main numbers (review/recompute.py, from the raw TSVs)
   (a) Current bouncer7 S3 on everything: Σtime_s of S3_all.tsv = 22,190 core-s → 3,902 core-h (reproduced). But it mixes host_c/host_b:
       host_c alone gives 3,212, host_b alone 4,363 core-h (host_b is 1.36x slower per machine). Production uses the 64 threads (incl. HT) of host_b/host_a,
       so the host_b value should be considered closer.
   (b) bpf on everything: S3_first 33.0 ms/machine → 113.7 core-h (reproduced). From the --first wall of r2000, 32.9 ms/machine → 113 core-h; the --check version 131 core-h.
       These are values using only 2 threads of host_c (turbo active). Converted to host_b (×1.36), about 155 core-h.
   (c) Split-patch version B: mapping hard-codes 1,340 (the ratio of the bits version). With the clean version's ratio 0.3396, 1,325 core-h.
       The 400 machines are dominated by the heavy tail (sample S3 mean 1.44 s vs population 1.135 s), so the bootstrap 95% CI is [1,070, 1,680].
       The remaining part for B+ is 848 [690, 1,070] → B+ = 114 + 848 ≈ 960 [810, 1,180] core-h. Saving about 360 core-h (27% of B).
   - Including Coq: S3 decided 356,438 machines × 4.56 core-s (coq_batch recommended setting) = 451 core-h. End to end,
     B ≈ 1,780, B+ ≈ 1,410 core-h, and the effect of bpf is −20% (not 27.5%). Converted to host_b, B+ ≈ 1,850 core-h or so.

3. Checking GPU throughput (m2/RUN.md, m2/vast/STATUS.md)
   - "4090 ≈ 4.5e10 steps/s" is wrong. 4.7e10 is a short measurement on host_a's 3080; host_a's sustained production value is 3.3e10 (thermal throttling).
     Vast 4090s processed the same 100k batches in 793–866 s (host_a 3,280–3,442 s), which back-calculates to about 1.3e11 steps/s (≈ 4x host_a).
     The 1.3e11 that mapping called "unconfirmed" is a value from measurement.
   - Corrected: the full 1.24e15 steps on a 4090 → about 2.7 GPU-h ≈ $1.2 (cpuprof's 7.6 h/$3.4 and mapping's 8.5–10 h/$4 are about 3x too high).
     On host_a's 3080, about 10.4 h at the sustained rate.
     CPU is ahead by about 1.7x (proto's "about 4x" is too high). But this compares CPU macro steps with naive GPU steps (gpulin does one step at a time).
     Putting macro tables on the GPU could reverse this, but the effect is uncertain due to warp divergence and table memory.
   - Naive step vs naive step (mapping's 3.3e8 steps/s/thread), the 4090 is about 4x cheaper. mapping's "1.4x" comes from underestimating the 4090 speed.

4. Checking optimistic/pessimistic assumptions
   - Coq (451 core-h) is constant regardless of the decider method. Savings stated as ratios are diluted once Coq is included (2 above). With gap's proposed S4, Coq is
     20–80 s per machine × about 155,000 machines = 860–3,400 core-h, so Coq could dominate over the decider. Unrelated to the GPU question, but important for planning.
   - Speed of compute resources: the CPU numbers of bpf/mapping are host_c 2 threads (turbo, no other load). Running on the 64 threads of host_a+host_b, expect
     1.2–1.5x slower per thread (measured S3 host_c/host_b ratio 1.36). The wall time for B+ on everything with host_a+host_b is about 1.3–1.8 days (including Coq).
   - Rental overhead: of the 4 Vast 4090s in M2, 1 produced nothing and was destroyed (about 20% of the GPU rental cost), and there were resends due to disconnections.
     Doing a GPU pre-stage on Vast would add overhead (startup, transfer, failures) at least as large as the cost of the computation itself.
   - host_a GPU: after the M2 main scan, about 6 GB of halting search follows. A GPU pre-stage needs 2.8 GB at 20k slots; with a 2 GB cap it drops to about 14k slots,
     and sharing the GPU with other jobs could halve the speed or worse. The assumption that it runs "for free" on host_a is weak.
   - Transfer/IO: the design returning record time sequences from the GPU (mapping option 3) is 435 GB for everything. Option 2, finishing the enumeration on the GPU, returns 1 bit/machine, no problem.
     The CPU bpf needs no transfer at all (1 input line/machine, 1 output line/machine).
   - Development time: the CPU bpf is finished and validated (0 extra days). A GPU version is 3–5 person-days + re-validation. The most it can save is bpf's 114–155 core-h
     (2–3 h on host_a+host_b), which does not justify the development time.
   - cpuprof's --max-candidates proposal loses 1–3% of decided (6–18/563). After the split patch (exactly equivalent) its effect is also small, so
     the patch + bpf should be adopted first.

5. Corrected numbers (all 12.39M, S3)
   | Method | decider core-h | +Coq 451 | Notes |
   |---|---:|---:|---|
   | A current bouncer7 | 3,902 (host_b equivalent 4,363) | 4,353 | |
   | B split patch | 1,325 [1,070-1,680] | 1,776 | |
   | B+ bpf + patch | 114 + 848 ≈ 962 [810-1,180] | 1,413 | recommended |
   | GPU pre-stage (4090) + patch | 848 + 4090 about 2.7 h (+ rental overhead) | 1,299 | saves ≈ 114 core-h. Development 3–5 person-days |
   Conclusion: do not use the GPU. Run bpf (CPU) + the split-patch version of bouncer7 on host_a+host_b. Reconsider the GPU only when applying the 1e9 class
   to several million machines or more, and to heavy machines that bpf cannot drop (even for S4's 2.44M machines × 1e9, bpf is about 210 core-h; a 4090 about 5 h).
