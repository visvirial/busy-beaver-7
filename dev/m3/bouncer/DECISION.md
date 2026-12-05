# Go/no-go decision for the M3 bouncer production run (2026-12-01)

> **Revision of the evening of 2026-12-01 (production preparation complete). This section takes precedence over the numbers and schedule in sections 0-3 below.**
> The production run uses the runner in `../run/`. Procedure: `../run/RUNBOOK.md`.

## R. Revision: production pipeline v2 and schedule (T0 = evening of 2026-12-02)

### R.1 Pipeline (stage 1 = S3)
```
residual_m2.txt.gz (host_a:$SCRATCH/bb7m2/, produced by M2's make_residual.sh)
  └─ m3.py shard: stride split into 1000 shards (line i → shard i mod 1000, ≈ 12.4k machines per shard)
       └─ 1 shard = 1 job (1 thread, systemd scope MemoryMax=3G, OOMPolicy=continue, nice 19)
            1. bpf --first (S3 settings): drop machines with candidates = 0 (structurally guaranteed not to drop any bouncer7 decision; verified on 1.38M machines)
            2. split-patched bouncer7 S3 (sha256 c2ecaa87…) on what bpf leaves (about 48%)
            3. Coq t72i: bbatch gen (N=30, pa=all) → run → check --input (C5). The lemma statements use halts/c0 of Individual72
            4. spot check (5 machines dropped by bpf, run through bouncer7: must give DECIDED 0), certsim on 20 machines
            5. list for the S4 filter (S3 UNDECIDED, records ≥ 5000, candidates ≤ 200. Machines dropped by bpf have candidates 0, and records is bpf's value)
  host_a 15 jobs + host_b 30 jobs. The feeder on host_c hands out shards, collects results, and cleans up the remotes.
```
- Stage 2 (S4, optional): the same job with S4 settings (1e9 / 1M / 2GB / --max-candidates 100) on the machines passing the S4 filter, with bpf --first (S4) in front. Coq uses N=10, timeout 7200, job MemoryMax=4G. host_b runs 26 jobs (within 80 GB).
- Differences from section 0: the decider is now "bpf + split-patched version" (B+ in gpu/README.md). --max-candidates is not used for S3 (the patched version is faster and exactly equivalent). The Coq statements now use Individual72's halts (review C1).

### R.2 Pre-production checks (evening of 2026-12-01, host_c and host_b)
| Item | Result |
|---|---|
| Patched version: BB5 big5, 2M machines (upstream settings) | **2,000,000/2,000,000 identical** to upstream beaver's output (including certificates and failure reasons). None of the 735,480 halting machines becomes DECIDED |
| Patched version: the 735,480 BB5 halting machines with S3 settings and with 1e7 both/both | DECIDED 0 (all HALT) |
| Patched version: ch300 (S3 and 1e7 both/both), champions 3008 machines (S3 and port's default 1e7), M2 halt 107 machines (S3 and 1e7 both/both) | All DECIDED 0 (ch300 all HALT, champions HALT 1000 / UNDECIDED 2008, M2 halt UNDECIDED 107). The champions 1e7 output matches port's earlier output in every column. The champions 1e7 both/both run was cut off after 1.5 h (the DP split is just slow; the patch only changes the greedy split) |
| Patched vs unpatched: 2,000 random residual machines (S3) | All columns identical (except time), 41 certificates byte-identical, DECIDED set also identical to S3_all.tsv. CPU 0.49x |
| Patched vs unpatched: 64 S4-filter machines (S4 settings) | All columns identical, 5 certificates identical. No speedup for S4 (1.15x; simulation dominates) |
| C1: lib/BouncersT72I.v (halts_IV, verify_bouncer_t72i_correct) | Print Assumptions: Closed under the global context (checked at deploy time on both host_c and host_b) |
| host_b deployment test (200 machines, 1 job) | lib rebuilt on host_b (OCaml 5.4.1), selftest OK, Coq 20/20, DECIDED set = S3_all |
| host_c dry run (19,570 machines, 20 shards, 2 jobs) | R.3 |

Note: one line of the comparison file `port/tests/big5.port.tsv` was found to have a 1-bit corruption (`1RB1LC…` became `1RB1LS…`). The input big5.txt and the upstream output are correct.

### R.3 Dry run (host_c, 2 jobs, nice 19, MemoryMax=8G)
- Input: empirical/residual.txt (19,570 machines, a sample of the pre-M2 holdouts) split into 20 shards (about 980 machines each). `run/dry/` (hosts.conf = host_c only, 2 jobs).
- Stage 1 (S3): started 20:47, finished 21:57 (70 min wall clock. Midway one job was killed together with its scope, which also confirmed hostd's automatic restart and resuming from .done).
  - **The set proved in Coq = exactly the 563 DECIDED machines of S3_all.tsv** (0 missing, 0 extra). `run/dry/compare_S3_all.py`.
  - All 9,372 bouncer7 lines (what bpf leaves) match S3_all.tsv in every column (except time). In bpf's 19,570 lines, records, sim_steps, and candidates>0 all match S3_all. 0 S3-DECIDED machines were dropped by bpf.
  - The S4-filter list of 3,849 machines matches the one built from S3_all (the 3,849 in this DECISION).
  - Coq: 563/563 OK, FAILED 0, check errors 0 (including the C5 input-line match), peak RSS 0.64 GB, 2.29 core-s/decision (host_c). `m3.py final` (the re-check on host_c) also gives errors 0.
  - certsim 400/400, bpf spot check on 100 machines gives DECIDED 0.
  - gates: G1 2.877% [2.652, 3.120] PASS, G2 0.325 core-s/machine PASS, G3 PASS, G4 PASS.
- Stage 2 (S4): started 21:58, finished 00:39 (2 jobs, 20 shards, 3,849 S4-filter machines).
  - bpf --first (S4) pass rate 61.3% (0.28 core-s/machine). Patched bouncer7 S4: 2.93 core-s per filter machine (4.8 s per machine that passed). Job peak RSS 2.57 GB.
  - **DECIDED 118 machines = 0.603% of the shard machines [Wilson 0.50, 0.72]** → extrapolated to the whole list **about 75k machines [62k-89k]** (at the low end of section 0's 155k [55k-470k]). Includes 8 of gap's 11 1e9 certificates (of the rest, 2 only come out of the L run without --max-candidates, and 1 is outside the filter).
  - Coq S4: 117/118 Qed on the first try (mean 32 s/machine, peak RSS 0.78 GB). **1 failed with `Error: Stack overflow.`** (FAILED). A certificate with a long shift list (a single 360 kB Definition) could not be elaborated by the OCaml 4.14 coqc (host_c) with an 8 MB stack. With `ulimit -s unlimited` the same lemma reached Qed in 61 s and was Closed. This ulimit was added to m3job.sh and the shard was rebuilt and rerun (result at the end of R.3). The coqc on host_b/host_a is OCaml 5.4.1, whose stack lives on the heap, so this failure is less likely there.
  - certsim 118/118, spot check on 60 machines gives DECIDED 0. G5 PASS (0.603%, 149 core-s/decision). G6 first FAILED because of the one case above → after the fix the shard was rerun with the fixed version, 10/10 Qed. **Final: Coq S4 118/118 OK, FAILED 0, check errors 0, peak RSS 0.87 GB, mean 35.6 s/decision → G6 PASS**. `m3.py final --mode s4` also gives errors 0. The S3 and S4 decision sets do not overlap (563 + 118 = 681 machines)

### R.4 Cost (stage 1, core-h in host_c units, 12,389,845 machines in total)
| Item | Unit cost (dry run, host_c, load 4-8) | Amount | core-h |
|---|---|---:|---:|
| bpf --first (S3) | 0.033 core-s/machine | 12.39M | 114 |
| Patched bouncer7 S3 (the 47.9% that bpf leaves) | 0.292 core-s/input machine (0.61 s per remaining machine) | 12.39M | 1,005 |
| decider subtotal | 0.325 core-s/machine | | **1,117** (within gpu/README.md's estimate of 962 [810–1,180]) |
| Coq t72i (N=30, pa=all) | 2.29 core-s/decision (host_c; about 1.5x on the heavily loaded host_b) | about 356k | **about 230-340** |
| spot / certsim / aggregation | under 1 min per shard | 1000 shards | about 10 |
| **Stage 1 total** | about 0.39 slot-s/machine (dry run: 70 min wall clock × 2 jobs / 19,570 machines = 0.43) | | **about 1,350-1,500** |

- About 1/3 of section 0's 4,350 core-h (unpatched, no pre-filter). No GPU is used.
- One job (one shard of 12.4k machines) is expected to take about 1.35 h on host_c and about 1.8 h on host_b (30 jobs including HT). Job RSS is around 0.6 GB for bouncer7 and at most 0.64 GB for coqc (limit 3G).
- S4 (stage 2): extrapolated from the dry run to the whole list (host_c units): bpf S4 190 core-h + bouncer7 S4 2,000 core-h + Coq S4 about 670-780 core-h = **about 2,900-3,000 core-h**, adding about 75k machines [62k-89k] (about 145-150 core-s/decision, within G5's 250). About half of section 0's 5,600-6,700 core-h. S4 job RSS is at most 2.6 GB, so MemoryMax=4G; with host_b 26 + host_a 15 jobs the ceiling is about 105 GB.

### R.5 Schedule (T0 = 2026-12-02 17:00-18:00 JST, after M2 Coq finishes)
- Update of 2026-12-02 00:50: M2 Coq has already stopped on host_a/host_b. After a few hours of bitpack verification (about 130 core-h), the hosts **are expected to be free around noon on 12/02**. In that case read T0 as 12/02 12:00-14:00, and all times below move about 4-6 h earlier (stage 1 completes in the early morning to morning of 12/04).
- Effective parallelism: host_a 15 jobs (16 cores; one job assumed to take 1.0-1.2x the host_c time; host_a's CPU speed not measured) + host_b 30 jobs (including HT, 1.36x the host_c time; measured under load during M2 Coq) ≈ 35 host_c threads.
- Stage 1: 1,350-1,500 core-h / 35 ≈ **38-43 h (range 30-48 h)**.

| Time (JST) | Work |
|---|---|
| 12/02 16:30-18:00 (T0) | Confirm M2 Coq has finished (0 coqc on host_b/host_a). Check free/nproc/coqc location on host_a. Copy residual_m2.txt.gz to host_c. `m3.py shard`, `m3.py deploy host_a/host_b --selftest` (1-3 min each) |
| T0 + 0.5 h | `./start.sh --mode s3`. Then `./status.sh` every 10 minutes |
| T0 + 3-4 h | The first ~30 shards are collected → check G1-G4 with `python3 m3.py gates` |
| T0 + 4-6 h | S4 pilot (`./start.sh --mode s4 --limit 20` cannot run at the same time as the stage-1 feeder, so do it after stage 1 completes. If in a hurry, it is fine to stop the feeder midway through stage 1, run the s4 pilot, then resume s3) |
| **around 12/04 08:00-13:00 (T0 + 38-43 h, range 12/04 00:00-18:00)** | Stage 1 complete. `m3.py final` → decided_s3.txt (about 356k machines) |
| After stage 1 | S4 pilot → G5/G6 → if they pass, stage 2 (about 2,900-3,000 core-h / effectively 34 host_c threads ≈ 85-90 h. From the end of stage 1 (12/04 around noon) to **around 12/08**. The dry-run values already amount to a G5 PASS, so the pilot only confirms the values on 20 production shards) |
| After everything | Delete m3run on the remotes (RUNBOOK section 7) |

### R.6 Gates (computed by `python3 m3.py gates`)
| # | Condition (stage 1) | On FAIL |
|---|---|---|
| G1 | The Wilson CI of the S3 rate overlaps the sample's [2.65, 3.12]% (investigate if the point estimate < 2%) | Look for shard bias or input differences |
| G2 | decider (bpf + patched version) ≤ 0.45 core-s/input machine (≤ 1,550 core-h overall) | Redo the schedule |
| G3 | Coq: FAILED 0, check errors 0 (including the C5 input-line match, Closed, and the regenerated-text match), Coq OK = DECIDED, peak RSS ≤ 1 GB, ≤ 5 core-s/decision | Stop and investigate |
| G4 | certsim all pass, bpf spot check gives DECIDED 0 | Stop (the soundness of the decider or the pre-filter is in doubt) |
| S4 decision inputs | Number of S4-filter machines (extrapolated), yield and cost of the S4 pilot (`./start.sh --mode s4 --limit 20`) | G5: gain ≥ 0.5% and ≤ 250 core-s/decision; G6: Coq S4 FAILED 0, RSS ≤ 2 GB, ≤ 60 s/machine |
- Look at G1-G4 once after the first 20-30 shards are collected (`python3 m3.py gates`). After all shards they are written automatically to `state/gates_s3.txt`.
- The final decided list is `results/decided_s3.txt` from `python3 m3.py final` (which reruns bbatch check --input on every shard on host_c).

## 0. Decision

**GO (with reduced scope).** The M3 bouncer production run is done in 2 stages.
- Stage 1 (S3 + Coq t72) is run if it passes the pilot gates (section 4).
- Stage 2 (S4) is decided after the pilot has measured its yield and Coq cost.

The Coq route is **t72 (`coq_batch/lib/BouncersVMT72.v`, vm_compute, zero axioms).**
- Batches have 30 lemmas per file, with Print Assumptions once at the end of the file (pa=all).
- OCaml extraction and lazy are not used in production.

Expected figures:
- Decisions: **about 511k machines (about 4.1%)** of the 12.39M total. Of these, stage 1 gives 356k [329k-387k] and stage 2 about 155k [55k-470k].
- CPU: about 10-11k core-h. No GPU.
- Schedule: T0 is when host_a and host_b are freed from M2's Coq (the task statement assumes 12/08-10). Everything finishes at **T0 + 9-10 days**; with T0 = 12/09 that is around 12/18-19.

### Evaluation against each go/no-go condition
Compared with the conditions fixed in item 4 of "revised M3-1a" in PLAN.

| Condition | Measured | Verdict |
|---|---|---|
| B1 yield ≥ 50% | 6.77% [5.94, 7.71] at S3 (1e8), 4.81% at S2 | **Fail** |
| Coq ≤ 1 GB/machine | t72 N=30: peak RSS per file (30 lemmas) at most 0.72 GB. 0.49 GB with one machine per file | Pass |
| Coq ≤ 2 s/machine | Qed p50 1.54 s. Mean 4.1 s, and 4.56 core-s/machine for the whole file (both on the heavily loaded host_b). About 3.0 core-s/machine in host_c units | p50 passes, mean fails |

**Why GO despite the 2 failed conditions (explicit fallback)**
1. **The B1 50% condition rested on a wrong premise.**
   - The gap analysis found that 179 of the 180 machines in the stratified B1/B2 sample left undecided by S3 are bells (sequences of bouncer phases).
   - A bell cannot in principle be expressed in `verify_bouncer`'s form, where "all repeaters grow in one cycle". Extending the time to 1e9 did not decide them either (1 of 180 machines in the L run).
   - So the B1 yield does not measure how good the current decider is. The condition is reinterpreted as "get all the genuine bouncers that the verify_bouncer framework can capture, at a reasonable cost".
   - The ceiling for that is 4-5% of the total, and this plan expects 4.1%.
   - CPU per decision is as follows, cheaper than or comparable to the other M3 candidates (CTL FAR is about 4 core-min per decision).
     - Stage 1: (3,900 + 450) core-h / 356k = **about 44 core-s/decision**
     - Stage 2: (5,600-6,700) core-h / 155k = **about 130-155 core-s/decision**
2. **"2 s/machine" was a condition for Coq not becoming the bottleneck.**
   - t72 Coq is about 10% of stage-1 CPU (450 core-h, interval 380-540) and does not limit the overall rate.
   - The ≤ 1 GB per machine condition is also met, so memory does not limit the parallelism.
   - The mean exceeds 2 s because of the tail with large n0 (21 s at p99). The tail machines were confirmed to reach Qed too (563/563 machines, 0 failures).

## 1. Chosen pipeline

```
residual_m2.txt.gz (12.39M machines after M2)
  └─ split into 124 shards (pilot/mkshard.sh; stride split by line number mod 124, about 100k machines per shard)
       ├─ [stage 1] bouncer7 S3: --time-limit 1e8 --space-limit 262144 --max-record-mb 512
       │      (add --max-candidates 100 if P0 shows no loss)
       │      → S3.tsv (all machines, with records/candidates columns) + S3.certs
       │   └─ Coq t72: bbatch.py gen (N=30, pa=all) → run (each coqc in a 3G scope) → check
       └─ [stage 2] machines UNDECIDED in S3 with records ≥ 5000 and candidates ≤ 200 (about 20% of S3 UNDECIDED)
              → bouncer7 S4: --time-limit 1e9 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100
              └─ Coq t72: N=10, each coqc in a 4G scope, timeout 7200
  + independent check: certsim (measure/sim/certsim.c) on 200 machines from each shard + all S4 machines
```

- **decider**: `port/bouncer7` (upstream beaver's bouncers.rs ported to 7 states). On BB5/BB6 its certificates matched upstream in every case.
- **Coq statement**: each lemma is `Lemma nh_<tm> : ~halts (TM_from_str "<tm>") c0.`, proved by `vm_cast_no_check (eq_refl true)`.
  - The main theorem is `verify_bouncer_t72_correct`; Print Assumptions gives Closed under the global context (not even funext).
- **Routes not taken**
  - OCaml extraction (Peano): 20.5 s/machine at S3, max 252 s, 5.9 GB. Slower than t72, and with a larger trusted base (Extraction + OCaml runtime + driver).
    Used only as an aid to isolate machines that fail in Coq, and for cross-checks on samples.
  - lazy: peak RSS about 15 GB per 1e6 of n0, and uses the funext axiom. Not used.
  - cbv: timed out even on the smallest certificate.
  - int extraction: no faster, and widens the trusted base.
- **No GPU.** bouncer7's split/cycle trials on candidates are full of branches, so a GPU port gains little. host_a's GPU is used by M2-ext (the 2^34 halt search).

## 2. Expected number of decisions (Wilson 95%, 12,389,845 machines in total)

| Stage | Rate in the sample | Decisions overall [95% CI] | Basis |
|---|---|---|---|
| Stage 1 S3 | 563/19,570 = 2.88% [2.65, 3.12] | **356,438 [328,547 – 386,620]** | measure/results/summary_raw.txt |
| Stage 2 S4 (additional) | 7 of 280 in the stratified sample + 3 of 130 in D/G/C1 | **about 155k [55k – 471k]** | gap/README.txt §4, §6 (C2a 62.7k + C2b 71.4k + D 16.9k + G 3.7k) |
| Total | | **about 511k [384k – 857k]** (conservative: sum of the interval endpoints), about 4.1% of the total | |

- S3 by class (extrapolated): B1 133k, B2 104k, C2a 33k, others (C2b, D, G, C1) 86k.
- The S4 target still includes unmeasured B 95, E 32, A 5 machines (about 84k machines extrapolated). S4 is the main reason the interval is wide. The pilot (S4 on about 20k machines) is expected to shrink the interval to about one third.
- All decided machines were also checked with certsim (218/218 from S3, 11/11 of the S4 type).

## 3. Cost and schedule

### 3.1 CPU (core-h)

| Item | Unit cost | Machines | core-h |
|---|---|---:|---:|
| decider S3 | 1.134 s/machine (mix of host_c 0.93 and host_b 1.27) | 12.39M | **3,900** |
| Coq S3 (t72 N=30 pa=all) | 4.56 core-s/machine (on the heavily loaded host_b) | 356k | **450** [380–540] |
| decider S4 | 6.0-7.0 s/machine (machines passing the filter) | about 2.44M | **4,100-4,700** |
| Coq S4 | about 33 core-s/machine (P0a: t72, host_c, measured on gap's 11 certificates) | about 155k | **1,500-2,000** (up to about 6,000 if S4 gives 470k machines) |
| Pilot (host_c) | | about 100k machines | about 80 |
| **Total** | | | **about 10,000-11,200** |

- GPU: 0.
- Expected memory (per process):
  - S3: RSS 2.1 GB with 4 threads.
  - S4: about 2.5 GB per thread (record limit 2 GB).
  - Coq S3: 0.72 GB/file. Coq S4: 0.72 GB/file (P0a: 5-6 lemmas/file).

### 3.2 Available resources
- **Until T0** (the task statement assumes 12/08-10; per SCHEDULE.md as of 12/01 17:50, option B's Coq finishes on the evening of 12/02):
  - Only host_c is used. At most 4 threads, one job with MemoryMax=8G.
  - host_a is not used. host_b is occupied by the bb7coq daemon.
- **From T0**:
  - host_a 32 threads, minus about 1-2 threads taken by M2-ext's GPU host threads. Its memory size has not been checked; check before starting.
  - host_b 32 threads. Of its 182 GB RAM about 86 GB is used by other processes, so M3 is limited to 80 GB.
  - Assuming HT efficiency 0.75, effectively about 46 cores.

### 3.3 wall-clock

| Stage | Amount | Resources | Duration |
|---|---:|---|---|
| Pilot | about 80 core-h | host_c 4 threads | about 20-24 h (P0-P5 below) |
| Early shards on host_c (optional) | remaining time until T0 | host_c 4 threads | about 7.5 h per shard (S3 + Coq). 10-15 shards (about 10% of the total) by T0 |
| Stage 1 | 4,350 core-h (minus what host_c did early) | host_a + host_b, about 46 cores | **about 4 days** (ideal 3 days) |
| Stage 2 | 5,600-6,700 core-h | host_a + host_b. For S4, RAM limits the parallelism (host_b about 30 jobs, host_a depends on RAM) | **about 5-6 days**. Overlapped with stage 1 per shard |
| Total | about 10-11k core-h | | **T0 + 9-10 days** |

### 3.4 Schedule (for T0 = 12/09; if T0 moves, shift everything by the same amount)

| Date | Work |
|---|---|
| 12/01 (done) | P0a: ran 11 large S4-type certificates (gap/runs/new_certs_1e9.certs, n0 5.2e7-2.8e8) through t72. **11/11 Qed, check errors 0**. Qed mean 32.5 s, max 84 s (n0 2.8e8; 103 s with coq_vm), peak RSS 0.72 GB/file, wall 33 core-s/machine. Results in `pilot/p0_t72big/` |
| 12/02 | P0b: `pilot/p0_mc100.sh` (does adding `--max-candidates 100` to S3 lose any decisions? host_c 4t, about 1.5 h). bbatch.py: automatic discarding of duplicate lines on `--resume`, and relative certs paths in index.tsv (items 3 and 4 of NEXT.md section 6) |
| After M2's ALL_DONE (12/02-) | When `residual_m2.txt.gz` arrives in `$WORK/tools_bb7/m2/data/` on host_c, pilot P1-P5 (host_c 4t, about 1 day) |
| After the pilot until T0 | Evaluate the gates (section 4). If they pass, run early shards 001- with S3 + Coq on host_c (4t) |
| T0 (12/09) | Check host_a's memory and that host_b's daemon has finished. Build lib on both hosts (they use OCaml 5.4.1, so the .vo files cannot be shared with host_c). Start the production driver (distributes shards to host_a and host_b; each shard runs S3 → Coq S3 → S4 → Coq S4) |
| T0 + 4 days (12/13) | Stage 1 complete. Around 356k machines through Qed |
| T0 + 9-10 days (12/18-19) | Stage 2 complete. Collect, check, aggregate. Delete the remote scratch |

- If the hosts are freed on 12/02-04 as in SCHEDULE.md, everything moves 5-7 days earlier and ends around 12/12-14.
- Option of renting CPU on Vast: one 192-vCPU-class machine would take about 2.5-3 days. This is a new rental and needs the user's approval. Not rented by default.

## 4. Pilot (one 100k shard, host_c)

The scripts are in `$WORK/tools_bb7/m3/bouncer/pilot/`. A 30-machine smoke test (`pilot/smoke/`) confirmed that all stages work: 12 machines decided in S3, Coq 12/12 OK, 0 check errors, certsim 12/12.

- `mkshard.sh LIST K NSHARD OUT`: builds a shard by stride splitting.
- `run_pilot.sh SHARD WORK [STAGE...]`: stages are s3 / coq3 / s4 / coq4 / xcheck / sum. Finished stages get a `.done` and are skipped on rerun. All heavy work runs inside `systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0`. At most 4 threads run at once (4 coqc processes in the case of coqc).
- `p0_mc100.sh`: P0b.
- `pilot_summary.py WORK`: prints the rate, Wilson CI, extrapolation to the whole list, time distribution, Coq totals, and certsim results.

### Commands
```bash
cd $WORK/tools_bb7/m3/bouncer/pilot
# P0b (~1.5 h): check the loss from --max-candidates 100. If the last line is ADOPT MC3=100, use it in production too
./p0_mc100.sh
# P1: build shard 000 (check the md5 of residual_m2 against residual_m2.info first)
./mkshard.sh $WORK/tools_bb7/m2/data/residual_m2.txt.gz 0 124 shard000.txt
# P2-P5: S3 (~6.5 h) → Coq S3 (~1 h) → S4 (~9 h) → Coq S4 (~2-4 h) → certsim → summary
MC3=0 nohup ./run_pilot.sh shard000.txt w000 > w000.nohup 2>&1 &     # MC3=100 if P0b says ADOPT
# monitoring (every 10 minutes): stage progress and whether the processes are alive
tail -3 w000/pilot.log; pgrep -x bouncer7 >/dev/null && echo bouncer7 alive; pgrep -x coqc | wc -l
# results
cat w000/summary.txt
```
- Fallback if the M2 residual list is not available yet: shard 0 of the pre-M2 holdout list (12.66M) can be measured instead. It includes the roughly 2% of machines decided by M2, so the rate comes out a little lower.

### Gates (conditions for going on to stage 1 and stage 2)
| # | Condition | If not met |
|---|---|---|
| G1 | The CI of the S3 rate overlaps the sample's [2.65, 3.12]% | If below 2%, look for shard bias or input differences |
| G2 | S3 mean ≤ 1.3 s/machine (host_c) | Redo the stage-1 schedule |
| G3 | Coq S3: FAILED 0 (if there are failures, find the cause with certsim and the extracted version), check errors 0, Closed only, peak RSS ≤ 1 GB, ≤ 5 core-s/machine | Stop stage 1 and investigate |
| G4 | certsim all pass | Stop stage 1 (the decider's soundness is in doubt) |
| G5 | S4 gain ≥ 0.5% (of the shard, about 500 machines/shard), and S4 decider plus Coq ≤ 250 core-s/decision | Drop stage 2, or restrict S4 to the C2/D classes |
| G6 | Coq S4: FAILED 0, peak RSS per lemma ≤ 2 GB (used for S4 certificates instead of the 1 GB condition), mean ≤ 60 s/machine | Use N=1 for stage-2 Coq or extend the timeout. Machines that get stuck in t72 go to coq_vm |

## 5. Risks
1. **S4 yield**: the interval is wide (55k-470k). The pilot checks it by running S4 on about 20k machines (G5).
2. **The tail of S4 Coq**: a machine with n0 2.8e8 took 84 s with t72 and 0.72 GB per file (P0a). Over the full set, certificates with n0 close to 1e9 may appear (since the time limit is 1e9). Handled by G6 and timeout 7200; stuck files are split in two and the machine is run alone.
3. **S4 RecordMemory cutoffs**: 24-28% of the machines passing the filter hit the 2 GB limit. Parallelism is set by RAM (2.5 GB per job). Raising the limit is expected to add little yield.
4. **Timing of resources**: T0 depends on when M2's Coq finishes (range 12/02-12/10). Before starting, check host_a's memory, host_b's other processes (86 GB), and coexistence with M2-ext on host_a.
5. **Shard bias**: the input list is in M2 batch order, so the stride split samples from the whole range. Contiguous ranges are not used.
6. **Operational risks**: duplicate lines from bbatch's `--resume` (they are detected by check), absolute paths in index.tsv, OCaml differences between hosts (build lib on each host). Fix items 3 and 4 of NEXT.md section 6 before production.
7. **Soundness**: check verifies the Coq statements and axioms for every lemma (statement shape, TM string, Closed, no Axioms). Even if the decider has a bug, it only fails in Coq; it never yields a false "non-halting". certsim is used as an early warning for the decider.
8. **Direction of estimation errors**: all unit costs are from the heavily loaded host_b, so an idle host may be 10-30% faster. The schedule is on the safe side.

## 6. After M3 (out of scope for this decision)
- Of the about 2.1M B-class machines not decided by S3, about 1.46M are bells. A bell decider ("bouncer of bouncers"-type certificate, the same shape as the Bell map in Bellv2.v) is to be the main topic of M4.
- PLAN's candidate 2 (rerunning Inductive with high parameters) and candidate 3 (CTL FAR) will be decided after measuring them on what M3 leaves.

## References
- port/README.txt, measure/README.txt + results/summary_raw.txt, coq_vm/README.txt, coq_lazy/README.txt, coq_batch/README.txt (including reviews R1-R4), gap/README.txt (including review), NEXT.md

## Review (2026-12-01, independent review of the M3-1a results and decision)

**Verdict: OK (no soundness issues; the GO decision is reasonable).** However, C1-C5 below need to be fixed, or the wording of the documents corrected, before production.
All work files are in `$WORK/tools_bb7/m3/review_m31a/`. Only host_c was used (at most 4 threads, each job in a MemoryMax=8G/4G scope); host_b and host_a were not touched.

### What was done
1. **Rebuild and re-decide with port**
   - Copied the `port/bouncer7` source and rebuilt it.
   - With stable rustc 1.100.0, rustc crashed with SIGSEGV (3 out of 3 times; same without sccache). It builds with nightly-2026-07-20 (C4).
   - Ran the equivalent of `run_tests.sh` with the rebuilt binary; everything passed:
     - The 971 known BB5 bouncers and 200k random BB5 machines all matched upstream.
     - halt 107 machines and ch300 gave DECIDED 0.
     - 4 of the 100 B1 machines became DECIDED.
   - Took 50 random machines from residual and 20 random machines from S3 DECIDED (fixed seed) and re-decided them with S3 settings (1e8 / 262144 / 512MB).
     - For 70/70 machines, result, dir, n0, n1, split, shifts, reason, records, candidates, sim_steps matched `measure/results/S3_all.tsv`.
     - 23 certificates (3 from the 50 random machines + 20) were byte-identical.
2. **Independent verification of certificates (20 + 11)**
   - Wrote `review_m31a/pyverify.py`, a direct Python rewrite from the Coq source of `verify_bouncer` in busycoq's `Bouncers.v` (the original nat-based definition). It shares no code with bouncer7, certsim, or BouncersVM*.
   - 20/20 random S3 DECIDED certificates gave `OK`. n0 ranged from 2.0e4 to 7.5e7, with both L and R.
   - All 3 tampered certificates were rejected (flipped dir: left_not_empty; n1−1: end_state; n0+7: left_not_empty).
   - In addition, the 11 S4-type certificates from P0a (n0 up to 2.8e8) gave 11/11 `OK`. All 11 machines were confirmed to be in residual.
3. **Coq recompilation (5 cases)**
   - Copied lib to `review_m31a/lib/` and built it from scratch (Rocq 8.20.1).
     - `Bouncers.v`, `TM.v`, and the other files from busycoq were identical (cmp) to busycoq/verify.
     - `BB72.v`, `Individual72.v`, `TC72.v` were identical to m1.
   - `Print Assumptions verify_bouncer_t72_correct` gave "Closed under the global context".
   - Built `rev5.v` with a self-written generator, without bbatch, containing 5 of the 20 cases above (n0 2.0e4 / 7.5e5 / 4.6e6 / 2.0e7 / 7.5e7, both L and R).
     - Result: 5/5 Qed, all 5 "Closed under the global context".
     - Qed 0.006 / 0.17 / 1.4 / 4.9 / 9.2 s, total wall 17 s, peak RSS 0.51 GB.
   - A certificate with n1 decreased by 1 also failed in Coq, with an eq_refl type error.
4. **Checking the numbers**
   - Recomputed from S3_all.tsv; everything matched:
     - 563/19,570 → 356,438 [328,547–386,620]
     - B1 210/3,100 (6.77%)
     - per-class extrapolation (133k / 104k / 33k / 86k)
   - 3,849/19,007 machines pass the S4 pre-filter (records ≥ 5000 and candidates ≤ 200), 2,436,817 extrapolated. The population sizes of gap's D/G strata (801 / 176) and the unmeasured B 95, E 32, A 5 also matched.
   - The S4 breakdown 62.7k + 71.4k + 16.9k + 3.7k = 154.7k, the total 511k [384k–857k], and 4.1% also matched.
   - The costs also matched:
     - 44 core-s/decision and 130-155 core-s/decision
     - total 10,030-11,220 core-h
     - 4,350/46 = 3.9 days, 10-11k/46 = 9.1-10.1 days
   - P0a was checked against `pilot/p0_t72big/r/`: ΣQed 357 s / 11 = 32.5 s, max 84.2 s, wall 361 s / 11 = 32.8 s, RSS 0.72 GB, as described.
5. **Pipeline checks**
   - The S4 filter in `run_pilot.sh` (awk $16 = records, $18 = candidates) matches bouncer7's output columns.
   - bbatch's coqc is not given -vos/-vok, so Qed is never skipped.
   - `bbatch check` exits 1 if there are errors or missing entries. pipefail and set -e are in effect, so in that case `.done` is not created.

### On soundness
- No hole leading to a false "non-halting" claim was found.
- The decider (bouncer7) only emits certificates; the final judgment is made by Coq's `verify_bouncer_t72_correct` (zero axioms).
- The statement is `~halts (TM_from_str "<the input string as is>") c0`. c0 is state A on a blank tape, and `---`/Z/H are treated as halt (None) on either side.
- Any chance that port decides a machine upstream would reject (widening from u16/u32 to u64, cycle_limit, max_candidates) only affects completeness. Nothing becomes a decision unless it passes Coq.

### Fixes and caveats
- **C1 (which instance the statement's `halts` refers to. Not a soundness issue, but needed before integration)**
  - In the batch lemmas, `halts`/`c0` resolve, by the later `Import Individual72 BouncersVMT72` winning, to those of the TM functor instance on the BouncersVM72 side.
  - `step` and `multistep` are Inductives inside the functor, so they are **not convertible** with `halts` on the Individual72 side. `exact` gives a type error.
  - The content is a separate copy of the same definition and is easily bridged by induction. Shown by `step_IV`/`multistep_IV`/`halts_IV` in `review_m31a/rev5.v`; `~halts` on the Individual72 side also went through, 5/5 Closed.
  - M1/M2 (TC72) have the same structure, so this is consistent with operations so far.
  - When combining everything for BB(7) into a single theorem, put this bridging lemma into lib.
- **C2 (wording fix)**
  - "The ceiling of what the verify_bouncer framework can capture is 4-5% of the total" is not a ceiling.
  - Line 5 of gap's §6 itself says each 10x increase of the time limit adds +1.25-1.35%, and that 1e10 is still expected to add around +1%.
  - The correct wording is "the expectation for time limits up to 1e9". The reason for setting aside B1's 50% condition (179/180 are bells) is valid, but calling it a ceiling must be corrected.
  - Also, the fact that conditions fixed in advance in PLAN were reinterpreted afterwards must be made explicit to the user, and their agreement obtained.
- **C3 (small inconsistency in the cost table. On the safe side, so little impact)**
  - Coq S4 comes to 33 core-s × 155k = 1,420 core-h, less than the table's 1,500-2,000.
  - "Up to about 6,000 if S4 gives 470k machines" also comes to 33 × 471k = 4,320.
  - If these values include a margin, say so.
  - Cost per S4 decision becomes about 300 core-s/decision when the yield is at the lower bound (55k), which trips G5 (250). It is good that G5 is designed to actually take effect.
- **C4 (build reproducibility)**
  - host_c's stable rustc 1.100.0 reproducibly crashes the bouncer7 release build with an LLVM SIGSEGV. The existing binary was built with the same rustc at 00:57.
  - The build with nightly-2026-07-20 gave the same results on all tests and on the 70 re-decided machines.
  - In production, deploy the existing binary (sha256 prefix e133c4e4c1312e92) as is to host_a and host_b. If it must be rebuilt, use `cargo +nightly-2026-07-20`. Write this in the README.
- **C5 (operations; recommended)**
  - `bbatch check` only checks agreement with the certificates; it does not check against the input shard.
  - When finalizing the decided list, add a one-line step confirming that the tm strings that were OK in Coq match the shard's input lines exactly (no normalization differences).
  - FAILED lemmas do not block `.done` by design (not a soundness issue). Always look at the count in the G3/G6 evaluation.

### Notes that do not affect the verdict
- The 50 re-decided machines averaged 1.57 s/machine (host_c, load about 7), comparable to the original measurement (1.75 s on the same 50 machines).
- On host_c, 2 coqc processes from another workflow were running. They were not touched.

## User approval (2026-12-02 01:10 JST)
- The user approved the reinterpretation of the pre-registered go/no-go criteria (review C2): the B1 >= 50% yield criterion was based on a wrong premise (bell machines), and the 2 s/machine Coq criterion is replaced by "Coq is not the bottleneck".
- The user approved the plan as revised in section R: stage 1 (S3) with bpf + split-patched bouncer7, about 1,350-1,500 core-h, about 38-43 h on host_a+host_b. It starts as soon as the bitpack switchover verification frees both hosts. Stage 2 (S4) is decided later via G5/G6; a Vast CPU rental for S4 needs separate approval.
