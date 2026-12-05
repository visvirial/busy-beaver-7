# BB(7) holdout sample experiment (2026-11-29/30)

## What list was used
No single file for the current 12,662,080 holdouts is published. I rebuilt an approximation from the wiki's Google Drive files:
- wiki BB(7) page (raw, last rev 2026-11-28T15:35Z by HelpMe), read 2026-11-29.
- Base: Stage 5 holdouts `bb7_holdouts_20405295.txt.gz` (Drive id 1jTyRvblSJnRDTwsfSCqD7kK0T4zxgU2A, 257,980,640 B,
  sha256 bfc14e97...9d16, 20,405,295 lines).
- Subtracted: every Stage 6 solved list (folder 16uQS2oF136VO7-2znEjaACOWQiHHQFeX, 12 files) and the Stage 7 solved lists
  (folder 1YZNpzqhmVuopX5Qgz8vvcpnY1c7EXax4: gpu_simmed_halters_873703, FAR_RWL 1206293, decider inf 3050135, decider halting 37807).
  "1RZ"-style halting transitions were normalized to "---" first.
- Added: novel_holdouts_6758 (subfolder 1rU5nb1PP9g_qmroDPrREyKDkcjZZWp9A).
- Result A = 12,651,915 TMs (sha256 c898e9e1548afe607c5b702f2592b2d824f5d6b8e58bd3a1c75f58c5ebbe9e34, sorted, LF).
  The official count is 12,662,080, so about 10,165 machines (0.08%) are missing. These are most likely Stage 6
  enumeration children that were never decided and are not in any published file. Checkpoint: after Stage 6 I get
  17,808,979 against the official 17,823,260.
- The David SG GPU children (gpu_children_holdouts_66136) were kept apart (B) and are not in the sample, because the wiki
  says their filtering is still incomplete.
Ids, sizes and sha256 values: fetch/files.txt, fetch/sizes.txt, fetch/sha256.txt. Scripts: fetch/dl.sh, fetch/recon2.py (log: fetch/recon2.log).

## Sample
sample20k.txt is random.Random(20261129).sample(A, 20000) (sample.py), sha256 b0f5c817...e2ce.

## Simulation (bb7sim.c, host_a, 12 threads, 1e8 steps, Lin recurrence up to 2^20 steps)
sim20k.tsv, summary in sim20k_summary.txt (analyze_sim.py).
- Halted within 1e6, 1e7 or 1e8 steps: 0/20000 (95% CI [0, 0.019]%).
- Cycler or translated cycler within 2^20 steps: 0/20000.
- Span exponent over 1e6..1e8 steps: sqrt 54.1%, log-like 31.8%, sub-sqrt 10.3%, irregular 1.8%, mid 1.0%, linear 0.85%,
  no growth 0.08% (these are probably slow counters, since no cycle was found).
- 0.395 s/machine at 1e8 steps (253 Msteps/s/thread). Extrapolated to the full list: 1,389 core-hours.
- Extended Lin check (2^28 steps, 3e8 max) on the 758 machines in the linear, mid, irregular and no-growth classes
  (ext758.tsv): 253 are translated cyclers (1 cycler), with preperiod >= 2^24 and period up to 1.3e8 (median 1.6e6).
  An independent Python re-check (verify_lin.py, lin_verify_ext.txt) confirmed all 253, with 0 failures.
  That is 1.265% [1.119, 1.430]%, about 160k of the 12.66M. Cost: 3.1 s/machine on that subset.

## Existing deciders (TM/main.cpp with `#define BB7` in place of BB6; the file has CRLF line endings)
sweep.sh ran 303 configs on the first 6000 sample machines on host_b, 8 jobs. The configs: FAR CPS_LRU LRUH{1..8} H{0,1} n{1..12};
FAR RWL_mod H{1..8} mod{1..6} n{1..6}; MitM_CTL NG NG_n{2..6} n{1..3}; MitM_CTL sim1001 CPS_LRU LRUH{2,3,4,6} n{1..3}; all with maxT 1e5 (3e4 for MitM CPS).
- 48/6000 were decided, 0.80% [0.60, 1.06]%. 46 of those come from the log, sqrt and sub-sqrt classes, and only 1 overlaps the long translated cyclers.
- About 1.9 CPU-s/machine for the whole sweep, so roughly 6,700 core-hours for the full list.
Per-machine output: decider/decider_solved.tsv. Configs and timings: decider/sw*/*/{cfg.txt,summary.tsv}.

## Remote cleanup (2026-11-30 00:30)
These were deleted:
- host_a $SCRATCH/bb7: 1.5 GB of downloads, unzipped lists, A/B lists, and the build of TM.
- host_b ~/bb7tmp: 537 MB.
To rebuild: run fetch/dl.sh (it uses the Drive ids in fetch/files.txt through drive.usercontent.google.com, about 5 minutes),
unzip each file into unz/<name>/, then run `python3 -I fetch/recon2.py` (about 5 minutes, about 10 GB RAM). Check the result against the sha256 above.
