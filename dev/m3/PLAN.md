# M3 plan: the next decider to apply to the BB(7) holdouts after M2 (2026-11-30)

Based on the following 3 surveys:
- EMPIRICAL (`m3/empirical/`): classified by behavior the 19,570 machines of sample20k that M1/M2 leave undecided.
- EXISTING DECIDERS (`m3/deciders/`): listed the deciders already applied to BB(7) and those not yet applied.
- COQ FEASIBILITY (`m3/coq/`): checked whether busycoq's deciders can be used with 7 states.

In addition to these 3, `busycoq/verify/Bouncers.v`, `BinaryCounter.v`, and `Extraction.v` were read and checked directly (section 1).

Assumptions for the extrapolation:
- The population is what remains after M2 ≈ 12,662,080 × 19,570/20,000 = **12.39M machines**.
- CIs are Wilson 95% and include only the statistical error of the sample. The actual yield of the deciders is unmeasured, and that accounts for most of the uncertainty.

---

## 0. Conclusion

| Rank | Candidate | Target classes | Expected decisions (overall) | Implementation effort | Compute cost | Coq |
|---|---|---|---|---|---|---|
| **1** | **Bouncer certificate generator (own) + busycoq `Bouncers.v`'s `verify_bouncer`** | exact bouncers (B1+B2). Part of C2a too | **1.3M-2.2M** (rough median 1.7M, 10-18% of the remainder) | medium (4-7 person-days) | CPU about 0.4-1.5k core-h (no GPU needed) | ◎ just pass certificates to the existing verifier |
| 2 | **High-parameter rerun** of the Inductive decider (Coq extraction), on a narrowed target | the C1/C2b/E1/F classes left after M3-1 | 0.1M-0.8M (**mostly unknown**; measured in M3-2a) | small (1-2 person-days) | heavy. On everything it would be on the order of 1e5 core-h, so narrowing is required | ◎ already-extracted binary (same trust base as finlay's run) |
| 3 | CTLDecider FAR (BB7 build of ccz181078's `main.cpp` → `to_coq` → CTL72 Qed) | the remainder solvable by CPS_LRU / RWL_mod | about 0.07M-0.13M | almost 0 (the pipeline already exists) | about 6,700 core-h (CPU). Not worth it unless the settings are narrowed or it is moved to GPU | ◎ 48/48 Qed done |

**Approach**
- The core of M3 is candidate 1 (Bouncers).
- Candidates 2 and 3 proceed in stages on what candidate 1 leaves: "measure yield and time on a sample, then decide go/no-go".
- Binary counters (F1, about 2.1M machines) are the largest untouched block, but busycoq has no decider for them. They are treated separately as an M4 research topic (section 4).

---

## 1. Checking the premises (what was verified directly)

- **`Bouncers.v` is a certificate checker; it does not search.**
  - The core is the pair `verify_bouncer tm d n0 n1 split shifts : bool` and `verify_bouncer_correct : ... = true -> ~ halts tm c0`.
  - Verification flow:
    1. Check that the configuration after simulating n0 steps is `[] {{0}} r`. This means "at the edge on side d, with everything outside blank".
    2. Split that r with `split` into a sequence t0 of `Repeat`/`Symbol` segments.
    3. Check that advancing n1 macro steps using the shift rules given by `shifts` returns to the same state, with the tape satisfying `subsumes t1 t0`.
  - **Certificates are small**: (d, n0, n1, split, shifts).
  - **Numbers are handled as nat (unary).** When n0 exceeds 1e7, Coq's vm may take a lot of memory and time (covered under risks).
  - It is a functor `Bouncers (Ctx)`, so the COQ survey already confirmed that it compiles with BB72 passed in via `Basic72.v`.
  - `Extraction.v` extracts `verify_bouncer` and `verify_backwards` to OCaml (for BB52). Swapping in BB72 gives fast mass screening.
- **`BinaryCounter.v` / `BinaryCounterFull.v` are libraries for individual proofs on top of `Individual62`, not deciders.** busycoq has no general-purpose decider for F1 (binary counters).
- **The current list is what remains after finlay's Inductive (maxT 1e5, arithseq, 60 s).**
  - So rerunning Inductive with the same parameters only picks up the timeouts (1.2%).
  - Inductive has an acceleration layer for bouncer rules. Even so, 1.96M B1 machines remain, so **the remaining bouncers are "not caught by Inductive at maxT 1e5"**, i.e. high-parameter bouncers with a long start-up or a long single sweep (consistent with racheline's "high-parameter bouncers"). This is the biggest risk for candidate 1.

---

## 2. Details per candidate

### Candidate 1 (core of M3): own bouncer certificate generator `bcert` + `verify_bouncer` (BB72)

**Target classes**
- B1 exact bouncers (QUAD and shape match): 3,100/19,570 = 15.84% [15.34, 16.36]. **1.96M** overall [1.90, 2.03].
- B2 (QUAD but shape mismatch): 3.21% [2.98, 3.47]. **0.40M** overall [0.37, 0.43]. Includes genuine bouncers dropped because of the limits of the greedy collapse.
- As a side effect, part of C2a (bouncers whose sweep time fluctuates, 0.82M), only where the fluctuation can be absorbed by segment repetition.

**Expected decisions**
- Assuming 60-95% of B1, 20-70% of B2, 0-20% of C2a gives **1.3M-2.2M** (10-18% of the remainder).
- The yield coefficients are unfounded placeholders, to be replaced by measurements in M3-1a.
- BackwardsReasoning (`verify_backwards`, already extracted) is also run in the same pass. The expected gain is small (under a few % in BB5/6 experience).

**Implementation**
1. **`bcert.c`**: a certificate generator based on `empirical/behav.c` (3-5 person-days).
   - Uses the existing record event sequence (time and state of each first visit to a new cell on each side) and the QUAD classification.
   - Direction d is the QUAD side where the outside of the edge is blank.
   - Take two "records reaching the edge in the same state" P periods apart. The first arrival time is n0, and the interval up to the second is the basis for n1.
   - Split the tape r at time n0, using the difference between the two times, into "growing repeated words" and "fixed Symbols". This is the split.
   - Record as shift rules the parts of the interval where the head crosses a repeated word in a fixed direction. This is shifts, and n1 is counted in macro steps.
   - Try several candidates (n0, P, split) and take the first one for which the OCaml `verify_bouncer` returns true. The algorithm of meithecatte's BB5 Rust implementation (`beaver`) is only used as a reference, not ported: its State enum is fixed to A-E and its DB uses a 30-byte format, so adapting it would be costly.
2. **`Bouncers72` and extraction** (1 person-day).
   - Put a copy of `Extraction.v` with BB52 replaced by BB72 in `m3/bouncer/`, and extract `verify_bouncer`, `verify_backwards`, `verify_tcycler`.
   - Add a TM string parser and certificate reader to make the fast screener `bver`.
3. **Coq certification** (1 person-day). Reuse M1's TC.v pipeline (gen.sh style).
   - Create one .v file per 1,000 machines and prove `verify_bouncer_correct` with vm_compute.
   - Finally check `Print Assumptions`.

**Compute cost (our machines)**
- **Search**: behav.c processed 19,570 machines at 1e8 steps in about 2.2 CPU-h (about 0.4 CPU-s/machine).
  - All 12.39M machines at 1e8 steps would be about 1.4k core-h, about 1 day with host_a's 32 threads and host_b's 32 threads.
  - A first pass cut off at 1e7 steps is expected to bring this down to a few hundred core-h. The exact value is measured in M3-1a.
  - No GPU needed. A gpulin-style GPU port is considered only if the CPU version is slow.
- **Coq**: the cost per machine depends on the sizes of n0 and n1 and has not been measured. Assuming 0.5 s/machine, 2M machines would be about 280 core-h, about 1 day on host_b. RSS is expected to be similar to CTL72 (about 0.75 GB/process).

**Risks**
- **R1 (largest): the remaining bouncers are high-parameter.**
  - n0 (start-up) or the length of one period is 1e6-1e8 steps.
  - The nat-based `cmultistep n0` may be heavy in Coq's vm.
  - The first countermeasure is to shrink n0 to "the point where the period first becomes fixed".
  - If still heavy, do a small rework rewriting the same verifier in an N (binary) version as Bouncers72N. This involves reworking the soundness proof.
- **R2**: B1's "shape match" is judged on skeletons with w^k (|w|≤64) collapsed. So it may not match the strict syntactic inclusion that `subsumes` requires, e.g. when the phase of a repeated word shifts, or when intermediate states during a sweep are irregular.
- **R3**: if the shift rule estimate is wrong, the result is false. But no misjudgment occurs: Coq guarantees soundness, so the only risk is lower yield.
- **R4**: C1 (bouncer + counter composites) cannot in principle be captured by `verify_bouncer`. Treated as out of scope.

**First milestone M3-1a (host_c ≤4 / host_b ≤4 threads, by 12/05)**
1. Known-answer positives: take a few dozen machines classified as bouncers in BB5 from bbchallenge's public list. Add unreachable F/G states to make them 7-state (same approach as Sanity72 in the COQ survey), and check that `bcert` → `bver` → Coq Qed all pass.
2. Known-answer negatives: include the 20 HALT machines of the sample and M1's 410 TC machines. Check that none of the 20 HALT machines becomes true. TC machines becoming true is still sound, but record the count.
3. Apply to the sample's 3,100 B1, 629 B2, and 1,290 C2a machines and measure:
   - yield per class (with Wilson CI)
   - distribution of n0, n1, and certificate size
   - search CPU seconds per machine
4. Pick 200 of the machines that became true and run them through Qed with Coq's vm, measuring seconds and RSS per machine. Always include the top 10% by n0.
5. **go/no-go**
   - If both of the following hold, search everything after host_a is free (12/05-). Run Coq after host_b is free (12/10-).
     - B1 yield ≥ 50% (expected ≥ 1M machines overall).
     - Coq cost ≤ 2 s/machine.
   - If not, first do the countermeasures for R1 and R2 (N-version verifier, stronger split search).

Deliverables go in `m3/bouncer/`: `bcert.c`, `Bouncers72.v`, `Extraction72.v`, `bver/`, `results/`, `README.txt`.

---

### Candidate 2: high-parameter rerun of Inductive (OCaml extraction of `verify/Inductive_inf.v`) on a narrowed target

**Target**
- The regular sweepers and counters left after M3-1: C1 1.88M, C2b 1.21M, E1 1.19M, F1/F2 4.0M.
- Inductive's nested repeater, exploop, arithseq, and bouncer rule layers may work here.

**Expected decisions**
- In finlay's tests on 15.7M machines, raising maxT 1e4→2.5e4→1e5 raised the removal rate 15.8→17.7→19.4%. Each 4x of maxT gives about +1.7pp.
- If the same slope continues, maxT 1e6 gives a few % of the input. Expected **0.1M-0.8M**, but with no measurements the uncertainty is very large.
- Changing `--block-size` and extending the timeout (to pick up the 1.2% cut off at 60 s with maxT 1e5) have not been tried and may add more.

**Implementation**
- Almost nothing (1-2 person-days). `Inductive_inf` is BBinf (any number of states), and its CLI has `--maxT`, `--exploop`, `--arithseq`, `--block-size`.
- Just build the OCaml native binary with busycoq's `make decider` and write a job distribution script.

**Compute cost**
- **Not feasible on everything.** finlay's maxT 1e5 run took 2.9e4 core-h. maxT 1e6 would be ×5-10, i.e. 1.5e5-3e5 core-h, 3-6 months on our ~64 threads.
- Narrow the target by class and cut with a per-machine timeout to stay within a **total budget of 5k core-h**.

**Coq certification**
- It is the output of an extracted decider, so it can be called "Coq-derived" on the same trust base as finlay's run (extraction, OCaml, Int63).
- If a strict Qed is needed, prove individually with the vm of `Inductive72` (T=1e5 in the COQ survey, 35-125 s/machine). It is heavy, so only for decided machines.

**Risks**
- Both the yield and the time per machine are unknown. At high maxT, timeouts increase.
- The decided set may overlap with candidate 1's. So it comes after candidate 1.

**Milestone M3-2a**
1. Take 1,000 machines from the rest of the sample by stratified sampling, 200 each from C1/C2b/E1/F1/F2. Exclude machines decided in M3-1a.
2. Run the following 3 settings and report "decisions / core-h" per class:
   - maxT 3e5
   - maxT 1e6
   - maxT 1e5 + `--block-size 2,3` + timeout 300 s
3. As known answers, take 100 machines from finlay's solved set and check that the same binary gives true (reproducibility check).
4. Only send to production the classes with ≤ 0.02 core-h per decision that yield ≥ 200k machines within 5k core-h.

---

### Candidate 3: run CTLDecider FAR (CPS_LRU / RWL_mod) with Coq proofs

**Target**
- The remainder solvable with strong FAR CPS_LRU / RWL_mod settings.
- In the COQ survey, 48 machines of the sample, 0.80%. Overall **about 0.07M-0.13M** (CI 0.6-1.06% with a denominator of about 6,000).

**Implementation**
- Almost nothing. Build ccz181078's `main.cpp` with `#define BB7`, decide with `exec`, and output with `to_coq`. Proofs go through CTL72.v (48/48 Qed done).
- Add the logic "if Coq gives false, retry with maxT ×10" (needed for 19 of 271 pairs).

**Compute cost**
- Search is about 1.9 CPU-s/machine, about 6,700 core-h for everything. That works out to about 4 core-min per decided machine, far less efficient than candidates 1 and 2.
- Coq is cheap at 0.01-2.7 s/machine.

**Decision**
- On what remains after M3-1 and M3-2, first narrow the settings space on a sample (M3-3a).
- Run only the top 3 settings that actually decided machines, and proceed if the budget can be kept to ≤ 1,000 core-h.
- No GPU port of our own (David SG's GPU version reported "very few solves").

**Risks**
- Andrew's Stage 6/7 already harvested FAR heavily. The yield on the remainder is likely to be below the sample's 0.8%.

**Milestone M3-3a**
1. Take 3,000 machines from the sample remaining after M3-1a and M3-2a.
2. Run the top settings of CPS_LRU_FAR / RWL_mod_FAR and report decisions and CPU seconds per setting.
3. Run Qed with CTL72 on every decided machine.

---

## 3. What not to do

| Not doing | Reason |
|---|---|
| A high-parameter sweep with NGramCPS / CPS_LRU / RWL_mod (non-FAR) | Andrew's high parameters (LRUH 32-48, n 4-15, maxT 1e6) gave 0 machines; finlay's maxT 1e6 RWL test gave 0.01%. Exhausted |
| Applying weak Enumerate62-style CTL settings one by one | 0/32 on 32 sample machines |
| Rerunning Inductive with the same parameters as finlay | The current list is itself its output. Only the timeouts can be gained |
| Applying Inductive maxT 1e6 to everything | Expected 1.5e5-3e5 core-h, unrealistic on our machines. Candidate 2 presupposes narrowing |
| MITMWFAR / WFAR | busycoq has no verifier (the Coq-BB5 one is fixed to 5 states). 1.8% on 1,000 machines, "took too long" |
| Giant halter search (Quick_Sim, direct GPU sim, UBRRBA) | Ligocki and David SG are doing it. Few halters remain (0.04% in the sample). The ~107 machines missed and picked up by M2 are about the limit |
| A dedicated decider for wide cyclers beyond SPANMAX | Only 79 machines in the sample (G 1.6%). No large block exists |
| chaotic (D2 2.4%), Z (bounded 0.08%) | Small, and no method works. For Z, individual handling with a larger Lin budget is enough |
| Halting Segment | busycoq has no Coq version and there is no BB(7) track record |
| Hand-written Coq proofs per machine (jeff87654 style) | Meaningless at the scale of 12M machines |
| Porting meithecatte's Rust `beaver` to BB7 | Reworking the State enum and DB format is moderately heavy. Our own `bcert` (based on behav.c) is faster |

---

## 4. After M3 (only recorded as M4 research candidates)

- **Binary counters (F1), 2.12M** [2.06, 2.19]: GEO a=2 dominates.
  - busycoq only has `BinaryCounter.v` / `BinaryCounterFull.v` (individual proof libraries).
  - A new decider would have to be written in Coq that "detects d0/d1 digit words and carry sweeps and applies the BinaryCounter lemmas automatically", a multi-week effort.
  - The individual proofs `CounterClass*`, `SBC*`, `IndSBC` can serve as templates.
- **C1 (bouncer + counter composites), 1.88M**: RRBA / RWLAcc / LongAcc (busycoq functors with a track record on BB(6)) may work on bell-eats-counter and sync bi-counters.
  - In the COQ survey RWLAcc72 got 0 of 8 machines.
  - Try on 200 machines from C1, in the same framework as M3-2a.

---

## 5. Schedule and compute resources

| Period | Resources | Work |
|---|---|---|
| until 12/05 | host_c ≤4, host_b ≤4 (host_a is in use by M2; do not touch) | M3-1a (build `bcert` and `bver`, known-answer checks and yield measurement on the sample, Coq on 200 machines) |
| 12/05- | host_a 32 threads (no GPU needed) | In parallel with M2 post-processing, regenerate the current list with `status/scripts/rebuild_current_list.sh`. Full M3-1 search (about 1 day) |
| 12/10- | host_b 32 threads | Bulk Coq certification for M3-1 (a few hundred core-h). M3-2a measurements |
| mid-December- | host_a / host_b | M3-2 production (budget ≤5k core-h). M3-3a |

**Operating rules**
- Run heavy work with `systemd-run --user --scope -p MemoryMax=... -p MemorySwapMax=0`.
- Monitor with `pgrep -x`, and use `-n` for ssh inside loops.
- Delete the remote scratch when done.
- Collect deliverables into `tools_bb7/m3/<subdir>/`.

---

## Review (2026-12-01, adversarial review)

**Verdict: NEEDS FIX.** Making candidate 1 (bouncers) the core of M3 is reasonable. However, "just pass certificates to the existing verifier (Coq ◎)" is **wrong**, and the effort, Coq cost, and schedule estimates must be fixed. Experiments are in `m3/review/` (README.txt) (host_c, 1 thread, a few minutes each).

### Serious errors

1. **`Bouncers.v`'s `verify_bouncer` cannot reach Qed with vm_compute (exponential time).**
   - `cmultistep` (Compute.v, a `Program Fixpoint` returning a sig type) is exponential in the number of steps under vm_compute. Measured (B1 example `1RB0RC_0LC0LE_...`): 10 steps 0.18 s, 12 steps 1.1 s, 14 steps 8.1 s, 16 steps 74 s, 50 steps cut off at 60 s. About 2.8x per step; it looks like strict evaluation recomputes the proof terms that Program attaches.
   - `split_tape` (0.001/0.006/2.05 s for 5/10/20 segments) and `grab_tail` (over 190 s at k=20), also written with Program, are exponential too. `subsumes` and `submultistep` are fine.
   - Evaluating with `lazy` makes it linear, but slow and heavy: 1e4 steps 0.27 s, 1e5 steps eval 2.5 s + Qed 2.3 s, **peak RSS 2.1 GB** (TC.v under vm does 2-3e6 steps/s, so about 50x slower). lazy is realistic only up to n0 of about 1e5; 1e6 is expected to be impossible memory-wise.
   - The COQ survey only checked that Basic72 **compiles**; it was never evaluated. busycoq's use on BB5 is via OCaml extraction (`Extraction.v` → verify binary; the proof terms are erased), and does not assume an in-kernel Qed.
   - **Countermeasures (choose one)**
     - (a) Build `Bouncers72v`, rewritten for vm. Leave the simulation up to n0 to TC.v's `multistep` (N, fast under vm, proven in M1/M2), then convert to ctape. Replace `split_tape`, `grab_tail`, `strip_sym_prefix` with plain Fixpoints returning option plus soundness lemmas. The proofs of `steps`, `subsumes`, `try_shift_rule` can mostly be reused. **An extra 2-4 person-days of Coq**.
     - (b) Lower the trust base to "the extracted OCaml `verify_bouncer`" (on par with finlay's Inductive). Small effort, but a lower standard than M1/M2's "Qed for everything".
   - So the table's "Coq ◎ just pass certificates to the existing verifier" should become "○ needs a rebuilt vm version (2-4 person-days), or extraction trust". The total effort should go from **4-7 person-days → 5-9 person-days** (reflecting item 2 below).
   - The placeholder Coq cost "0.5 s/machine, RSS 0.75 GB" has no basis. With (a), a rough guide is n0 steps ÷ 2-3e6 steps/s + the symbolic part. The total cannot be fixed until the n0 distribution is known. Change item 4 of M3-1a to "build (a), then measure", and judge the go/no-go "Coq 2 s/machine" with this version.

2. **There is almost no need to write our own certificate generator. busycoq/beaver's (meithecatte's Rust) `decider/bouncers.rs` is exactly a generator of certificates for `verify_bouncer`.**
   - Its Cert is `dir, run_steps(=n0), cycle_steps(=n1), tape_split(wall, repeater), shifts`, in one-to-one correspondence with `verify_bouncer`'s arguments.
   - The changes for 7 states are small: add F/G to the `State` enum (it is an EnumMap, so generic), replace the 30-byte DB reader with a TM string parser, raise `TIME_LIMIT=250000` and `SPACE_LIMIT=1024`. bouncers.rs (925 lines) handles State generically.
   - The judgment "porting is costly" is backwards: **porting is about 1 person-day; writing bcert is 3-5 person-days**. The algorithms that find the certificate's split and shifts (find_progressions, split_tapes, align) are exactly the hard part, and they are already implemented. Run M3-1a first with the beaver port, and fill in only what is missing (long start-up, many segments) with information from behav.c.

### Checking numbers and sources

- B1 3,100, B2 629, C2a 1,290 machines, each CI, the extrapolations (1.96M, 0.40M, 0.82M), and the population 12.39M match `empirical/summary.txt`.
- The upper bound of the expected decisions: 0.95×1.96 + 0.7×0.40 + 0.2×0.82 = **2.30M (18.6%)**, not 2.2M (a small error). However the coefficients are unfounded placeholders and, as explained below, biased toward the optimistic side.
- The 1.4k core-h for search (0.405 s/machine × 12.39M) is arithmetically correct. But it is only the cost of behav.c's classification, and does not include the re-simulation to try certificate candidates or the OCaml verify (extraction's nat stays Peano; `cmultistep` is not tail-recursive, so the depth is n0; with OCaml 5.4 the stack can grow, but it is slow).
- **In 83% of B1 (2,560/3,100), all repeated words on the final tape have length ≤ 8** (counted from the skeleton in `classes_residual.tsv`). That word length is expressible with Inductive's default `max_repeater_len=8`, yet Inductive did not decide them. On the other hand, **27% (830 machines) have 10 or more repeated blocks**, so many are multi-segment bouncers. This does not contradict the hypothesis "the remainder is high-parameter", but this set slipped through **both** Ligocki's Enumerate.py (Stage 1/4/6, block-mult up to 21, max-loops 1M; its proof system can prove many bouncers) and Inductive, so the B1 yield of 60-95% is seen as optimistic. The plan does not count Enumerate.py as an already-applied decider that works on bouncers.
- finlay's "maxT 1e4→2.5e4→1e5 gives 15.8→17.7→19.4%", "timeout 1.2% (60 s)", and racheline's "high-parameter bouncers" **have no locally saved source** (the wiki's Phase 3 table only confirms maxT 1e5 / 19.37% / 29,000 core-h). Either keep the Discord links in PLAN or mark them as unverified. "0 machines with Andrew's high-parameter CTL" and "1.8% on 1,000 machines with MITMWFAR" likewise have no source.
- Inductive's CLI: `--block-size` **takes only a single n** (`--block-size 2,3` is not possible; run separately for each size). There is no timeout option (the 60 s was applied from outside). The CLI also has `--max-repeater-len` (default 8) and `--max-repeater-size`.
- The full-run cost estimate for Inductive (1.5e5-3e5 core-h) may be too low. finlay's mean of 6.6 core-s/machine includes machines decided quickly, whereas all the remaining machines ran up to maxT.
- Candidate 3's numbers (about 1.9 CPU-s/machine, about 6,700 core-h, 4 core-min/decision, 48/48 Qed) match coq/README and the notes.

### Simpler options that were overlooked

- **Porting beaver's bouncers.rs** (item 2 above).
- **Running Inductive with `--max-repeater-len 16` (or 32) and `--block-size n` on B1/B2 only.** Possibly cheaper than raising maxT. 17% of B1 have word length ≥ 9. Add to M3-2a's settings.
- Check Coq soundness first: generate certificates for known BB5 bouncers with beaver (the existing BB5 version as is), and make "true with both the vm version (a) and the OCaml extraction" the first item of M3-1a.

### Hidden costs and schedule

- **Resource conflict with M2's bulk Coq certification (about 5,400 core-h per the notes, about 168 h with 16+16 workers).** host_a and host_b are expected to be occupied by M2's Qed from about 12/05 to 12/12, so section 5's "12/05- full M3-1 search on host_a (about 1 day)" and "12/10- M3-1 Coq on host_b" do not work unless the order relative to M2's Coq is decided. Also, "about 1 day with host_a 32 + host_b 32" is inconsistent with host_b using about 16 threads until 12/10.
- If Coq is rebuilt per (a), those 2-4 person-days do not fit into M3-1a (until 12/05). Limit M3-1a to "beaver port + OCaml extraction to measure yield and the n0 distribution", and split Coq performance measurement into M3-1b.
- If settling for lazy, it is 2.1 GB/process at 1e5 steps, so 32-way parallelism on host_a is not possible (about 10-12 parallel with matching MemoryMax).

### Revised M3-1a (proposal)

1. Port beaver to 7 states and generate certificates for known BB5 bouncers (with F/G added). Check they give true with the OCaml-extracted `verify_bouncer` (BB72). ~1.5 person-days.
2. Apply to the sample's B1/B2/C2a and measure yield, distributions of n0/n1/split length, and CPU seconds. The 20 HALT machines must give 0.
3. Based on the n0 distribution, choose the Coq method: (a) vm version, lazy, or extraction trust. If (a), build it after 12/05.
4. The go/no-go is "B1 yield ≥ 50%" and "≤2 s and ≤1 GB per machine with the chosen Coq method"; queue it after M2's Coq and redo the schedule.

---

## M3-1a results (2026-12-01)

Details are in `bouncer/DECISION.md` (based on the READMEs of port / measure / coq_vm / coq_lazy / coq_batch / gap and `bouncer/NEXT.md`).

- **Port**: ported beaver's bouncers.rs to 7 states (`bouncer/port/bouncer7`). On BB5/BB6 its certificates matched upstream in every case, also checked in Coq.
- **Yield** (residual, 19,570 machines):
  - S3 (1e8 steps): 563 machines = 2.88% [2.65, 3.12] → 356k overall [329k–387k].
  - B1 was 6.77%, so **the go/no-go "B1 50%" failed**.
  - The gap analysis found that almost all undecided B-class machines (179/180) are bells, outside verify_bouncer's scope. The ceiling of what verify_bouncer's framework can capture is put at 4-5% of the total.
  - S4 (1e9, candidate limit 100, about 2.44M machines passing the filter) is expected to add about +155k [55k–471k].
- **Coq**:
  - As the review pointed out, section 1's "just pass to the existing verifier" was not possible.
  - Built the vm version BouncersVM, and further t72 (BouncersVMT72) with a table lookup for the R direction; all 563/563 S3 machines reached Qed. Zero axioms.
  - t72 with 30 lemmas per file: 4.56 core-s/machine (on the heavily loaded host_b), Qed p50 1.54 s, peak RSS 0.72 GB/file.
  - "≤1 GB" passes; "≤2 s" passes at p50 and fails on the mean. Coq is about 10% of stage-1 CPU, so this is accepted as a fallback.
  - lazy (uses funext, about 15 GB at n0 1e6) and OCaml extraction (20.5 s/machine, wider trust base) are not used in production.
- **Decision: GO (reduced scope)**.
  - Stage 1 is S3 + Coq t72 (about 4,350 core-h).
  - Stage 2, S4 (about 5.6-6.7k core-h), is decided by the pilot gates G5/G6.
  - Total about 10-11k core-h, no GPU, expecting about 511k machines (4.1%).
  - The pilot runs one 100k shard on host_c (`bouncer/pilot/`).
  - Production takes 9-10 days from the day host_a and host_b are freed from M2 (T0).
- **M4**: a bell decider (about 1.46M machines) is the main topic. The remaining ~2.1M B1/B2 machines are not taken in M3.
