M3 bouncer gap investigation (2026-12-01)
====================================
Question: in the empirical survey, about 19% of the residual (B1+B2 = 3,729/19,570) looked like bouncers. But bouncer7 (S3 = 1e8 steps)
decided only 2.88% (563 machines). Where does this gap come from, and what would narrow it?

Conclusions (summary first)
---------------
1. **Most of the gap comes from the empirical survey counting things that are not bouncers as bouncers.**
   - In a stratified sample of 180 B1/B2 machines left undecided by S3, 179 (99.4% [96.9, 99.9]) were bells (sequences of bouncer phases).
     A new quadratic phase starts again after 1e8.
   - Phase start times grow geometrically (e.g. ratio ≈ 2.2). Within one phase the record times are quadratic and the tape shape is kept.
     The empirical QUAD test looks only at the last ~48 records, and the shape test does not look at whether repeater exponents
     grow or shrink. So it classified every bell that was inside a phase as a bouncer.
   - beaver/busycoq `verify_bouncer` only handles the shape "in one cycle, the count of every repeater only grows". Bells are out of scope in principle.
   - Running longer does not decide bells (confirmed with the L run, §4).
2. **The real bouncers that remain are mainly large-period bouncers in C2a/C2b (estimated to exist in the D classes too).**
   - Their record period is long, 1,000-7,000 cells, so the empirical QUAD test (P ≤ 512) does not catch them.
   - Within 1e8 steps only 2-3 periods are visible, so S3 does not have enough time.
   - These are decided by raising the time limit (§4).
3. Small tweaks to the bouncer7 search (`--triples both --split both` = last triple and DP split) gave 0/280, at 13x the CPU.
4. Recommended order (§6):
   (1) Add S4. Settings 1e9 / 1M / 2GB + `--max-candidates 100`, applied only to S3 UNDECIDED machines with records ≥ 5000 and
       candidates ≤ 200 (about 2.44M).
       Gain ≈ 155k [55k-471k] (+1.25% of the total); search cost about 3-5k core-h. The new certificates are heavier for Coq vm (expected 20-80 s per machine).
   (2) Make a bell decider a research topic for M4. Target about 2.1M machines, about 17% of the residual.
   (3) Do not do: 1e9 on everything without a candidate cap (about 300k core-h), or the split/triple change (0 gained).

1. S3 UNDECIDED reasons (Table 1, tab1.py → tab1_out.txt)
-------------------------------------------------------
- The S3 reason column is OutOfTime 18,713 / RecordMemory 294 / OutOfSpace 0.
- bouncer7 (built the same way as beaver) "runs to the time limit collecting all records, and only then tries candidates". So every machine
  ends with OutOfTime, and the reason column tells nothing.
- So the failure stage was split using the candidates column (number of quadratic progressions found) and the split_ok column:
  noprog = 0 progressions / splitfail = progressions exist but the tapes at 3 time points cannot be split into Repeat/Symbol /
  cyclefail = split succeeded but the symbol cycle does not close.

| class | n | DECIDED | OT:splitfail | OT:noprog | OT:cyclefail | RM:* |
|---|---:|---:|---:|---:|---:|---:|
| B1 | 3100 | 210 | 2820 | 0 | 5 | 65 |
| B2 | 629 | 165 | 432 | 17 | 1 | 14 |
| C2a | 1290 | 52 | 1002 | 220 | 7 | 9 |
| C2b | 1912 | 33 | 1132 | 729 | 10 | 8 |
| C1 | 2966 | 3 | 2620 | 327 | 0 | 16 |
| D1 | 446 | 39 | 131 | 266 | 1 | 9 |
| D2 | 471 | 46 | 117 | 303 | 1 | 4 |
| E1/E2 | 2039 | 0 | 49 | 1984 | 5 | 1 |
| F1/F2 | 6338 | 0 | 27 | 6191 | 120 | 0 |

- Almost all B1/B2 failures are splitfail: there are progressions, but the tapes at 3 time points cannot be connected by "repeater insertions only".
- The empirical definitions (empirical/behav.c, analyze.py) are:
  - B1 = on some side, the record times have a constant second difference with stride P (≤ 512) over the last window (max(4P,24)+2P records) (QUAD),
    and the skeletons of the tapes at 4 time points, after collapsing w^k (|w| ≤ 64, k ≥ 4), agree.
  - B2 = QUAD but the skeletons do not agree.
  - C2a/C2b = sqrt growth with a regular tape, but record times are not QUAD (for P ≤ 512).
  - These definitions only check that "the current phase is bouncer-like". They do not check whether the phase switches, or whether
    repeater counts decrease.

By side combination (Table 2, tab2.py → tab2_out.txt. The QUAD side is the side with the largest full-sweep rate)

| other side of B1+B2 | n | S3 DECIDED | rate |
|---|---:|---:|---:|
| QUAD / sqrt / mid / linear (= stratum Bboth) | 709 | 285 | 40.2% |
| frozen (= stratum Bfroz) | 934 | 85 | 9.1% |
| log / subsqrt (= stratum Bhyb) | 2086 | 5 | 0.2% |

- Machines whose other side grows like log (Bhyb) are almost never decided. This is the type where the other side grows by 1 cell only at
  bell phase boundaries; since phases are geometric, the other side grows like log.
- Machines whose other side is frozen (Bfroz) are mostly bells that hit a fixed wall at phase boundaries.

2. Stratified sample (mksample.py → sample.tsv, strata.tsv; seed 20261201)
-------------------------------------------------------------------
- 5 strata taken from S3 UNDECIDED: Bboth 60 / Bfroz 60 / Bhyb 60 / C2a 50 / C2b 50 = 280 machines.
- Stratum populations (S3 UNDECIDED, out of the 19,570 residual): Bboth 424 / Bfroz 849 / Bhyb 2081 / C2a 1238 / C2b 1879.
- Extrapolation to the whole (12,389,845 machines) is "stratum population / 19,570 × 12.39M × in-stratum rate", with Wilson 95% CIs.

3. Diagnosing the failure modes (tools/gdiag.c, tools/gana.py; output diag/)
--------------------------------------------------------------
gdiag is a simple simulator that shares no code with beaver/bouncer7.
- A maximal interval of the target side's record sequence where the stride-P second difference d2 is constant and the states agree is called a quadratic phase.
- It outputs the start time (final_start) and length (in periods) of the last phase.
- From the minimal edit (GNU diff --minimal) between the tapes at the last 3 progression time points, it counts insertions and deletions.
- P is chosen as follows. B strata: the P of the empirical QUAD side. C2 strata: the smallest P (≤ 4096) for which d2 is constant over at least 3 periods at the end
  (binary gdiag4k; the old gdiag used ≤ 256 and at least 4 periods).

Control group: 40 B1/B2 machines DECIDED by S3 (diag/gana_ctl_1e9.tsv).
- At 1e9 steps, for 39/40 the first phase started within 5% (most within 0.1%) and lasted to the end. Deletions were 0.
- The 1 exception was a wrong choice of side.
- So this detector classifies real bouncers as "stable" at a rate of 97.5% [87, 99.6].

Results for the 180 B-stratum machines (diag/gana.tsv = 1e8, diag/gana_1e9.tsv = 1e9)

| stratum | n | new phase after 1e8 (bell) | stable since before 1e7 | stable since 1e7-1e8 |
|---|---:|---:|---:|---:|
| Bboth | 60 | 59 | 0 | 1 |
| Bfroz | 60 | 60 | 0 | 0 |
| Bhyb | 60 | 60 | 0 | 0 |

- Quantiles of (start time of the last phase at 1e9) / 1e9: p10 = 0.30, p50 = 0.71, p90 = 1.0.
  So phases grow in proportion to the total time (exponential bells).
- Machines with deletions between the last 3 progressions at 1e8 (the marker moves): Bboth 30/60, Bfroz 37/60, Bhyb 30/60.
  The rest only insert within a phase, and the shape breaks at phase boundaries.
- The 1 stable exception (1RB0LF_0RC0RG_1RD0RD_1RE0RA_1LA0LD_0LE0LF_1LC---) was also UNDECIDED by bouncer7 at 1e9.

Example of a bell (1RB0LB_1LC1RD_0RB1RC_1RE1RG_1LF1LG_---1LE_0LA0RD, B1 / Bfroz, splitfail in S3)
- tape = 1^116 (01)^a 11011 (01)^b. The left block of 1s is frozen. The head only travels between the right end and the marker "11011".
- The marker moves 4 cells left every 2 records. a decreases and b increases, so `subsumes` fails at the points where a decreases.
- When the marker reaches the left wall a burst happens and the next phase starts.
- Phase start times: 0.44M, 0.76M, 1.50M, 3.15M, 6.88M, 15.3M, 34.2M, 76.8M, 172M, 388M, 805M (ratio ≈ 2.2).
- This fits the wiki's "Bell" directly (= a sequence of bouncers of increasing size; exponential bell).
- There are other types too (the wiki's "Bell eats counter", "Sync bouncer counter"): there is a counter on the other side of the bouncer, and the
  bouncer's structure changes at each overflow. We estimate that most of Bhyb is this type (the other side grows like log, and records appear only at phase boundaries).

Results for the 100 C2a/C2b-stratum machines (diag/gana_C2_1e9.tsv, 1e9, P ≤ 4096)

| stratum | n | no quadratic phase (NOP) | phase started late / short | stable phase started early (< 30%) and lasting ≥ 4 periods |
|---|---:|---:|---:|---:|
| C2a | 50 | 31 | 15 | 4 |
| C2b | 50 | 37 | 10 | 3 |

- For 2/3 of C2, record times are not quadratic even at 1e9. They are probably counter-like machines that look like sqrt growth, or irregular bouncer-like machines.
- The 7 machines with a stable phase, plus the 1 B exception (8 in total), were run with bouncer7 L (1e9 / 1M / 2GB) (runs/cand/). 4 became DECIDED.
  - 1RB1RD_1LC0RD_1LA1LC_1RG0LE_0RF1LA_1RA---_1RA0RE   C2b n0=105,413,834 n1=4,736,906 period 440
  - 1RB1RA_0RC0RF_1RD1LE_1LE1RG_1RB1LD_1RA0RC_---0LE   C2b n0=108,081,556 n1=81,144,126 period 7362
  - 1RB0LD_0LB1RC_0RD---_1RE0LG_1RF1LA_1LE0RA_1LA0RG   C2a n0=70,450,786 n1=52,881,244 period 3850
  - 1RB1RG_1LC0LB_1RD0LB_1RE1RC_0RF0LA_1RA0RD_0RD---   C2a n0=210,152,710 n1=92,314,878 period 5157
  - All have n0+n1 > 1e8, so S3 cannot reach them in principle.
  - The other 4 were OutOfTime even at 1e9. Their period is probably even longer, or they are not bouncers.

4. Rerun with larger limits (L = --time-limit 1e9 --space-limit 1048576 --max-record-mb 2048)
------------------------------------------------------------------------------------------------
- L was applied to all 280 sample machines (host_b 2 scope × 3 threads, 8G cap). Time taken: 4,083 s + 5,014 s (wall).
- Result: DECIDED 8 / OutOfTime 229 / RecordMemory 43.

| stratum | n | DECIDED by L | rate [95% CI] | extrapolated to whole |
|---|---:|---:|---:|---:|
| Bboth | 60 | 1 | 1.7% [0.3, 8.9] | 4,474 [791-23,771] |
| Bfroz | 60 | 0 | 0.0% [0.0, 6.0] | 0 [0-32,344] |
| Bhyb | 60 | 0 | 0.0% [0.0, 6.0] | 0 [0-79,279] |
| C2a | 50 | 4 | 8.0% [3.2, 18.8] | 62,703 [24,728-147,653] |
| C2b | 50 | 3 | 6.0% [2.1, 16.2] | 71,376 [24,523-192,922] |
| total | 280 | 8 | | ≈ 139k [50k-476k] (CI is the simple sum of per-stratum ends; conservative) |

- The decided ones are bouncers with n0 = 5.2e7-2.8e8, n1 = 4.7e6-1.7e8, period = 440-7,362.
  - Example: 1RB0RA_1LC0LE_0LF0LD_1RE0LA_1LB0RG_1LD1LE_1RA--- (C2a, n0 = 278,940,030, n1 = 174,128,786).
  - Some looked GEO (geometric) in record times at 1e8 and so were not caught by the empirical QUAD test.
- Only 1 of the 180 B-stratum machines was decided.
  - That one is 1RB1LG_1LC1RF_---0LD_1RD1LE_1LA1RB_1LC0RE_1RC1LF (Bboth, n0 = 7.5e7, candidate #86,106, 3,033 s).
  - This is consistent with the bell classification (179/180).
- Time: mean 96.8 s/machine (p50 17, p90 269, max 3,033). Running everything would be 12.39M × about 90 s ≈ 300k core-h, which is not realistic.
  Most of the time goes into trying splits on hundreds of thousands of progression candidates.
- Improved version X2 = L + `--max-candidates 100` (stop after 100 candidates)
  - Keeps 7/8 (only the Bboth machine above is lost), with mean 4.0 s/machine (p50 3.5, p90 6.3, max 9.3).
    This is about the same as the S3 mean of 3.07 s on the same sample.
  - The decided machines had candidate numbers 1-64, so cutting at 100 loses almost nothing.
- X3 = same settings as X2, applied to strata not yet measured: S3 UNDECIDED machines passing the pre-filter below, D1+D2 60, C1 40, G1+G2 30
  (sample2.tsv, seed 20261202).
  - D 2/60 = 3.3% [0.9, 11.4] → whole 16.9k [4.7k-57.6k].
  - C1 0/40 → 0 [0-54k].
  - G 1/30 → 3.7k [0.7k-18.6k].
  - Mean 7.0 s/machine, measured under host_b load (load about 30).
- Pre-filter "S3 records ≥ 5000 and candidates ≤ 200"
  - Keeps only 20.3% of S3 UNDECIDED (3,849/19,007; about 2.44M machines overall).
  - All 7 C2 machines decided by L/X2 pass this filter.
  - Two kinds are dropped. F/E classes: few records (log/subsqrt growth). B-class bells: thousands to hundreds of thousands of candidates.
- Independent check: the 11 new certificates (L 8 + X3 3, runs/new_certs_1e9.certs) were checked with measure/sim/certsim.
  - The edge conditions hold for 11/11, and 0 halt.
  - Repeater growth was confirmed at 3·n0 steps for 6, and at 4e9 steps for the other 5 (certsim_1e9.tsv, certsim_4e9_recheck.tsv).
  - Coq has not been run. The coq_vm cost model (0.15 s × n0/1e6 + 0.22 s × n1/1e6 + …) estimates 20-80 s per machine,
    4-16x the S3 certificates (mean 5 s). Whether vm memory suffices for the n0 ≈ 2.8e8 machine is unchecked.

5. Search changes (X1 = S3 limits with --triples both --split both)
-------------------------------------------------------------------
- 0 of 280 DECIDED. 0/50-0/60 in every stratum; the Wilson upper bound is 6-7% per stratum.
- Time: mean 19.6 s/machine (p50 5.0, p90 52, max 171), about 13-17x the S3 (default = first/greedy) mean of 1.1 s.
  Running DP split for every candidate is costly.
- The split failures are not caused by the triple choice or by greediness. They happen because the tapes really cannot be connected by insertions only (they are bells).

6. Expected gain and cost per improvement (whole 12.39M machines; gain on top of the 356k [329k-387k] decided by S3)
--------------------------------------------------------------------------------------
| rank | measure | extra decided (whole 12.39M, point estimate [conservative CI]) | CPU (search) | notes |
|---|---|---:|---:|---|
| 1 | **S4 = 1e9 / 1M / 2GB + --max-candidates 100, applied to S3 UNDECIDED machines with records ≥ 5000 and candidates ≤ 200 (about 2.44M)** | **≈ 155k [55k-471k]** (C2a 62.7k + C2b 71.4k + D 16.9k + G 3.7k + C1 0). +1.25% of the whole, about 4.1% together with S3 | 2.44M × 4-7 s ≈ **2.7k-4.7k core-h** | Extra Coq ≈ 155k × 20-80 s ≈ 1-3k core-h (needs measuring). B classes are out of scope |
| 2 | **bell decider (new development, M4)** | Target pool ≈ **2.11M [2.06M-2.12M]** (99.4% of the B1/B2 not decided by S3). Part of the C2 "late phase" group also falls in | unknown (research) | 1 phase = a bouncer. A "bouncer of bouncers" certificate: represent the phase boundary configuration as a symbolic tape with exponents, and show the phase map n → a·n + b (isomorphic to the Bell map in Bellv2.v) by symbolic execution. busycoq Inductive.v can handle some low-parameter bell eats counter / sync bouncer counter. The yield when rerun with high parameters is measured by candidate 2 in PLAN |
| 3 | plain L (1e9, no candidate cap) on everything | about the same as rank 1 (+B classes ≈ 4.5k [0.8k-24k]) | ≈ 300k core-h | not feasible |
| 4 | X1 (last triple + DP split) | 0 [0-269k] (0/280) | 13-17x S3 ≈ 55k core-h | not needed |
| 5 | extend to 1e10 | the increments per 10x for S1→S2→S3→S4 are +1.35%, +1.35%, +about 1.25%. About +1% is expected to continue at 1e10, but unmeasured | record memory is O(span²), so without compressing records (keeping only the neighborhood of the edges) RecordMemory grows (43/280 at 1e9) | consider after rank 1 |

- Rank 1 rests on two assumptions:
  - The point estimates of the C2 yield depend on small counts (4 and 3 out of 50 sample machines), and the CIs are wide.
  - In production, the results of S3 on all machines (the records and candidates columns) are used for the pre-filter.
- Instead of only rank 1, adding `--max-candidates 100` to S3 itself is also expected to lower the cost of S3 (3.9k core-h) (unmeasured).
- The empirical "about 19% are bouncers" was an apparent number combining three things:
  - real bouncers: about 2.9% (S3) + about 1.25% (S4).
  - bells: about 17%.
  - types that carry a counter inside a bouncer phase.
  The upper limit reachable within the bouncer7 (`verify_bouncer`) framework should be seen as about 4-5%.

7. Files
-----------
tab1.py / tab1_out.txt     S3 failure stage × empirical class
tab2.py / tab2_out.txt     S3 result × full-sweep rate of the QUAD side × growth of the other side
mksample.py, sample.tsv, sample_tm.txt, strata.tsv   stratified sample
tools/gdiag.c (gdiag = P ≤ 256, 4 periods; gdiag4k = P ≤ 4096, 3 periods), tools/gana.py, tools/yield.py, tools/tdiag.c
diag/gana.tsv (1e8, 280 machines), diag/gana_1e9.tsv (B 180 machines), diag/gana_C2_1e9.tsv (C2 100 machines), diag/gana_ctl_1e9.tsv (control 40 machines)
runs/X1.tsv (.certs, .err)          search-change experiment (host_c 2 threads)
runs/L_A.tsv, runs/L_B.tsv (.certs)  L run (host_b 2 scope × 3 threads, MemoryMax 8G)
runs/cand/out*.tsv                   L run of the 8 stable-phase candidates
runs/X2_*.tsv (L + --max-candidates 100), runs/X3_*.tsv (same settings on D/C1/G; sample2.tsv), runs/new_certs_1e9.certs (11 new certificates)
runs/certsim_1e9.tsv, runs/certsim_4e9_recheck.tsv   independent check of the new certificates
The working directory ~/m3gap on host_b has been deleted.

Review (2026-12-01, independent review)
====================================
Verdict: NEEDS FIX (the main conclusions hold, but the "bell" label and the S4 cost estimate need corrections)

Reproduced (recomputed from raw files)
- S3 UNDECIDED reasons: OutOfTime 18,713 / RecordMemory 294 / OutOfSpace 0. The numbers in Tables 1 and 2 (B1 splitfail 2,820,
  Bboth 285/709, Bfroz 85/934, Bhyb 5/2086) match the tab1/tab2 output.
- gana: 179 of the 180 B machines have final_start > 1e8. Control group 39/40. C2: NOP 31/37, late 15/10, stable 4/3.
  Deletions at 1e8 30/37/30. final_start/1e9 quantiles 0.30/0.71/1.00. All match.
- L is 8 DECIDED / 229 OT / 43 RM, X2 is 7 / 229 / 44, X3 is 3 / 90 / 37. The yield.py extrapolations (139k [50k-476k],
  X2 C2 134k) and the S4 total 155k [55k-471k] (sum of Wilson ends of C2 + D + G + C1) also match on recomputation.
- Pre-filter: 3,849/19,007 = 20.25%, 2.437M overall. All 7 C2 machines decided by L/X2 pass the filter.
- Re-diagnosis of the bell classification: with my own independent checker (checks stride-P d2 of the record sequence over all residues), 10 machines were re-diagnosed up to 1e9 steps:
  2 from each B stratum, 2 C2 with a phase and 1 NOP, and the example. Phase counts and final_start agree with gana within 1 period
  (the 1 NOP machine with P=0 is excluded).
- Coq: 3 of new_certs_1e9.certs were generated with coq_vm/gen/gen_vm.py and compiled with coqc via run_one.sh on host_c (8G scope, 2 parallel).
  3/3 Qed, and Print Assumptions gave "Closed under the global context". The TM string in the Lemma matched the certificate's machine for all 3.
  | machine | n0 | n1 | Qed (s) | peak RSS |
  |---|---:|---:|---:|---:|
  | 1RB1RC_0RC0RA_1LD1RB_0LE1LD_---0LF_1LG0LA_1LB1LF | 52.3M | 29.3M | 16.9 | 518 MB |
  | 1RB1RD_1LC0RD_1LA1LC_1RG0LE_0RF1LA_1RA---_1RA0RE | 105.4M | 4.7M | 16.2 | 496 MB |
  | 1RB0RA_1LC0LE_0LF0LD_1RE0LA_1LB0RG_1LD1LE_1RA--- | 278.9M | 174.1M | 102.6 | 725 MB |
  - Even at n0 ≈ 2.8e8, vm memory stays under 1 GB (resolves the open item in the main text).

Points that need fixing
1. "179/180 = 99.4% are bells" overstates it.
   gdiag only shows that "there is no single quadratic phase lasting from before 1e8", which is not necessarily a bell (a geometrically growing sequence of phases).
   Splitting the 180 machines by how the phase count grows from 1e8 to 1e9 and by the length of the last phase at 1e9:
   - geometric (increase 1-6, last phase ≥ 3 periods): 119 (Bboth 31 / Bfroz 47 / Bhyb 41).
   - no quadratic phase at the end at 1e9 (final_len < 3): 25 (of which Bboth 19).
   - too many phases (increase ≥ 7): 24. Example: 1RB0RG_0RC---_0RF1LD_1LE0LA_1RF1RC_1RB1RE_1RA1RD has 147 phases by 1e9,
     and the gaps between start times grow linearly (start time ∝ k²). Not exponential.
   - other: 12.
   - Extrapolating with stratum weights, about 69% ≈ 1.46M machines look like bells. The main text's "bell 2.11M" should be restated as
     "2.11M B-class machines that verify_bouncer cannot get by 1e9 (of which ≈ 1.46M are bell-type)".
   - The detector also has false positives. The Bboth machine decided by L, 1RB1LG_1LC1RF_---0LD_1RD1LE_1LA1RB_1LC0RE_1RC1LF, is a real bouncer
     (passes certsim; long period with a shift of 16,800 terms), but gdiag (P=3) gave final_start = 999,994,654, final_len = 1, and counted it as a "bell".
   - The 40-machine control group contains only short-period bouncers decided by S3, so the miss rate for long-period bouncers is not verified.
   - The conclusion "B classes are almost never obtained by verify_bouncer" holds, since the L run's 1/180 (Bboth 1.7% [0.3, 8.9]) is direct evidence.
2. The lower bound of 2.7k core-h for the S4 search cost is too low.
   - 4.0 s/machine is the mean over all 280 sample machines, 80% of which are B strata that the filter removes.
   - Looking only at machines that pass the filter: X2 58 machines, mean 6.0 s (p90 8.7); X3 130 machines, mean 7.0 s (p90 10.1).
   - So 2.44M × 6-7 s ≈ 4.1k-4.7k core-h is the right figure.
   - 24-28% of the machines passing the filter (X2 14/58, X3 37/130) stop with RecordMemory (2 GB). Parallelism is limited by RAM rather than CPU
     (about 3 jobs per 8G scope). This quarter has not tried all candidates, so the yield still has room to grow.
3. Range of the Coq cost.
   - Measured 16-103 s, outside both ends of the main text's "20-80 s".
   - Estimating the 11 with the model (0.15·n0 + 0.22·n1 + 0.5) gives a mean of 34.5 s. For the largest machine, the measured time was 1.27x the model.
   - For 155k machines, about 1.5k-2.0k core-h (including library loading), within the main text's range of 1-3k.
4. The X1 cost ratio "13-17x S3" compares different populations.
   - On the same 280 machines the S3 mean is 3.07 s and X1 is 19.6 s, so about 6.4x.
   - 1.1 s is the mean over all S3 UNDECIDED. The conclusion (X1 not needed) does not change.
5. The phase start times of the bell example were only partly reproduced.
   - The independent checker gave 0.595M, 1.33M, 2.98M, 6.71M, 15.1M, 34.0M, 76.6M, 172M, 388M, 873M.
     6.88M-388M in the main text reproduced, but the last, 805M, came out as 873M. 0.44/0.76/1.50/3.15M do not match either.
   - The ratio ≈ 2.2-2.25 is unchanged. The script and output that produced the main text's sequence are not kept in any file.
6. Minor points.
   - The S4 filter population includes unmeasured B 95, E 32, A 5 machines (about 84k overall).
   - The S4 term in "+1.3% per 10x" is a value with the filter and candidate cap, so it is not a like-for-like comparison with S1-S3
     (uncapped L gives +1.12% for C2 + B).

Effect on the recommended order
- Keep rank 1 (S4). Correct the cost to 4.1k-4.7k core-h + Coq 1.5k-2k core-h.
- Split rank 2 into "bell decider (target ≈ 1.46M)" and "the remaining irregular phase-sequence type (≈ 0.65M, nature unknown)".
- Long-period bouncers (shifts of thousands of terms) may be mixed into the B classes, so it is worth trying 1e10 on a few of the 179 B-sample machines left undecided by L.

Files made during the review are in the scratchpad (rev/rsim.c, pick.tsv, o1/o2.txt, coq/, res/). host_b was not used.
