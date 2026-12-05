# BB(7) schedule (as of 2026-12-01 17:50 JST; option B chosen)

## Tonight
| when | what | who |
|---|---|---|
| ~19:50 | M2 main pass done (Vast 4090 x3 + host_a). The 4090s are handed to M2-ext (2^34 halt search) as they become free | driver.py / ext.py (automatic) |
| ~20:10 | OUT rerun at SPANMAX 2^20, then ALL_DONE on host_a | automatic |
| ALL_DONE +0 | the watcher notifies → finalize_m2.sh: final counts, final halter table (hcanon on host_b, 8 jobs, ~30 min), halters → pubrepo, FINAL.md / discord_post.md / readme_m2_section.md | Claude |
| ALL_DONE +0 | host_a_ext.sh starts by itself on the host_a GPU (819,200 machines, ~50k/day) | automatic |
| after the driver exits | `systemctl --user disable bb7-gpuwatchdog`; delete host_a vast_stage and host_c vast/state/xfer | Claude |
| 22:50 | pubsync publishes the final halter table | automatic |

## 2026-12-02
| when | what |
|---|---|
| (option B, chosen 12/01 17:50) | Vast CPU hosts stay until the Coq run ends. vast1: drain 12/02 19:15 / retire 19:40 / hard destroy 20:00 (extended by user 12/01 21:00; vast2 retired+blacklisted 12/01 19:47) (hosts.tsv). If the run ends earlier, Claude retires both hosts right after COQ_ALL_DONE |
| 06:20 | M2-ext: final collection from the 4090s, then destroyed (backstop: bb7-gpu-hardstop.timer at 06:45) |
| ~06:30 | post_ext.sh: halter rate in 2^30..2^34 with CI, exact re-simulation + list check (host_b 8 jobs) → report. Then `disable bb7-ext`, delete host_a ext/in |
| when Coq ends | audit.py → COQ_ALL_DONE → pubsync final sync → CLEANUP_PLAN.md (data to host_c, deletions after approval) → disable bb7-coqfeed / bb7-pubsync / bb7-vastguard |

## Coq finish time (remaining 3.44e13 iterations at 18:50)
- Rates: host_a 3.1e7 + host_b 5.0e7 = 8.1e7 it/s. With vast1 + vast2: measured 4.2e8 it/s (model 6.1e8).
- **A (current plan)**: Vast CPU hosts leave at 06:01. About 1.7e13 would be left for host_a+host_b → **finish around 12/04 evening**.
- **B (extend)**: keep the Vast CPU hosts until the run ends → **finish around 12/02 13:00-17:00**.
  This extends the rental, so the user must approve.

## M3 (bouncer) full run
- Inputs: residual_m2.txt.gz, made after ALL_DONE (see m2/CLEANUP_PLAN.md).
- The decider is S3 settings or better (wait for the gap analysis): about 3,900 core-h. The Coq check (BouncersVM, batched): about 450-760 core-h.
- host_a (16c) + host_b (32t) become free when the Coq run ends: B → 12/02 evening, A → 12/04 evening.
  About 4.4k core-h on ~45 usable threads ≈ 4 days → done around 12/06-07 (B) or 12/08-09 (A).
- A Vast CPU rental for M3 would take about 1 day. That is a new rental, so it needs the user's approval.
- The M3 workflows (gap analysis, batched Coq + full-run plan) are still running; their results go into m3/bouncer/NEXT.md and will refine these numbers.

## Allocation decided by the user (2026-12-01 23:20)
- host_a + host_b after the M2 Coq run ends (about 12/02 18:40 and up to 20:00 with vast1): **M3 first**, using the runner from m3/run/ (prepared by the M3-prep agent). Estimate for the S3 stage with bpf + split patch: ~1,400 core-h, about 1 day. S4 is decided at gates G5/G6.
- BB(6) stage 1 (~400 core-h, ccz181078/TM from the user's clone busy-beaver/TM f901819, built in $WORK) comes after M3, with the build from the TM optimization workflow (tmopt/).

## 2026-12-02 00:50: switched to bitpack (user decision)
- The old TC.v-format Coq run was stopped. The old format had proven about 106k lemmas, which pubsync exported (main 163e2d5).
  coqfeed, pubsync and vastguard are stopped and disabled. vast1 was retired (58,991 of its proofs were copied and checked).
- The bitpack-final branch regenerates all 233,138 TC+CYCLER machines from the M2 final rows and verifies them on host_a+host_b (about 130 core-h, a few hours).
  The main session then shows the result to the user and pushes.
- M3 starts on host_a+host_b as soon as that verification ends (about midday 12/02).
- 2026-12-02 01:10: the user approved the M3 plan (DECISION.md R + the C2 reinterpretation). M3 stage 1 starts with m3/run/RUNBOOK.md as soon as the bitpack verification on host_a+host_b ends.
