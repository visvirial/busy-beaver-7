M3 bouncer: batching the Coq verification + precomputed transition table for the R direction + production plan (2026-12-01)

Summary
  - New checker BouncersVMT72 (lib/BouncersVMT72.v): precomputes the machine and its mirror image into a 14-entry table before evaluation.
    Zero axioms (Print Assumptions verify_bouncer_t72_correct = "Closed under the global context").
    Qed time is -26% in the R direction and -6% in the L direction. R/L (per step) went down from 1.31 to 1.00.
  - Batching (N lemmas per file, Print Assumptions once at the end of the file): 4.56 core-s/machine at N=30.
    31% less than 6.60 core-s/machine with one machine per file, and 40% less than coq_vm's 7.65 core-s/machine (vm, one machine per file, host_b).
  - 563/563 machines reached Qed in all settings (7 variants). 0 failures, 0 axioms. check (match with independently regenerated text + statement shape + axioms) also gives 0 errors.
  - Recommended settings: checker=t72, N=30, pa=all, 6-32 parallel, MemoryMax=3G/job (peak RSS 0.72 GB).
  - Coq for production (~356k machines at S3) is ~450 core-h. Together with the decider (~3,900 core-h) that is ~4,350 core-h.
    With host_a 32t + host_b 32t, ideally 2.8 days; allowing for HT efficiency, 3.5-4 days. Starting 12/03, expected to finish 12/06-07.

Directories
  lib/                  copy of coq_vm/lib (BouncersVM*.v, Bouncers.v and others are identical by cmp) + new BouncersVMT72.v.
                        build: cd lib && systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0 make -j4
                        (on host_b: make COQC=$HOME/.opam/default/bin/coqc. Both are Rocq 8.20.1)
  gen/bbatch.py         generation (gen) / execution and failure isolation (run) / independent consistency check (check).
  gen/analyze.py        aggregates results/host_b_exp/<checker>_n<N>_<pa>/ (writes results/host_b_exp_summary.md).
  gen/run_host_b_exp.sh, gen/run_extra.sh   measurement scripts run on host_b (run in ~/m3cb; ~/m3cb has been deleted).
  proofs/S3_t72_n30_all/ batch files for the 563 S3 machines generated with the recommended settings (19 files + index.tsv).
  results/host_b_exp/     raw logs of the host_b measurements (.log/.time of each coqc, files.tsv, lemmas.tsv, check.txt, total_wall.txt).
                        The .v files are omitted (gen regenerates identical ones).
  results/host_b_exp_summary.md  summary tables.
  tests/                failure-handling tests on host_c (3 below).

1. Speeding up the R direction (BouncersVMT72.v)
  Before (BouncersVM): the R direction evaluated flip tm (a closure) at every step. In addition, in the shift-rule substeps
    the L direction evaluated flip tm and the R direction flip (flip tm).
  New approach: build t := tab72 tm (L) / tab72 (flip tm) (R) and ftm := tab72 (flip t) only once at the start.
    tab72 evaluates the values first with 14 lets, giving a table that is then looked up with a single match.
    verify_bouncer_t t ftm performs steps by table lookup (sstep_t / step_t).
  Soundness (no new axioms, and no functional extensionality):
    tm_eq tm1 tm2 := forall qs, tm1 qs = tm2 qs
    iter_pos_ext / iter_N_ext / substep_ext / try_shift_rule_o_ext: pointwise-equal functions give equal iteration results.
    step_t_eq: tm_eq ftm (flip tm) -> step_t tm ftm = step_o tm. verify_bouncer_t_eq: verify_bouncer_t = verify_bouncer_lv.
    step_ext / multistep_ext / halts_ext: if the transition functions are pointwise equal, halting carries over (by induction).
    tab72_spec: tm_eq (tab72 tm) tm (the 14 cases are shown by reflexivity).
    Main theorem verify_bouncer_t72_correct : verify_bouncer_t72 tm d n0 n1 split shifts = true -> ~ halts tm c0
      (the last step for the R direction is the axiom-free flip_halts, as in BouncersVM).
  Measurement (host_b, same N=30 batch layout, per-lemma Qed; compared machine by machine on the 382 machines with Qed > 0.5 s):
    | dir | n   | Σvm s | Σt72 s | ratio t72/vm | per-machine ratio p50 | p10   | p90   |
    |-----|----:|------:|-------:|----------:|---------------:|------:|------:|
    | L   | 215 | 1220  | 1146   | 0.939     | 0.940          | 0.837 | 1.099 |
    | R   | 167 | 1268  | 933    | 0.736     | 0.732          | 0.610 | 0.853 |
    | all | 382 | 2488  | 2079   | 0.836     | 0.856          | 0.653 | 1.049 |
    Qed per step (Qed / (n0 + n1 + Σshift n), p50, μs/step):
    | checker | L      | R      | R/L   |
    |---------|-------:|-------:|------:|
    | vm      | 0.2241 | 0.2946 | 1.314 |
    | t72     | 0.2120 | 0.2126 | 1.003 |
    Mean Qed per direction over all 563 machines (s/machine): vm N=30 is L 3.82 / R 5.36. t72 N=30 is L 3.59 / R 3.94 (pa=each),
    L 3.96 / R 4.29 (pa=all; run at a different time, so differences in host_b's load are included).

2. Batching measurements (host_b, 6 parallel, each job systemd-run --user --scope -p MemoryMax=3G -p MemorySwapMax=0)
  Input: measure/results/S3_decided.certs (563 machines). host_b was at load 28-36/32 from other jobs (15 bb7coq daemon processes).
  core-s/machine = Σ(wall per file) / 563. overhead = (Σwall - ΣQed) / 563
  (time other than Qed: library loading, elaboration of Definitions, Print Assumptions, etc.).
  | setting           | files | total wall | core-s/machine | Qed/machine | overhead/machine | file wall max | peak RSS max | OK/FAILED | check |
  |-------------------|------:|----------:|----------:|-------:|------------:|--------------:|-------------:|-----------|-------|
  | t72 N=1   pa=each | 563   | 626 s     | 6.60      | 4.11   | 2.49        | 29 s          | 490 MB       | 563/0     | OK    |
  | t72 N=10  pa=each | 57    | 508 s     | 5.16      | 4.06   | 1.10        | 87 s          | 646 MB       | 563/0     | OK    |
  | t72 N=30  pa=each | 19    | 488 s     | 4.65      | 3.74   | 0.91        | 179 s         | 757 MB       | 563/0     | OK    |
  | t72 N=30  pa=all  | 19    | 480 s     | 4.56      | 4.10   | 0.46        | 180 s         | 721 MB       | 563/0     | OK    |
  | t72 N=100 pa=each | 6     | 537 s     | 5.07      | 4.11   | 0.96        | 537 s         | 1070 MB      | 563/0     | OK    |
  | t72 N=100 pa=all  | 6     | 484 s     | 4.57      | 4.13   | 0.44        | 484 s         | 962 MB       | 563/0     | OK    |
  | vm  N=30  pa=each | 19    | 563 s     | 5.40      | 4.47   | 0.93        | 212 s         | 815 MB       | 563/0     | OK    |
  (For reference) coq_vm's host_b measurement (vm, N=1, Print Assumptions separate): 7.65 core-s/machine, Qed 4.83.
  How to read it:
    - With one machine per file the overhead is 2.5 s/machine. It drops to 1.1 at N=10 and 0.9 at N=30, and hardly drops beyond N=30.
    - Issuing Print Assumptions per lemma costs ~0.5 s/machine. With pa=all (a single Print Assumptions at the end of the file on
      ALL := (lemma1, ..., lemmaN)) the overhead is 0.45 s/machine. The assumptions of the tuple are the union of those of each lemma,
      so "Closed" means every lemma is axiom-free.
    - Qed/machine fluctuates within 3.7-4.5 s/machine. This is due to host_b's load varying over time (3.74-4.13 s over the 6 t72 runs, about ±5%).
    - RSS grows with N (0.49 → 0.72 → 1.0 GB). With N=100 one file takes 8-9 minutes of wall time, and isolating a
      failure is also expensive. So N=30 is recommended.
  Qed/machine distribution (t72 N=1): p50 1.54 s, p90 11.6, p99 21.2, max 26.7 s.

3. Failure handling (bbatch.py run)
  - A file counts as OK if: rc=0, "Finished transaction" (Time Qed) appears as many times as there are lemmas, "Closed under the global context" appears
    (number of lemmas) times for pa=each or once for pa=all, and "Axioms:" appears 0 times.
  - On failure:
      (a) If the Coq error has a line number: identify the lemma from the line ranges in index.tsv, mark it FAILED, regenerate <name>_r<k>.v
          from the rest and recompile (repeated if the same file has several failures).
      (b) If there is no line number (timeout=124, OOM kill=137, etc.): split in two (<name>_a / <name>_b) repeatedly down to single lemmas.
      (c) Infrastructure failures such as rc=125/126/127: stop with an exception (not treated as a proof failure).
  - Tests on host_c (tests/):
      neg8: flipped dir on 2 of 8 machines → 1st run identifies the first one from the line number → _r0 finds the second → _r0_r1 the remaining 6 are OK.
            FAILED 2 / OK 6 in lemmas.tsv, as expected.
      to4: ran 4 machines (one takes ~3.4 s) with --timeout 2 → timeout → _a OK / _b timeout → _b_a, _b_b OK on their own.
            Confirms the split-in-two path (the machine is valid; it only failed because of the timeout).
  - --resume: skips top-level files that have lines for all their lemmas in lemmas.tsv (for resuming after an interruption).
    Caution: rerunning a file that was killed midway can produce the OK line for the same machine twice. In that case check
    reports "BAD duplicate"; clean up lemmas.tsv per file and run check again.
  - check: for each OK file, regenerates the text from the certs and compares byte by byte. Checks that each lemma is
    Lemma nh_<tm> : ~halts (TM_from_str "<the tm of that cert>") c0., that each tm appears in only one file,
    the number of Closed in the log, that there is no Axioms:, and that nothing is unprocessed (MISSING).

4. Commands (recommended settings)
  # library (once per host)
  cd lib && systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0 make -j4 [COQC=$HOME/.opam/default/bin/coqc]
  # generate
  python3 gen/bbatch.py gen CERTS OUT/v --n 30 --checker t72 --pa all --prefix s000_
  # run (J parallel. Each coqc is started in a MemoryMax=3G scope. The python process itself is light)
  python3 gen/bbatch.py run OUT/v OUT/r --jobs J --mem 3G --timeout 3600 --coqc <coqc> --lib <lib> [--resume]
  # verify
  python3 gen/bbatch.py check OUT/v OUT/r CERTS     # last line "files OK ..; lemmas OK ..; FAILED ..; missing 0; errors 0"
  # aggregate
  python3 gen/analyze.py results/host_b_exp ../measure/results/S3_decided.certs

5. Production plan
  5.1 Number of machines
    Applying the S3 (time 1e8, space 262144, record 512MB) decision rate 2.88% [2.65, 3.12] to the 12,389,845 residual machines after M2 gives
      356,438 machines [328,547 - 386,620] (measure/results/summary_raw.txt).
    The additional gain from the gap track (bouncer/gap, work in progress, no numbers yet) is unknown. In EMPIRICAL ~19% of the residual (~2.35M) showed
    bouncer-like behavior, so +2M machines is taken as a rough upper bound.
  5.2 Cost (based on host_b measurements, under load)
    | item                                   | unit cost             | machines      | core-h              |
    |----------------------------------------|------------------|---------------|---------------------|
    | decider bouncer7 S3 (whole residual)   | 1.134 s/machine       | 12.39M        | 3,902               |
    | Coq (t72, N=30, pa=all)                | 4.56 core-s/machine   | 356k [329-387k] | 451 [416-490]     |
    | Coq (reference: coq_vm style N=1)      | 7.65 core-s/machine   | 356k          | 757                 |
    | Coq gap gain +0.5M / +1M / +2M machines | ≥4.56 core-s/machine  | -             | ≥630 / ≥1,270 / ≥2,530 |
    | total (S3 only)                        |                  |               | ~4,350              |
    The gap machines should lean toward larger n0, so the unit cost is expected to be above 4.56 s.
    Cost model (t72): Qed ≈ 0.21 μs × (n0 + n1 + Σshift n) + overhead 0.45 s/machine.
    The decider's unit cost is from host_c/host_b measurements (measure README). At S3, 96% (18,713/19,570) run until OutOfTime at 1e8 steps, so the unit cost is essentially set by the time limit.
    A first pass cut off at 1e7 is not added, since it would lose the S2→S3 gain (264 of 563 machines).
  5.3 wall-clock on host_a (32t) + host_b (32t) (after M2's Coq run finishes around 12/03)
    - The decider and Coq run as a pipeline. Run the decider per shard (e.g. residual split into 200, ~62k machines/shard),
      and process the resulting certs per shard with bbatch. Coq is ~10% of the total, so with about 28 threads for the decider and 4 for Coq
      the rate is limited by the decider.
    - Ideal: 4,350 core-h / 64 = 68 h = 2.8 days. The 32t include HT, so assuming 0.7-0.8 efficiency per thread, 3.5-4 days.
      Start 12/03 → expected to finish 12/06-12/07. Coq alone would be 451/64 = 7 h (~9 h including HT).
    - Memory: the decider's record is at most 512 MB, Coq 0.72 GB/process. ~25-30 GB per host at 32 parallel.
      Check host_a's free memory before starting. MemoryMax: decider 2G, Coq 3G/job.
    - host_c is not used (or only for aggregation and check, with at most 2 threads).
    - Procedure:
        1) Split the residual list: split -n l/200 -d -a 3 residual.txt shard_
        2) Run bouncer7 S3 on each shard (same arguments as measure/run_settings.sh + --certs).
        3) python3 gen/bbatch.py gen shard_XXX.certs work/XXX/v --n 30 --checker t72 --pa all --prefix sXXX_
           python3 gen/bbatch.py run work/XXX/v work/XXX/r --jobs 4 --mem 3G --timeout 3600 --resume
           python3 gen/bbatch.py check work/XXX/v work/XXX/r shard_XXX.certs
        4) Collect v/ (.v), r/files.tsv, lemmas.tsv, check.txt and logs of OK shards to host_c.
           For FAILED machines, recheck the decider's certificate with certsim and investigate (no soundness risk; only a yield issue).
        5) Monitoring: every 10 minutes check the number of finished shards, the FAILED count in lemmas.tsv, and "infrastructure failure".
  5.4 Alternative: renting a CPU host (written only as an option; not renting)
    - Example: one 192-vCPU-class machine (EPYC). 4,350 core-h / 192 ≈ 23 h (vCPU = HT thread; ~28 h at 0.8 efficiency).
      Memory needed is ≤ ~200 GB (≤1 GB per process). Data is the residual list and certs, a few hundred MB.
    - If the gap gain is +2M machines, Coq grows by ≥ +2,500 core-h, adding ~2 days on our own machines alone.
      Renting is worth considering in that case.
    - Policy: return it right after finishing.

6. Caveats
  - The Qed unit costs were measured under host_b's load (bb7coq daemon), so an idle host_a may be 10-30% faster.
  - All 563 S3 certificates reached Qed, but the full production run will produce extreme certs (n0 ~1e8, Σshift n ~2e7).
    The per-lemma maximum is expected to be ~30 s (~25 s by the cost model). --timeout 3600 per file leaves plenty of margin.
  - The batch files depend on "From BusyCoq Require Import Individual72 BouncersVMT72.". The lib build must
    go as far as BouncersVMT72.vo (the Makefile's all target builds it).
  - coq_lazy/ and DECISION.md (a separate workflow) were neither referenced nor changed (DECISION.md did not exist at this point).

Review (2026-12-01, independent review; no files other than this one were changed)
  Verdict: OK (no soundness issues). However, the wording of the following 4 reported numbers needs fixing (R1-R4). Little impact on the production setup.
  What was done
    - Copied lib's .v files to scratch and built from scratch on host_c (make -j2, MemoryMax=6G, 12 s, no errors).
      All .v other than BouncersVMT72.v were identical (cmp) to coq_vm/lib.
      Print Assumptions verify_bouncer_t72_correct = "Closed under the global context".
      The statement was forall tm d n0 n1 split shifts, verify_bouncer_t72 ... = true -> ~ halts tm c0.
      c0 = (q0, tape0), halts is busycoq's standard definition, TM_from_str is the 7-state parser.
    - Read BouncersVMT72.v. Checked tab72_spec (14 cases by reflexivity), step_t_eq, verify_bouncer_t_eq.
      halts_ext is proved by induction and does not use funext. The R direction goes through flip_halts. No gaps found.
    - The 19 files + index.tsv regenerated from the S3 certs with bbatch gen were byte-identical to proofs/S3_t72_n30_all/.
    - Checked all 563 lemmas with an independent script. Items checked:
        * the statement is ~halts (TM_from_str "<tm from index>") c0.
        * the tm is in empirical/residual.txt (563/563) and has 7 states
        * the proof uses its own sp_/sh_
        * the ALL tuple contains exactly all lemmas of its file
        * no Admitted/Axiom/Parameter etc.
        * the number of Qed equals the number of lemmas
      All OK. The top-level sentences in the files were only Definition/Lemma/Proof/Time Qed/Print/Require/From.
    - Recompiled b00000, b00008, b00017 (the largest) on host_c (rebuilt lib, 2 parallel, MemoryMax=3G).
      All 3 files: rc=0, Qed 30/30, Closed 1, Axioms 0, Error 0.
      | file   | host_c wall | host_c ΣQed | host_b wall | host_b ΣQed | RSS (host_c) |
      |--------|---------:|---------:|----------:|----------:|----------:|
      | b00000 | 58.1 s   | 54.9 s   | 90.0 s    | 82.2 s    | 540 MB    |
      | b00008 | 57.3 s   | 52.3 s   | 95.8 s    | 81.6 s    | 601 MB    |
      | b00017 | 115.3 s  | 109.1 s  | 179.6 s   | 163.3 s   | 650 MB    |
      Qed on host_c (load ~8/32) was 0.64-0.67x of host_b (load ~30/32).
    - Recomputed every row of table 2 (core-s/machine, Qed/machine, overhead, max wall, peak RSS) from results/host_b_exp/*/r/files.tsv; they matched.
      Recomputing the S3 CI with Wilson gives [2.652, 3.120]% → [328,547, 386,620] machines, matching.
      12,662,080 × 19,570/20,000 = 12,389,845 also matches. The core-h products (451 / 757 / 3,902 / 630 / 1,270 / 2,530) are also correct.
    - ~/m3cb on host_b did not exist (confirmed deleted). The 15 coqc processes on host_b belong to bb7coq and were not touched.
  Points that need fixing
    R1 (overstatement: the size of t72's speedup)
      The vm vs t72 comparison (L -6% / R -26% / overall 0.836) compared vm_n30_each only with t72_n30_each (Qed/machine 3.74),
      the least loaded of the 4 t72 measurements.
      Comparing the other t72 runs with vm_n30_each in the same way (Σ ratio, machines with Qed>0.5 s) gives:
        t72_n30_all:  L 1.035 / R 0.802
        t72_n1_each:  L 1.028 / R 0.792
        t72_n100_all: L 1.051 / R 0.800
      So what can be said robustly is only "the R direction became 20-26% faster relative to L, and R/L per step became ~1.0".
      The L direction shows no difference within ±5% (the range of load noise). The overall improvement is about 0.84-0.92.
      "40% less than the previous 7.65 core-s" is a comparison with a coq_vm measurement taken at a different time. Within the same experiment the breakdown is:
        batching (t72 N=1 → N=30): 6.60 → 4.65
        pa=all: a further -0.45 s/machine
        vm → t72 (N=30): 5.40 → 4.65 (mixed with load differences)
      The main effect is batching.
    R2 (cost model coefficient)
      The 0.21 in "Qed ≈ 0.21 μs × (n0+n1+Σshift n)" is the median of the per-machine ratio over machines with Qed>0.5 s.
      Taking the Σ ratio (ΣQed/Σsteps) over all 563 machines gives 0.245 μs/step (consistent with mean steps 16.75M → 4.1 s/machine).
      Using 0.21 underestimates the mean Qed by ~15%. The core-h estimate uses the measured 4.56 directly, so it is not affected.
      Use 0.245 for extrapolation (e.g. to the gap machines).
    R3 (the CI ignores the spread of the per-machine cost)
      [416-490] core-h only reflects the CI of the number of machines. Qed/machine has a heavy tail (sd 5.1 s, p99 21 s).
      The bootstrap 95% interval of the mean Qed was [3.68, 4.55] s/machine (±11%).
      Including both, Coq is ~380-540 core-h (point estimate 451). Little effect on the total.
    R4 (gap's "rough upper bound +2M" is not an upper bound)
      The 19% is empirical's B1+B2 (3,729/19,570). Of those, 375 machines were decided by S3, so
      the undecided B1+B2 alone are 3,354/19,570 = 17.1% (~2.12M machines). Moreover S3 also decided 188 machines in C2a/C2b/D/G, so
      classes other than B also contain bouncers.
      "+2M" should be written not as an upper bound but as "the remaining B1+B2 ≈ 2.1M + α".
      2.12M × 4.56 core-s ≈ 2,690 core-h (more with the R2 coefficient).
  Notes (fixes not required)
    - host_b's core-s values include HT contention at load ~30/32. Section 5.3 additionally multiplies by an HT efficiency of 0.7-0.8,
      so the Coq part is doubly pessimistic. The measurement on host_c gave 0.65x Qed.
      The decider's 1.134 s/machine is also a mix of host_c (0.93) and host_b (1.27), so it is likewise somewhat pessimistic.
      The completion date 12/06-07 is reasonable as a safe-side estimate.
    - host_a is assumed to be "32t, free from 12/03". Check its availability and memory before production (as planned).
    - --resume duplicates: if killed midway, rerunning the top-level file duplicates the OK lines of the previous _a/_r child files.
      check reports errors, so there is no soundness issue, but manual cleanup across 200 production shards invites mistakes.
      Recommended: on resume, automatically discard the matching lines (name, name_*) in lemmas.tsv and files.tsv for unfinished
      top-level files.
    - index.tsv's #certs is an absolute path, so when moving to another host to run, the certs must be placed at the same path.
    - The timeout path in tests/to4 is a case "cut off at 2 s while loading", not the timeout path in the middle of Qed itself
      (it is the same branch in the code, so this is not a problem).
    - The "re-diagnosis of 10 gap-analysis machines" in the request was left out of scope since this directory has no gap numbers yet
      (bouncer/gap is being worked on by a separate workflow; it was neither referenced nor changed this time).

Fixes for production (evening of 2026-12-01, M3 production preparation)
  - C1: added lib/BouncersT72I.v (also added to SRC in the Makefile and to deps.mk).
      halts_IV : halts on the Individual72 side → halts on the BouncersVM72 side (induction on step/multistep).
      verify_bouncer_t72i_correct : verify_bouncer_t72 ... = true -> ~ TI.halts tm TI.c0  (TI = Individual72's TM instance).
      Print Assumptions gives Closed under the global context (checked on host_c and host_b).
    bbatch's checker "t72i" (the gen default) uses the header
      From BusyCoq Require Import BouncersT72I.
      From BusyCoq Require Import Individual72.
    Individual72 is imported last, so halts/c0 in the statement `~halts (TM_from_str "...") c0` are Individual72's
    (written the same way as the TC72 proof files in the public repository). The proof only goes through if its type matches the conclusion (TI.halts) of verify_bouncer_t72i_correct.
  - bbatch run --resume: deletes the lemmas.tsv / files.tsv lines of unfinished top-level files (and their _a/_b/_r<k> child files) before
    rerunning (no duplicate lines). Test: run/tests_bbatch/ (create an interrupted state and resume → check errors 0).
  - index.tsv's #certs is a path relative to OUTDIR (old indexes with absolute paths can still be read).
  - bbatch run --noscope: runs coqc in the caller's cgroup (in production the whole job is put in a MemoryMax scope).
  - C5: bbatch check --input SHARD checks that the TM string of each lemma that is OK in Coq matches a line of the shard input byte for byte
    (mismatches are errors). --decided FILE writes the list of proven TMs. FAILED lemmas are not errors but their count is reported (the runner's G3 requires 0).
  - The original bbatch.py is kept as gen/bbatch.py.orig_20261201.
