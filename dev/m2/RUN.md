# BB(7) M2 production run (host_a, started 2026-11-30)

## Overview
- Target: the current holdouts, 12,662,080 machines (the 127 shuffled batches from PREPARE, b000 to b126).
- Decider: gpulin v4 (`host_a:~/bb7m1/gpulin/gpulin`, gpulin.cu md5 755907c0…). MAXSTEPS = LINBUDGET = 2^30, K = 4096.
- SPANMAX: SPANMAX in M1 is 2^20, but fitting 2^20 into 6 GB with v4 reduces the slots to 11,234 and roughly halves the speed (2.46e10 steps/s). So the run is done in the following 2 stages.
  1. The main scan runs with SPANMAX 2^19 (20,480 slots, 5.4 GB, about 4.7e10 steps/s).
  2. Only the rows that came out OUT in the main scan (expected about 0.6%) are run again with SPANMAX 2^20.
  - A machine that does not go OUT at 2^19 keeps its span at or below 2^19 throughout, so running it at 2^20 gives the same result (row-by-row agreement confirmed on FIX's sample20k). Therefore the final result is the same as "running everything with M1's SPANMAX 2^20".
- In parallel, each batch is verified on the CPU (up to 10 processes on host_a, at most 12 threads together with the host side of gpulin, run under a MemoryMax=16G scope).
  - All TC/CYCLER certificates go through certcheck. The number of BAD must be 0.
  - Every HALT is checked with hsim (an independent simulator) to halt at the same step.
  - It is also checked that the first column of the output has the same machines in the same order as the batch input file.

## Start, resume, stop
Starting and resuming use the same command. Finished chunks and verified batches are skipped.
```
ssh host_a 'cd $SCRATCH/bb7m2 && setsid nohup ~/bb7m1/gpulin/m2run/m2_master.sh >> master.log 2>&1 < /dev/null &'
```
- Before resuming, make sure no old processes are left (`pgrep -x m2_master.sh`, `pgrep -x run_m2.sh`, `pgrep -x gpulin`). If any remain, the lock prevents startup.
- Restarting while FAILED exists deletes FAILED and starts over.

To stop, kill in the following order.
```
ssh host_a 'kill $(pgrep -x m2_master.sh); sleep 1; kill $(pgrep -x run_m2.sh); sleep 1; kill $(pgrep -x gpulin)'
```
- A chunk being written is a .tmp file and is discarded. Completed chunks were renamed atomically and remain as they are.
- CHUNK = 100000 is fixed. Chunk c corresponds to batch c.

Note: the user systemd on host_a has linger=no. However, a byobu/tmux session stays resident, so the user manager stays alive. If all sessions are closed, the scopes (gpulin, verification) may stop. In that case FAILED is written; resume with the command above.

## PIDs (at startup)
- m2_master.sh 2897135
- run_m2.sh 2897407
- gpulin 2897631

(Current values can be checked in `$SCRATCH/bb7m2/master.pid`, `run_m2.pid`, and with status.sh.)

## File layout (host_a:$SCRATCH/bb7m2/)
| Path | Contents |
|---|---|
| list/batches/bNNN.txt, list/manifest.txt | input (output of PREPARE) |
| out/all.txt | concatenation of b000 to b126. md5 matches shuf_md5 d22cbddf… in the manifest |
| out/main/chunks/chunk_NNNNNN.tsv | gpulin output of the main scan. chunk NNNNNN = batch bNNN, 13 columns (tm status steps t0 p d q a b L R hash src) |
| out/main/logs/, out/main.log, out/main/DONE | logs of run_m2.sh and gpulin, status totals after the full cross-check |
| out/verify/bNNN/ | verification evidence (certs, halts, c.*.out.gz = certcheck, h.*.out.gz = hsim, cert_bad.txt, halt_mismatch.txt) |
| out/verify/bNNN.DONE | marker of a batch that passed verification (same content as its progress.tsv row) |
| out/rerun/in.txt, out/rerun/w/ | rerun of OUT (SPANMAX 2^20, CHUNK 65536). Verification labels are r000, r001, … |
| out/final_detect.tsv(.gz), out/final_summary.txt | merged result. TC/CYCLER/HALT rows with OUT replaced by the rerun results, and the overall totals |
| progress.tsv | per-batch totals (below) |
| master.log, out/verify.log | logs of the master and of verification |
| ALL_DONE / FAILED | when everything is finished (content of final_summary) / fatal error (reason) |

Code (host_a:~/bb7m1/gpulin/m2run/, local copy in tools_bb7/m2/run/):
- m2_master.sh, verify_batch.sh, status.sh
- certcheck(.c), hsim(.c)
- ../run_m2.sh (version with review fixes, md5 b205c58a…)

## Columns of progress.tsv
1. batch: b000 to b126 (reruns r000 onward)
2. n
3. TC
4. CYCLER
5. HALT
6. OUT
7. UNKNOWN
8. cert_bad: number of certcheck BAD. FAILED unless 0
9. halt_mismatch: number of disagreements with hsim. FAILED unless 0
10. gpu_s: seconds from completion of the previous chunk to completion of this chunk (streaming, so effectively the batch processing time)
11. verify_s: seconds taken by CPU verification
12. BADTM
13. ncert
14. crash: number of abnormal exits of the verification programs
15. finished: time verification finished

## Progress check (one line)
```
ssh host_a ~/bb7m1/gpulin/m2run/status.sh
```

## Measurements of the first 2 batches and ETA
- Start: 2026-11-30 12:25:05 JST.
- Measured:

| batch | n | TC | CYCLER | HALT | OUT | UNKNOWN | cert BAD | halt mismatch | gpu_s | verify_s |
|---|---|---|---|---|---|---|---|---|---|---|
| b000 | 100000 | 1896 (1.90%) | 2 | 44 (0.044%) | 627 (0.63%) | 97431 | 0 | 0 | 3106 (including startup) | 124 |
| b001 | 100000 | 1778 (1.78%) | 2 | 44 (0.044%) | 615 (0.62%) | 97561 | 0 | 0 | 3280 | 123 |

- Comparison with the M1 sample (20k):
  - TC: 1.84%. At 2^30, sample20k gives 1.93% (SPANMAX 2^20). The part that went OUT at 2^19 comes back in the rerun.
  - HALT: 0.044%. At 2^30 the sample gives 8/20k = 0.04%. The "about 0.1%" figure is the value at 2^32.
  - OUT: 0.62%. The SPANMAX 2^19 value measured by FIX is 115/20k = 0.58%. The 0.43% at 2^20 corresponds to the value after the rerun.
  - All consistent. CPU verification takes about 2 minutes per batch and easily keeps up with the GPU.
- Speed:
  - About 3,280 s per batch, about 3.3e10 steps/s. About 30% slower than FIX's short measurement (4.7e10).
  - Cause: the GPU is at 84-87°C and in SW thermal slowdown (throttle reason 0x20), and the SM clock has dropped to 1800-1845 MHz (max 2100 MHz). So one wave of 20,480 slots (2^30 steps) takes about 650 s (465 s in FIX's short measurement).
- ETA:
  - Remaining 125 batches × 3,280 s = about 114 h. The main scan is expected to finish around 2026-12-05 08:00 (JST).
  - The OUT rerun after that (about 79,000 machines, SPANMAX 2^20, 11,234 slots) takes about 1.5 h, so ALL_DONE is expected around 2026-12-05 10:00 (JST).
  - status.sh recomputes the ETA from the average gpu_s so far (excluding b000).
