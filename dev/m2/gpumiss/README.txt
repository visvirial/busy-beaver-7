GPUMISS (2026-11-30): why David SG's June-2026 GPU quick_sim scan (17,823,260 -> 16,949,557, 873,703 halters)
did not report our 107 short halters (2.6e8 .. 3.9e9 steps). Builds on ../halters/README.txt and ../halters_check/.

== Results confirmed by the data ==
1. The cause is not a deterministic property of the TM or of the kernel's computation on it.
   - 34 of our 107 missed machines have a GPU-reported halter with exactly the same step count (173 pairs,
     data/same_steps_pairs.tsv).
   - For 23 of ours (73 pairs), the GPU-found partner has an identical qsim kernel trace
     (data/identical_trace_pairs.tsv, data/twins.out). In our CPU port of quick_sim_kernel, identical means the
     same halt step, the same loop-iteration count, the same edge/full32/single iteration counts, the same
     block and cell range, and the same sigma.
     Example: missed 1RB0RB_0LC0RA_1LF1LD_0RE---_1LG1LC_0LE1LF_1RB0RG vs found
     1RB---_0LC0RG_1LF1LD_0RE---_1LG1LC_0LE1LF_1RB0RB: both run 799,586,922 steps in 386,306,207 iterations.
   - So the kernel did exactly the same work, with the same memory footprint, for a machine it reported and for
     one it did not. This excludes every per-TM deterministic mechanism: tape size or tape overflow, step cap,
     int32 overflow, head bounds, an iteration-count cap, and parsing.
2. Whether a machine was missed depends on its kernel loop-iteration count (wall time), not on its step count.
   - Controls: 1,600 random GPU halters (1,200 in [2.6e8, 2^30) and 400 in [2^30, 3.92e9) steps), run through
     src/qfeat.c, which is the qsim_port loop plus feature counters (data/feat.tsv, data/analyze.out).
   - In [2.6e8, 2^30) steps, using the 88 M2 halters (sample = 200k/12.66M) to estimate the miss rate:
       iters < 1e8: 0 missed / ~45k found; 1e8-2e8: 0.3%; 2e8-3e8: 4.8%; 3e8-5e8: 4.3%; 5e8-2e9: 6.3%.
     Of our 107, the minimum is 1.808e8 iterations. 484/1,200 controls have fewer than 1.8e8 iterations.
     If the steps-based ~4.7% miss rate also applied there, we would expect ~60 of the M2 halters below 1.8e8;
     we see 0.
   - Halters with steps/iteration >= 5 (macro-friendly machines, which take few iterations for their steps):
     252 controls, 0 missed.
   - data/costmodel.out fits a cost model (single + c*edge iterations) to separate the two groups. Plain
     iterations (c = 1-1.5) separate best; raw steps separate worst. The earlier "loss starts at ~3e8 steps"
     is this iteration threshold of ~1.8e8 seen through the steps/iteration ratio.
   - Above the threshold, the miss rate is roughly flat (4-6%) up to 2.3e9 iterations. Span, head excursion,
     blocks touched and sigma do not differ significantly from the controls (MWU |z| < 2.5 for all strata).
     Spans are at most 1.1e5 cells, far below any tape array in the code (>= 65,536 blocks = 2M cells).
3. The missed machines are not clustered in the input order.
   - Used "pass-2" GPU halters (steps > 6e9, so certainly above 1.8e8 iterations; 145,023 machines) in
     data/postest.out.
   - Their density around ours is normal for windows of +-1 .. +-8192 lines (ratio 0.57-1.04, the low ratios
     at tiny windows rest on <= 14 expected).
   - The nearest-neighbour distance is the same as for random positions (median 42 vs 43).
   - Residues of our positions mod 2..256 show no strong bucket. The weakest p is mod 20 (chi2 35/19,
     p ~ 0.01), which is not significant after multiple testing.
4. Code: the public repo (ext/repo, full clone, 5 commits) has only one version of gpu_quick_sim.cu, from
   2026-05-28, with the header "gpu_quick_sim_v3". There is no other kernel or host version and no run
   script. The host loop processes batches of at most BATCH_CAP=512 TMs, one launch per batch, with 256 threads
   per block. The README's run example uses max_steps=1e14 and timeout 43200 s. The timeout is a clock64 check
   every 1024 iterations that writes status 0, the same as max_steps. There is no checkpoint or resume; the
   README advises users to "filter out already-processed seeds" when resuming.
5. Discord #bb7 (read only, 2026-11-30):
   - 5/27 (David SG): 8x RTX Pro 6000 (385,024 threads each), about 2M machines simulated in parallel with
     gpu_quick_sim.
   - 5/28: 17.8M holdouts to 100M steps took 900 s.
   - 5/29: the new halter list passed 1M, at about 1.4 halts/s; the list was to be updated once the rate fell
     below 1/s.
   - 5/30: halters range from 1e7 to 1e13.
   - 6/6: Drive link, 16.9M holdouts left. No parameters or pass structure are given.
   - With ~2M concurrent threads, the actual run cannot have used the public defaults: BATCH_CAP 512, and 2 MB
     tapes x 2M = 4 TB. The production code or settings differed from the repo.
   - The halt rate was watched while the run was still in progress, and the list was released based on it.

== Hypothesis (not proven; it fits all the data above) ==
The run had two phases.
- Phase 1: all of the 17.8M machines, with a wall-clock (clock64) timeout. Under the GPU's lockstep (SIMT)
  execution the timeout corresponds to ~1.8e8 kernel loop iterations. Every halter below it was found, which
  explains the 0% misses below 1.8e8 iterations at any step count.
- Phase 2: the timed-out machines were continued or re-run toward the 1e12 cap. About 5% of that population
  never got a final halt result. The loss is flat in run length, positionally random, and hits one member of
  an identical-trace twin pair but not the other.
- Possible causes of the phase-2 loss: a subset not re-queued; results not merged or lost (e.g. crashed or
  killed processes, a TDR reset, or the README's "filter already-processed seeds" resume logic dropping
  timed-out rows); or the list being frozen while part of phase 2 was still queued (the "below 1/s" rule) in a
  queue order that does not follow file order.
- "Still running at the cutoff" alone would make longer machines more likely to be missed. That is not seen
  up to 2.3e9 iterations, but we cannot measure the miss rate above ~4e9 steps.
- Open: 5/29 passed 1M vs the final 873,703 (dedup/TNF filtering?), unexplained.
- Consequence: the current list likely still contains machines that halt well beyond 4e9 steps (up to
  1e11-1e12) and that the GPU should have found, at a rate of roughly 4-6% of the true halters with
  iterations > 1.8e8.
- The M2 rate below 2^30 steps is ~5.6k machines (../halters). Above 4e9 steps nothing has been measured yet.

== Files ==
src/qfeat.c       qsim_port loop + features (iters, edge/full32/single iterations, block/cell range, sigma).
                  gcc -O2; usage: qfeat MAXSTEPS < tms
src/analyze.py    strata comparison + miss-rate bins (python3 -I src/analyze.py data/feat.tsv data/ours107.tsv
                  ../halters/data/in_m2.tsv)
src/postest.py    input-order position tests (needs the 17.8M zip, Drive id 1GFumm3tzm58Yxza_sD_BdJ3RMY_DKmRv,
                  and all_halts_final.txt from 1k7RFIyZTHMhcPhDrSdpZ0BooJqBM68OL; downloads deleted after use, md5 in
                  data/download_md5.txt)
data/jobs.tsv, ctrl_lo.tsv, ctrl_hi.tsv (shuf seeds 42/43), ours107.tsv, feat.tsv, analyze.out, costmodel.out,
  same_steps_pairs.tsv, twins_feat.tsv, twins.out, identical_trace_pairs.tsv, postest.out
ext/repo          git clone of David5768/David-BB7-GPU-Deciders (d5bec58), untrusted, not built.
Compute: host_b 8 qfeat processes (~12 min, MemoryMax 1G each), host_c 4 processes for the twins; host_b scratch
~/gpumiss_scratch deleted.
