# Is it worth running M3 (the bouncer decider) on a GPU? (2026-12-01)

## 0. Conclusion

**M3 (S3 = 1e8 steps, 12.39M machines remaining) does not use the GPU.**

| Option | Verdict | Reason (summary) |
|---|---|---|
| 1. Put the whole bouncer decider on the GPU | **No-go** | The record tape is tens to hundreds of MB per machine, so a 10 GB GPU holds only about 150 slots. Speed would be only about that of 1 CPU thread. split is branchy and variable-length. Implementation takes 2-3 weeks. |
| 2. GPU pre-filter (drop machines with candidates = 0) | **No-go** | bpf, the same filter written for the CPU, handles everything exactly equivalently in 114-155 core-h. At most this much could be won back by a GPU (2-3 h on host_a+host_b). Implementation takes 3-5 person-days. |
| 3. **CPU only: bpf (pre-filter) + split-patched bouncer7** | **Go (recommended)** | decider about 962 core-h [810–1,180], about 1,413 core-h including Coq. About 1 day on host_a and host_b (64 threads). About 1/3 of the current 4,353 core-h. |

This does not deny that GPUs are fast. A 4090 does 1.3e11 steps/s. There are 3 reasons the GPU is not needed:

- The heavy part is split, which does not suit a GPU.
- The light part (simulation) became about 9 × faster on the CPU side and is already cheap.
- The total size is small and does not justify the development effort.

## 1. The question

The bouncer decider (bouncer7 = beaver's bouncers.rs ported to 7 states, S3 = 1e8 steps) needs to be run on the ~12.39M machines not decided by M2 (translated cycler / cycler, gpulin). Decide whether to run it on the GPU (fully or partly) or on CPUs only.

Assumptions:

- host_a's RTX 3080 has a long halting search (about 6 GB) waiting after M2.
- host_c's GPU is not used.
- host_a (16c) and host_b (32t) become free from the evening of 2026-12-02.

## 2. Measured facts

For details, see the README of each subdirectory (§7).

### 2.1 Where the current bouncer7 spends its time (cpuprof, mapping)

- All of S3 is 3,902 core-h (a mix of host_c and host_b). Run on host_b only, it would be 4,363 core-h.
- 95.8% of the time goes to machines that run to 1e8 steps without being decided (OutOfTime). Decided ones take 1.2%.
- The breakdown agreed between two independent measurements.

| Item | cpuprof (200 machines, stratified) | mapping (400 machines, random) |
|---|---:|---:|
| simulation (+ record copy) | 23-25% | 19.6% |
| enumeration in find_progressions | 15.7% | 13.3% |
| **split_tapes** | **58.1%** | **66.8%** |

- split is heavy for machines with hundreds of thousands to millions of progression candidates (up to 2.7M). For each candidate, it compares the common prefix of 3 record tapes (about 10k cells) one cell at a time and fails. These are mostly bells of the B1/C classes.
- So **even an infinitely fast GPU simulation would cut at most about 1/4 with the current code.**
- Record memory on heavy machines: median 116-194 MB, maximum at the limit (about 512 MB).

### 2.2 Exactly equivalent improvements possible on the CPU alone

1. **split patch (mapping/split_bits.patch)**
   - Also keeps the record bit-packed and replaces the greedy split with a bit-parallel one.
   - The output for 400 machines matched in everything but time. The certificates of the 563 machines also matched byte for byte.
   - In the review, all columns also matched on 200k machines of rand5 and 971 known BB5 bouncers.
   - All of S3 becomes 1,325 core-h [1,070–1,680] (2.9 × faster). After the patch the breakdown is simulation 64%, enumeration 31%, split 4%.
2. **bpf (proto/bpf.c): an exact candidates = 0 filter**
   - Exactly reproduces bouncer7's record detection and find_progressions, omitting the tape copy and split.
   - With macro steps (one table lookup on an 8-cell window), one step takes 0.31-0.36 ns. About 9 × faster than bouncer7's simulation.
   - find_progressions was made closed-form (O(R²/18)).
   - **0 misses.** bouncer7 only decides machines with candidates > 0, so this is guaranteed by construction.
     - Review validation: the decided machines of S1/S2/S3, known BB5 bouncers, rand5/rand6, big5 — about 1.38M decided machines in total passed with 0 misses.
   - In S3 it drops 53.65% of the undecided. Time for everything is 114 core-h (host_c), about 155 core-h scaled to host_b.
   - Note: there were 9 mismatches on big5. All are OutOfSpace machines, caused by bouncer7/beaver's move_head doing wrapping_sub at the left end. In S2/S3/S4, max_record_bytes makes OutOfSpace impossible, so there is no effect.
3. **The `--max-candidates` limit (cpuprof)**
   - 2.7-3 × faster, but loses 1-3% of decided.
   - The split patch is exactly equivalent at about the same speed, so this is **not adopted**.

### 2.3 GPU speed (after corrections from the review)

| Item | Value |
|---|---|
| host_a 3080 (gpulin) | 4.7e10 steps/s short-term, 3.3e10 sustained in production (thermal throttle) |
| Vast 4090 (gpulin, measured in M2) | about 1.3e11 steps/s. The "4.5e10" in the reports was an underestimate |
| cost per step (4090) | about 9.6e-16 $/step |
| cost per step (bpf on Vast CPU) | about 5.5e-16 $/step (the CPU is about 1.7 × cheaper) |
| naive one-step-at-a-time against each other | the 4090 is about 4 × cheaper |

So if the GPU got macro steps too, the GPU might win per step. But the total volume (1.24e15 steps for all of S3) is small, so the difference is a few dollars.

## 3. Comparison of the options (all 12.39M machines, S3)

Coq (BouncersVM, 356k machines × 4.56 core-s ≈ 451 core-h) is the same regardless of the approach. host_a and host_b were computed at an ideal 64 threads.

| Approach | decider core-h | incl. Coq | GPU | Implementation effort | Local time | Main risks |
|---|---:|---:|---|---|---|---|
| A. current bouncer7 | 3,902 (4,363 scaled to host_b) | 4,353 | — | 0 | about 3.5-4 days | none (baseline) |
| B. split-patched | 1,325 [1,070–1,680] | 1,776 | — | done | about 1.5 days | BB5 halt and ch300 tests not yet run |
| **B+. bpf + patched (recommended)** | **about 962 [810–1,180]** | **about 1,413** | — | done (only the pipeline to assemble) | **about 1-1.3 days** | depends on the equivalence of bpf and bouncer7 (verified) |
| C. GPU pre-filter (4090) + patched | 848 + about 2.7 h on a 4090 | about 1,299 | rental overhead | 3-5 person-days | about the same as B+ | new GPU code, rental mishaps (in M2, 20% of the cost produced nothing) |
| D. GPU pre-filter + current bouncer7 | about 3,440 | about 3,890 | same as above | 3-5 person-days | about 3 days | — |
| E. whole decider on GPU | — | — | not faster | 2-3 weeks | — | no effect |
| F. write the record trace on GPU and analyze on CPU | — | — | — | — | — | 435 GB transfer (about 115 TB with tapes). The CPU ends up re-simulating anyway |

- The difference between C and B+ is about 114 core-h: about 2 h on host_a+host_b. It does not justify 3-5 person-days of development and the rental risk.
- Each value was measured with 2 threads on host_c (with turbo active). On host_a and host_b, per-thread speed may be 1.2-1.5 × slower. Even then the ranking of the approaches does not change.

## 4. Decision: go / no-go

- **Putting the whole decider on the GPU: No-go.** The memory (record tape) and the structure of split do not suit a GPU. There is no plan to revisit this even if conditions change.
- **GPU pre-filter: No-go (M3 / S3).** An equivalent exists on the CPU (bpf), and the remaining difference is a few dollars.
- **CPU only (B+): Go.**

## 5. Conditions that would change the decision

The GPU pre-filter would be reconsidered **when bpf's (CPU) cost for everything exceeds several thousand core-h and the pre-filter makes up most of it**. As a guide, when the total step count exceeds about 1e17. Concretely, situations like:

1. **The gap study requires much longer runs on everything**
   - Example: running 1e9-1e10 steps on millions to ten million machines.
   - With the current gap recommendation (S4 = 1e9, about 2.44M machines, `--max-candidates 100`), bpf takes about 210 core-h. A 4090 would take about 5 h. **As it stands, no GPU is needed.**
   - 1e10 × 2.44M machines would be about 2,100 core-h for bpf; 1e10 × 12M machines about 10k core-h. At that size a GPU (with macro steps) is worth considering.
2. **The M4 bell decider needs very long simulations or many snapshots**
   - Example: phase start times grow geometrically with a ratio of about 2.2, so seeing several phases needs 1e10 or more.
   - Then a GPU pre-stage that extracts only record times or phase boundaries could be a good fit for a GPU.
3. **CPU resources are not available**
   - Example: host_a and host_b are busy for a long time, and Vast CPUs are expensive or cannot be obtained.
4. **host_a's GPU is free for a long time and usable at zero extra cost**
   - Only in this case does C's cost disadvantage go away. The 3-5 person-days of development still remain.

Conversely, the GPU becomes even less valuable if:

- macro steps are put into bouncer7 itself (proposed in proto §4, not implemented). The remaining simulation (64% of the patched version) shrinks further.
- find_progressions is made closed-form (porting bpf's implementation).

## 6. Next steps (Go = CPU only, B+)

1. **Remaining tests of the patched bouncer7**: run the BB5 halt and ch300 tests (port/run_tests.sh). The main parts were done in the review. Build with `cargo +nightly`; the stable 1.100 on host_c crashes with SIGSEGV.
2. **Productionize bpf**
   - Run the 12.39M machines with `--first` and make the list of the remaining machines (about 5.93M expected).
   - About 2-3 h on host_a and host_b.
   - Before running, assert that the settings (S3 parameters) cannot cause OutOfSpace.
3. **Run the patched bouncer7 on the remaining machines (S3)**: about 14-20 h on host_a and host_b. About 356k decided expected.
4. **Coq (coq_batch)**: about 451 core-h, about 7-9 h on host_a and host_b.
5. **(Optional) further CPU-side speedups**: put macro steps into bouncer7, take the bit-packed record directly, and use the closed-form find_progressions. Expected to shorten B+ by a few tens of percent more.
6. **S4 (gap recommendation)**: bpf can be used as is as the pre-filter (about 0.31 s/machine at 1e9). No GPU needed.

If the GPU is used (when the conditions of §5 hold), the steps are:

- Build on gpulin. About 135 KB per slot (tape about 4 KB and record trace 128 KB), about 2.8 GB for 20k slots.
- Port the same macro step as bpf (a 7 × 256 × 8 table built per machine) and the closed-form enumeration.
- Validate that the candidate counts match bpf for all of the 19,570 residual machines and the review's validation sets.
- First, run a single speed test on host_a with a 2 GB limit, within 15 minutes.

## 7. Materials

- `cpuprof/README.txt`: time breakdown of bouncer7, effect of `--max-candidates`, savings curve of the prefilter.
- `mapping/README.txt`: 3 GPU design proposals, the split patch (`split_bits.patch`, `clean/target/release/bouncer7`).
- `proto/README.txt`: bpf implementation, closed-form proof, validation on 19,570 machines. Has a review section at the end.
- `review/`: rebuild, equivalence validation (about 1.38M decided machines), recomputation of the numbers (`recompute.py`, `out/`).
- Related (read only): `../bouncer/gap/README.txt` (bell analysis, S4 proposal), `../bouncer/coq_batch/README.txt`.
