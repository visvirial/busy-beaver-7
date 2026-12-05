# M3 bouncer: next stage (2026-12-01)

This document summarizes two pieces of work, the gap analysis and the batched Coq, together with their reviews, and revises the production plan.
It is based on the following two reports, each of which has a review section at the end.

- gap/README.txt: analysis of the difference between "about 19% are bouncers" and "2.88% in S3"
- coq_batch/README.txt: the batched Coq checker and the production plan

DECISION.md does not exist as of 2026-12-01. So no diff against DECISION.md is written.
When DECISION.md is created, give priority to reflecting chapter 3 (production plan) and chapter 4 (open issues) of this document.

coq_lazy/ is being worked on by another workflow (measuring the lazy path and OCaml extraction). This document does not assume its results.
Note that Print Assumptions for the lazy path shows functional_extensionality_dep. If being axiom-free is a requirement, production uses the t72 path.

---

## 1. Results of the gap analysis

### 1.1 Cause of the difference
- **Most of the 19% were not bouncers.**
  - 19% is the share of the 3,729/19,570 machines that were B1+B2 in the empirical classification.
  - Following the 180 B-class machines not decided by S3 up to 1e9 steps, 179 did not have "a quadratic phase that continues from before 1e8".
  - The breakdown after the fixes from the review is:

    | Type | Machines (/180) |
    |---|---:|
    | bell growing geometrically | 119 |
    | no quadratic phase at the end of 1e9 | 25 |
    | too many phases (k² type etc.) | 24 |
    | other | 12 |
    | real bouncer decided by the L run | 1 |

  - Extrapolated to the whole with the stratum weights:
    - B-class not caught by verify_bouncer by 1e9: about 2.11M machines
    - of which bell type: about 1.46M machines (about 69%)
    - the rest, switching phases irregularly: about 0.65M machines (unknown nature)
  - Basis: only 1 of the 180 B-class machines was decided by the L run (1e9 / 1M / 2GB).
- **The empirical classifier cannot tell bells apart.** It decides QUAD from only the last ~48 records and does not look at the number of repeaters shrinking.
- **The S3 UNDECIDED reasons carry no information.** The breakdown is OutOfTime 18,713 / RecordMemory 294 / OutOfSpace 0.
  - bouncer7 runs up to the time limit before trying candidates, so almost every machine ends as OutOfTime.
  - Of B1+B2 with the other side growing, 40% are decided by S3; of frozen, 9%; of log/subsqrt, 0.2%.
- **The real bouncers that remain are the ones with large periods, sitting in the C2a/C2b/D classes.**
  - Periods are 440-7,362 cells, n0 is 5e7-2.8e8.
  - empirical only searches P ≤ 512 and S3 stops at 1e8 steps, so both miss them.

### 1.2 Experiments (stratified sample of 280 S3 UNDECIDED machines)

| Experiment | Settings | Decided | Time/machine |
|---|---|---:|---:|
| X1 | 1e8 + trailing triple + DP split | 0 | 19.6 s (about 6.4 × S3 on the same 280 machines) |
| L | 1e9 / 1M / 2GB | 8 | 96.8 s |
| X2 | L + `--max-candidates 100` | 7 | 4.0 s overall mean, 6.0 s for machines passing the filter |
| X3 | X2 applied to D/C1/G | 3/130 | 7.0 s |

- All 11 new certificates passed certsim.
- 3 of them were compiled with coq_vm; all Qed and Closed.

  | n0 | Qed time | peak RSS |
  |---|---:|---:|
  | 5.2e7 | 16.9 s | 518 MB |
  | 1.05e8 | 16.2 s | 496 MB |
  | 2.79e8 | 102.6 s | 725 MB |

### 1.3 Recommended decider settings and changes
1. **Add S4.**
   - Settings: `--time-limit 1e9 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100`
   - Target: S3 UNDECIDED machines with records ≥ 5000 and candidates ≤ 200. That is 20.25% of S3 UNDECIDED, about 2.44M machines.
   - The S3 output (S*_all.tsv format) needs records and candidates columns.
2. **Adding `--max-candidates 100` to S3 is expected to reduce cost, but has not been measured.** Before production it is worth checking on the 563 S3 machines and an UNDECIDED sample that the number decided does not drop (item 2 in chapter 6).
3. **Not to do:**
   - changes to split / triple (no effect)
   - running 1e9 on everything without a candidate limit (about 300k core-h)
   - extending to 1e10. The record memory O(span²) must be compressed first.
4. **The upper limit reachable within the verify_bouncer framework is taken to be about 4-5% of the total.**
   - The remaining 2.1M B-class machines are handled in M4.
   - The target is a bell decider (about 1.46M machines). It uses "bouncer of bouncers"-type certificates, in the same form as the Bell map of Bellv2.v.
   - Also evaluate rerunning busycoq's Inductive.v with high parameters.

## 2. Results of the batched Coq checker (coq_batch/)
- **lib/BouncersVMT72.v was written.** It puts the machine and its mirror image into a 14-entry table to make the R direction faster.
  - The main theorem is `verify_bouncer_t72_correct`; Print Assumptions is Closed (funext is not used either).
  - In the review it was rebuilt on host_c and the proof was read.
- **Recommended settings: t72, 30 lemmas per file, Print Assumptions once at the end (pa=all).**
  - Cost is 4.56 core-s/machine (measured on the heavily loaded host_b; on host_c Qed was about 0.65 ×).
  - The 563 S3 machines Qed'd under all settings, FAILED 0, axioms 0. The generated output reproduced byte for byte.
- **Breakdown of the effect** (after the fix from review R1)
  - Most of the effect comes from batching. 6.60 core-s/machine at N=1 becomes 4.65 core-s/machine at N=30, and pa=all reduces it by another 0.45 s/machine.
  - With t72 the R direction becomes relatively 20-26% faster, and R/L per step is about 1.0. The L direction is unchanged within ±5%. The overall improvement is 0.84-0.92 ×.
  - "40% less than 7.65" compares measurements from different times of day, so it is not used.
- **Cost model (R2)**
  - Qed ≈ 0.245 μs × (n0 + n1 + Σshift n) + 0.45 s/machine (0.21 μs is about 15% too low).
  - The bootstrap interval for the mean Qed is [3.68, 4.55] s/machine. The distribution is heavy-tailed: sd 5.1 s, p99 21 s.
- **Failure handling (gen/bbatch.py run)**
  - Errors with a line number: recompile without that lemma. Errors without a line number: split in two. rc 125-127: stop.
  - There is also `--resume`.

## 3. Revised production plan

### 3.1 Expected number decided (12.39M machines in total)

| Stage | Decided | 95% interval | Share of total |
|---|---:|---|---:|
| S3 | 356,438 | 328,547-386,620 | 2.88% |
| S4 (additional) | about 155k | 55k-471k | +1.25% |
| Total | about 511k | about 384k-857k (conservative, adding the interval ends) | about 4.1% |

The S4 estimate is extrapolated from 7 of 280 sample machines (X2), so the interval is wide.

### 3.2 core-h

| Item | Unit cost | core-h |
|---|---|---:|
| decider S3 (remaining 12.39M machines) | 1.134 s/machine | 3,900 |
| decider S4 (about 2.44M machines) | 6.0-7.0 s/machine | 4,100-4,700 |
| Coq S3 (t72 N=30 pa=all) | 4.56 core-s/machine | 450 (380-540 including uncertainty in count and unit cost) |
| Coq S4 (about 155k machines) | mean 34.5 s/machine (model value for vm) | 1,500-2,000 (up to about 6,000 if S4 is 471k machines) |
| **Total** | | **about 9.9k-11.1k** (central estimate) |

- The Coq S4 unit cost was estimated with coq_vm. With t72 and batching it is expected to be around 0.85 ×, but this has not been measured.
- If adding `--max-candidates 100` to S3 does not reduce the number decided, the 3,900 core-h may go down further.

### 3.3 wall-clock (host_a 32t + host_b 32t, from around 2026-12-03 when the M2 Coq run ends)
- **Stage 1**
  - Contents: run the S3 decider and Coq S3 as a pipeline. Split the remaining list into 200 shards.
  - Ideal: 68 h. Allowing for HT efficiency, 3.5-4 days, **finishing 12/06-07** expected.
- **Stage 2**
  - Contents: S4 decider and Coq S4, about 5.6k-6.7k core-h.
  - Each shard can start as soon as its S3 is done, so it overlaps with stage 1.
  - Run alone it is ideally 88-105 h, effectively 4.5-6 days.
  - **Overall completion around 12/11-13** expected.
- **S4's parallelism is bounded by RAM.** The record limit is 2 GB, and 24-28% of the machines passing the filter hit it.
  - Parallelism per host = "free memory ÷ about 2.5 GB".
  - Check host_a's free memory before starting. If it is not enough, stage 2 takes longer.
- **Load on host_b**: on host_b the ~/bb7coq daemon was using 15 threads, with load 28-36/32. After 12/03, confirm the daemon has finished before using all threads. If it has not, host_b computes with about 16t, and completion is 1-2 days later.
- **Renting cloud CPUs was judged unnecessary.** One 192-vCPU-class machine would do stage 1 in 23-28 h.

### 3.4 Risks
- **Number decided by S4**: the interval is wide. Also, the machines passing the filter include unmeasured B 95, E 32 and A 5 machines (about 84k machines scaled to the whole).
- **RecordMemory cutoffs in S4**: about 1/4 of the machines do not finish trying their candidates. There is still room to raise the yield, but raising the memory limit reduces parallelism.
- **The Coq tail**: machines with n0 around 2.8e8 take about 100 s and 725 MB each. If such machines cluster in an N=30 file, the file gets long, so either sort by n0 before packing or handle it with timeout 3600 s and splitting in two.
- **t72 has not yet been tried on S4-type certificates (n0 over 1e8).** The 3 from gap were done with coq_vm. Before production, also run the 11 new certificates through t72.
- **Duplicate rows from `--resume`**: check reports "BAD duplicate", so soundness is preserved. But fixing them by hand across 200 shards invites mistakes.
- **`#certs` in index.tsv is an absolute path.** On another host the certificates must be placed at the same path.
- **Unit-cost assumptions**: the host_b measurements were under load, so the schedule estimate is on the safe side.

## 4. Open issues left from the reviews
1. **Detecting and counting bells**
   - Read "bell 2.11M" as "2.11M B-class not caught by verify_bouncer, of which about 1.46M are bell type" (gap fix 1).
   - gdiag can misjudge a real bouncer with a long shift period as a bell (example: `1RB1LG_1LC1RF_---0LD_1RD1LE_1LA1RB_1LC0RE_1RC1LF`).
   - How many long-period bouncers are missed has not been checked yet.
2. **The remaining 179 B-class machines**: worth trying a few at 1e10 steps to see whether long-period bouncers are mixed in.
3. **Phase start times of the bell examples**: the independent checker reproduced them only partly (the early part, and 805M became 873M). The ratio of about 2.2 is reproduced. The script that produced the sequence in the report no longer exists, so it must be rebuilt in M4.
4. **"About +1.3% per factor of 10"**: the S4 value has a filter and a candidate limit, so it is not a comparison under the same conditions as S1-S3. Unlimited L gave +1.12%.
5. **`--max-candidates 100` for S3**: not measured.
6. **Duplicate rows from `--resume`**: automatic discarding is not implemented.
7. **coq_lazy**: the lazy path uses the funext axiom, and OCaml extraction is not a proof inside Coq. Once DECISION.md decides which to take, reconcile it with this document.

## 5. Work locations
- gap: gap/README.txt, tools/, diag/, runs/new_certs_1e9.certs, sample*.tsv
- coq_batch: README.txt, lib/BouncersVMT72.v, gen/bbatch.py, proofs/S3_t72_n30_all/, results/
- The reviews' working files are in scratch space and may disappear. The needed numbers have been copied to the end of each README.

## 6. Next steps (in priority order)
1. **Check t72**: Qed the 11 new certificates (gap/runs/new_certs_1e9.certs) on host_c with the t72, N=30 setup.
2. **Check the S3 candidate limit**: run the 563 S3 machines and an UNDECIDED sample with `--max-candidates 100` and compare the number decided and the cost.
3. **Fix `--resume`**: add automatic discarding of duplicate rows to bbatch.py.
4. **Fix paths**: make the paths in index.tsv relative, or add a per-host substitution mechanism.
5. **Pre-start checks (around 12/03)**: check host_a's free memory and whether the host_b daemon has finished. Then start stage 1 and overlap stage 2.
6. **Start M4**: start the bell decider (about 1.46M machines) and re-evaluate Inductive.v with high parameters.
