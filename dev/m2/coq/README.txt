M2 COQ PIPELINE: BusyCoq certification of the M2 TC / CYCLER results (2026-11-30). NOT launched for the full run yet.

Method (same decider as M1 certify: busycoq verify/TC.v decide_TC_spec, TC72 = TC BB72, vm_cast_no_check)
- TC:  Lemma nh_i: ~halts (TM_from_str "...") c0.
       Proof. apply (decide_TC_spec _ [([T%N],O)]). vm_cast_no_check (eq_refl true). Time Qed.
       Print Assumptions nh_i.
- CYC: same with [([T%N], N.to_nat n0%N)]: decide_0 runs T upds, then BoundedConfig.find_cycle n0 steps (d = 0 test of TC.v).
       T = t0 + p + span + 1000 (real step >= t0+p, visited region final), n0 = p + 1. check_TC cannot prove a cycler
       (no new records after the cycle starts), find_cycle can.
- Budget rule for TC (tcplan.c): T = T_min = the first record event at which TC.v's check_TC succeeds, computed by an exact
  C emulation of TC_state (records count as iterations, check_TC_2 smallest-n search, steps' (ld1,rd1,ld2,rd2) counters,
  progress on the bounded c1, the final comparisons). Candidates are record events where the last 2|d| records are periodic
  with period |d|; T_min is then always <= T_m1 = t0 + 3p + span + 1000 (the M1 rule), which is the fallback (fallback.sh)
  when Coq rejects a T_min or tcplan finds none (status NF). Cost in Coq = T + 2p iterations (T upds + steps' p + progress p).
  On b000+b001 the rule cuts the total cost from 1.069e12 to 8.30e11 iterations (-22%); T_min - 2p is ~0.89 t0 (median):
  gpulin's t0 is a power-of-two/record snapshot, the true preperiod is usually a bit earlier.
  Minimality check: T_min - 803 was rejected by Coq for 1RB---_0RC0RD_... (test t1q).
- Files: many lemmas per .v (gen_coq.py): machines sorted by cost, a file closes at ~1800 s estimated (3e6 it/s) or 500
  lemmas; cost > 600 s estimated (~1.8e9 iterations) -> queue/long/, one machine per file, taken only when queue/ is empty.
  Each file ends with Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL. Per-lemma Print Assumptions too, so lemmas
  before an error stay checked. Allowed axioms: PrimInt63.* and Uint63.eqb_refl / eqb_correct only; worker.py also rejects a
  file whose body contains Admitted/admit/Axiom/Parameter/Hypothesis/Variable/Conjecture.
- Nothing compiled is kept: coqc -noglob, the run dir is emptied after each file (.vo/.vok/.vos/.aux deleted).
  Kept per file: results/<file>.tsv (TM kind T P n0 status qed_s file host), logs/<file>.log.gz (full coqc output with
  TIME/MAXRSS/EXIT), done/<file>.v.gz + .idx. On a coqc error at lemma k the rest is requeued as <file>_r1 (..._r2, ...),
  lemma k goes to fail/<file>.tsv; fallback.sh requeues fail rows with T_m1, rows already at T_m1 go to final_fail.tsv.

Scripts (this dir; copies in host_a:~/bb7coq/bin and host_b:~/bb7coq/bin, tcplan compiled there with gcc -O2)
  tcplan.c        budget planner (stdin: TM t0 p d L R; stdout: TM t0 p d span T_m1 T_min n p status sim_s)
  gen_coq.py      PLAN (kind TM T P n0) -> queue/*.v + .idx (atomic: .idx then .v)
  worker.py       one coqc at a time under systemd-run --scope MemoryMax=3G MemorySwapMax=0, timeout 2*est+600 s;
                  process name bb7coqw (pgrep -x bb7coqw); exits when the queue is empty or BASE/STOP exists
  prep_batch.sh   BASE BATCH CHUNK_TSV [NPAR] [LONG_S]: TC/CYCLER rows -> plan/ (tcplan in NPAR parts) -> queue
  start_workers.sh BASE N [MEM]; stat.sh BASE (one-line status); fallback.sh BASE; collect.sh (rsync results to host_c)
  feed.sh         incremental daemon for host_c (ssh/scp only): every 10 min takes newly verified batches
                  (host_a bb7m2/out/verify/bNNN.DONE), extracts TC/CYCLER rows, sends each batch to the host with less
                  queued work, runs prep_batch.sh, restarts workers. Start (not done yet):
                  setsid nohup tools_bb7/m2/coq/feed.sh > /dev/null 2>&1 < /dev/null &   stop: touch tools_bb7/m2/coq/feed.STOP
                  The rerun chunk path (out/rerun/w/chunks/) must be checked when the M2 OUT rerun starts.
BASE dirs: host_a $SCRATCH/bb7m2/coq (in/ plan/ queue/ run/ results/ logs/ fail/ done/ wlog/),
           host_b ~/bb7coq/base (same layout). busycoq: ~/busycoq/verify on both (TC, BB72, Individual72, TC72 .vo; host_b
           built 2026-11-30 from identical sources, md5 checked).

Validation on b000 + b001: see VALIDATION section below.

VALIDATION (b000 + b001, 2026-11-30 14:40-18:20 JST, 16 workers on host_a + 16 on host_b, b000 planned on host_a, b001 on host_b,
24 b000 files moved to host_b mid-run to balance)
- Input 3678 = 3674 TC + 4 CYCLER (in/b000.tsv, in/b001.tsv = TC/CYCLER rows of chunk_000000/1).
- tcplan: 3674/3674 OK (n = |d| and p = gpulin p for all), 0 NF, 0 HALT; 2128 CPU-s for both batches (~0.3% of the Coq time).
  validation_b000_b001.tcplan has the plan rows.
- Coq: 3678/3678 PROVEN, 0 FAIL / TIMEOUT / BADAX, every machine exactly once (sorted TM lists identical to the input).
  176 files (incl. 47 long files), all EXIT 0; 3854 Print Assumptions blocks (3678 lemmas + 176 ALL), every assumption in
  {PrimInt63.*, Uint63.eqb_refl, Uint63.eqb_correct}. Max RSS 1.13 GB (cheap files ~1.0 GB with 300 lemmas; MemoryMax 3G).
  The 4 cyclers (p = 2) were proven by find_cycle (5.8 s / 22.8 s). Longest lemma 941 s (T = 1.11e9, p = 3.7e8).
- Cost: 8.30e11 iterations in 85.7 core-h = 42.9 machines per core-hour (mixed); host_b (Ryzen 9950X) 3.35e6 it/s per worker,
  host_a (Ryzen 5950X, SMT shared with the M2 verifier/gpulin host) 2.08e6 it/s per worker. Per-lemma overhead ~0.35-0.45 s
  (elaboration + Print Assumptions + amortized 1 s start-up), negligible except for the cheapest files.
- M2 was not disturbed: GPU 100%, gpu_s b002/b003/b004 = 3337/3399/2882 s (b001 3280); the CPU verify step took ~205 s
  instead of ~124 s per batch while the 16 Coq workers ran.
Projection (full list): 127 batches x ~4.15e11 iterations = ~5.3e13 iterations; at 16 x 3.35e6 + 16 x 2.08e6 = 8.7e7 it/s
  -> ~168 h wall, ~5,400 core-h (about 2,700 on each host; same as 232k machines / 42.9 machines per core-h). Coq needs ~1.33 h per batch vs ~0.92 h for M2, so Coq is the bottleneck:
  started 2026-11-30 evening -> ~2026-12-07 afternoon JST, plus the OUT-rerun TCs (unknown share, larger spans).

REVIEW (2026-11-30, independent; tests in ../coq_review/)
- Deps: TC.v, BB62.v, Individual62.v, Individual.v, TM.v, ... on host_a/host_b ~/busycoq/verify are byte-identical to upstream
  origin/BB6 (594 files compared). BB72/Individual72 differ from BB62/Individual62 only by state G (hv7, all_qs, notations,
  Q_from_char, 7th group in TM_from_str / TM_to_str). RT.v: TM_to_str (TM_from_str s) = s proven (vm) for all 3678 b000/b001
  TMs on both hosts, i.e. each lemma statement is about exactly the M2 machine.
- All 176 done/*.v.gz are byte-identical to gen_coq.render(.idx); every lemma TM is an M2 TC/CYCLER row (kind matches).
- Fixes (deployed to host_a/host_b ~/bb7coq/bin): worker.py now (1) requires the claimed .v == gen_coq.render(.idx), else all
  rows -> fail/ as BADSRC and the files -> BASE/bad/ (before: a .v proving another TM was credited to the .idx TM; the worker
  also died with SystemExit on a forbidden token and stranded the file); (2) requires per-lemma axioms == exactly the 9
  expected primitives (a truncated Print Assumptions list was accepted); (3) counts only 'Finished transaction ...
  (successful)'. gen_coq.render rejects TMs that are not exactly 7 groups. New audit.py M2ROWS DIR...: end-to-end check
  (sources vs render, results TM in M2 set, every M2 TC/CYCLER machine PROVEN); b000+b001: 3678/3678, 0 problems.
  Run it at the end on both BASEs (results/ done/ logs/) before claiming anything.

LAUNCH (2026-11-30 18:00 JST; operation in RUN.md)
- feed.sh replaced by coqfeed.sh (host_c coordinator, hands a verified M2 label to a host only when its pending work < 3 h,
  merges progress, final audit -> COQ_ALL_DONE / COQ_FAILED) + hostd.sh (per-host supervisor: background prep with
  tcplan threads = 16 - workers, 15 workers kept alive with stranded-file recovery, fallback.sh, progress_host.py,
  FINISH -> HOST_DONE). coqstatus.sh = one-line status.
- worker.py: a run without the /usr/bin/time 'TIME' line (systemd-run / user manager failure) is an infrastructure error:
  the file goes back to the queue unchanged (infra.log), never FAIL; fail files are written atomically.
- fallback.sh: one requeue per fail file, named <failfile>_FB<time>, so every file name keeps its batch label;
  final_fail.tsv rows get the file name as 7th column. prep_batch.sh: resumable (.plan, queue, then .queued marker).
- Test (host_b, 6 machines + 1 lemma with T_min-1000): FAIL -> fallback T_m1 -> PROVEN, HOST_DONE, progress OK.
