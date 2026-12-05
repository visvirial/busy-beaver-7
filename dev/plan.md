# BB(7) holdout attack plan (consolidated, critical review, 2026-11-30)

Based on these surveys: STATUS (`tools_bb7/status/`), DECIDERS (`tools_bb7/deciders/`), SAMPLE (`tools_bb7/sample/`).
Numbers are taken from the respective survey reports and from my own re-checks in chapter 0 below.

## 0. Cross-check results (contradictions and re-checks)

### What I re-checked myself on 2026-11-30 (host_a)

- **Rebuilding the official list**: following the procedure of STATUS's `rebuild_current_list.sh`, I re-downloaded the 4 public files from Drive and rebuilt the list.
  - 15,743,264 version − finlay's solved infinite / halting + novel 6,758 = **12,662,080 lines**.
  - The md5 is `6e1eb8b1729e4274a9e985a377261814`, matching the value in STATUS.
- **The SAMPLE results hold for the official list**:
  - All 20,000 machines of sample20k are in the official list. Overlap with finlay's solved set is 0.
  - All 253 long-period translated cyclers are in the official list (breakdown in ext758.tsv: TCYC 252, CYC 1).
  - All 48 machines decided by existing deciders are also in the official list (breakdown: cps 41, rwl 5, cps+mcps+ng+rwl 2).
  - 1 machine was decided by both Lin and a decider.
  - So the yields of 1.265% and 0.80% can be taken as values for "the current 12,662,080 machines".
- **The 131 machines jeff87654 proved in Coq**: overlap with sample20k is 0. At 131/12.66M, no overlap is expected at this sample size.

### Contradictions between surveys and caveats

1. **"No complete list has been published since Stage 5" (SAMPLE) contradicts "there is a 15,743,264 version" (STATUS).**
   - STATUS is right. Starting from `7x2_holdouts_15743264` on Drive reproduces the official count exactly.
   - SAMPLE's reconstruction (12,651,915 machines, 10,165 fewer than official) was obtained by subtracting from Stage 5 and is less accurate.
   - However, the whole sample was contained in the official list, so the effect on the statistics is negligible.
   - **From now on, the 12,662,080 version built the STATUS way is the reference.**
2. **Location of the list on host_a**: STATUS reports that it left `host_a:$SCRATCH/bb7/status/bb7_holdouts_12662080.txt.gz`, but SAMPLE's cleanup deleted all of `bb7/`, so it no longer exists.
   - Regeneration with `tools_bb7/status/scripts/rebuild_current_list.sh` takes a few minutes (download about 130 MB).
   - The `bb7/check/` directory made for this check was also deleted.
3. **The yield of FAR RWL_mod does not agree between surveys.**
   - DECIDERS: 3/1000 and 8/1000 (0.3–0.8%).
   - SAMPLE: rwl newly decided 7 of 6000 machines (0.12%).
   - The sample DECIDERS used comes from thomasreus-bb, and it is unknown which version of the list it is. Most likely the 15.74M version before removing finlay's part.
   - **The SAMPLE values (0.80% overall, of which RWL 0.12%) are adopted.**
4. **Number of CPU threads**: the task text says "~60 CPU threads", but the permitted allocation is host_a 12, host_b 8 jobs, host_c 1, **about 21 threads in total**. The estimates below use this allocation.
5. **About "0 halting"**: 0/20000 halt within 1e8 steps. This is expected, since David SG simulated directly on GPU up to 1e12 steps and removed the halters. There is no point redoing direct simulation.
6. **David SG's 66,136 TNF children (74,554 in TMBR)**: outside the official list, and the community is filtering them right now. Working on them would duplicate effort.

## 1. Is a mass decider attack useful now?

**Useful. But avoid "rerunning existing deciders with different parameters".**

- **What would duplicate work**
  - CPS / MitM_CTL / FAR's CPS_LRU and RWL_mod sweeps: Ducharme and Terry have spent over 200,000 core-h in total.
  - Inductive (exploop/arithseq): done by finlay with 29,000 core-h.
  - Direct simulation for halting: done by David SG up to 1e12 steps.
  - Filtering David SG's children: in progress.
  - Our sweep of 303 settings gained only 0.80%, and running it on everything would take about 6,700 core-h (about 13 days on 21 threads). Poor cost-effectiveness.
- **What is open**
  - **(a) Long-budget translated cycler / cycler decision.** TCs with preperiod ≥ 2^24 steps are 1.265% (95% CI 1.12–1.43%), expected to be about 160,000 machines overall.
    - The TC decider used in mxdys's enumeration goes only up to 30,000 steps, and the BB6 Coq pipeline only up to 1e6 steps, so these do not catch them.
    - The wiki records also show no sign of Lin decisions run beyond 1e8 steps.
  - **(b) Coq-verified decisions.** The community's "decided" is the raw output of unverified C++/Python, and there is no effort to certify all of BB(7) in Coq (the only exception is jeff87654's 131 machines).
  - **(c) Decider families not yet applied.** The wiki has no record of applying the following. Whether they really have not been run is unknown (Discord has not been read).
    - Bouncers (mei's Rust implementation, with Coq certificates)
    - Halting Segment
    - MITMDFA certificate search (our dfagpu)
    - RRBA / RWLAcc
- **Risk**: since Discord has not been read, it cannot be ruled out that someone is already working on (a). Before running everything, the user should ideally check on Discord. External posts or inquiries are out of scope for this task and were not made.

## 2. Deciders to implement on GPU, and their order

Assumptions:
- The measured GPU rate is 7–12e10 step/s. This is for a single TM run on many cases; batches mixing different TMs are not measured.
- CPU is 253M step/s per thread (bb7sim.c), with 21 threads available.

| Order | decider | Yield on the sample | Development cost | Run time for all 12.66M (RTX 3080) | Same (21 CPU threads) |
|---|---|---|---|---|---|
| 1 | **Long-budget Lin recurrence (TC and cycler)**: reuse gpusub, one TM per thread. Fixed tape window; TMs that run off it are dropped | **1.265%** (about 160,000 machines). This is measured only on the 3.8% subset that is neither sqrt-type nor log-type; sqrt/log types are not investigated, so there may be more | Small to medium (2–4 days). The key part is saving and comparing record points (configs at the time a new edge is reached) | 2^28 steps for everything is about 3.4e15 steps, 8–14 h. Classify at 1e8 steps and run 2^28 steps only on the ~480,000 non-sqrt machines: 4–6 h total | Classification at 1e8 steps: 1,389 core-h, about 66 h. 2^28 steps for non-sqrt: 3.1 s × 480,000 = 413 core-h, about 20 h |
| 2 | **Closure check of fixed DFAs (MITMDFA / FAR)**: reuse dfagpu, generate DFA candidates on the CPU side | unknown. Never tried on BB(7). Measure on the sample first | Medium (dfagpu exists, but a 7-state version and a DFA candidate generator are needed) | From dfagpu's measured 5.5e8 configs/s, guessed at a few hours per candidate for everything (not measured) | 240–330 times slower, not realistic |
| 3 | **Halting Segment** (bitmap BFS, one TM per block) | unknown (no record of application to BB(7)) | Medium | Cannot be estimated. Measure on the sample | — |
| 4 | **GPU port of CPS_LRU / RWL_mod** | 0.80% (existing 303 settings; of which cps 0.72%) | **Large**. Variable-size sets have to be rewritten as fixed-capacity hashes | Assuming 20–100x, about 70–340 h | About 6,700 core-h, about 13 days |
| 5 | n-gram CPS (fixed n) | Small (existing sweeps have mostly exhausted it) | Small | Little advantage on GPU | 0.1 ms/machine, so even 12.66M machines take a few minutes on 21 threads |

Not suited to GPU: Bouncers, RepWL, Inductive, RRBA, MITMWFAR. These stay on CPU (Bouncers is worth trying with mei's implementation on CPU).

**Conclusion**: 1 has top priority. CPU could also run everything in 1–4 days, but GPU takes half a day, and extending to sqrt/log types (longer budgets) is only realistic on GPU.
2 and 3 are decided after measuring their yields on the sample. 4 is skipped due to poor cost-effectiveness.

## 3. Certifying the results

- **The form the community accepts** (as far as can be read from the wiki's Stage tables):
  - Put a list of solved TMs (one 48-character TM string per line) on Drive or similar.
  - State the decider names, parameters, code, and core-h used.
  - Independent verification is not required.
  - The policy on Coq proofs (jeff87654's 131 machines have not yet been removed from the list) is unknown.
- **Our policy (3 stages)**:
  1. **Output with certificates.** For TC/cycler, output (t0, period p, shift d, direction) per TM, in a form anyone can reproduce with an independent checker of a few dozen lines (like verify_lin.py). The 253 machines have already been independently re-verified in Python, with 0 bad.
  2. **Verify in Coq.** Use busycoq's TC.v (TC_state) / CTL.v (solve_cert of MitM_CTL and FAR; output by the C++ TM/main.cpp), reusing the structure of Enumerate62.v for BB7.
     - Concern: long-period TCs have preperiods ≥ 1.7e7 steps and periods up to 1.3e8 steps. Simulating them directly inside Coq is expensive; not measured.
     - There are 3 options. Measure at small scale first and decide.
       - Run directly with native_compute.
       - Write an accelerated TC lemma with a macro-ized tape.
       - Include the preperiod part in the certificate as "the config at time t0", so Coq only checks "that config is reached in t0 steps" and "periodicity" (the former still needs simulation).
  3. DFA certificates of MITMDFA / FAR can probably be checked directly with CTL.v (not yet demonstrated for 7 states). Finding them on GPU and verifying them in Coq is the cleanest division of labor.
- Whether to publish is the user's decision.

## 4. First milestone (M1: gpulin prototype and benchmark on the sample)

**Goal**: build a GPU version of long-budget Lin recurrence, reproduce SAMPLE's results on sample20k, then measure speed and additional yield.

1. **Implementation** (host_a, `tools_bb7/gpulin/`)
   - Based on gpusub, write a batch kernel that puts different TMs one per thread.
   - Tape window 2^16–2^18 cells; DROP when the edge is crossed.
   - Lin decision: take record points in intervals that split the budget every 2^k steps, and detect translated cycles and cyclers.
   - Output one line per machine: `TM  status  t0  p  d`.
2. **Correctness check**
   - Run sample20k for 2^28 steps; check with verify_lin.py and bb7sim.c that **all 253 machines of ext758 are detected** and that there are 0 false positives.
   - Check that the 505 machines judged non-cycler by the CPU Lin decider are also non-cycler on GPU.
3. **Benchmark**
   - Measure the effective step/s on batches mixing different TMs (expected 5e10 or more).
   - Record the ratio to bb7sim.c (253M step/s/thread), the DROP rate, and the time for 20k machines (expected about 1–3 min at 2^28 steps).
4. **New yield**: also apply 2^28–2^30-step Lin decisions to the sqrt/log types of the sample (about 86%, 17,180 machines) and measure how much is added to 1.265%.
5. **Feasibility of Coq certification**: choose 10 of the 253 machines with the smallest preperiod and period, prove them with busycoq's TC.v, and measure how time relates to the period (Coq 8.20 on host_a).
6. **Success criteria and next stage**
   - If 253/253 are detected with 0 false positives and 5e10 step/s or more is reached, run everything (M2).
   - M2 procedure: regenerate the 12,662,080 version on host_a with rebuild_current_list.sh → classify at 1e8 steps → Lin decision at 2^28 steps → output the solved list and certificates, and verify them independently on CPU.
   - The M2 estimate is 4–14 h on GPU. Give the expected finish time at the start and monitor by PID.
   - In parallel (at the same time as M2), on CPU, measure the yields of MITMDFA and Halting Segment on the sample (input for M3 decisions).

## Appendix: deleted remote data and how to get it again

- `host_a:$SCRATCH/bb7/check/` (4 zips from Drive and the rebuilt cur.txt, about 1.4 GB in total) was deleted after the check.
- To get it again, run `tools_bb7/status/scripts/rebuild_current_list.sh` in any directory on host_a. The Drive ids are in the script, and the result can be verified by md5.
- Deletions by the other surveys: the STATUS gz and SAMPLE's working data (host_a 1.5 GB, host_b 537 MB) were deleted by SAMPLE. DECIDERS's 5.6 MB was deleted by DECIDERS.
