# BB(7) M2 Coq certification, production run (host_a + host_b, started 2026-11-30 18:00 JST)

## Overview
- Target: all TC/CYCLER machines of M2. That is, the TC/CYCLER of the main scan b000-b126 and the TC/CYCLER of the OUT rerun (r000-).
- Proof method: busycoq TC.v's decide_TC_spec with vm_cast_no_check (same as README.txt).
  - The TC budget is tcplan's T_min. On failure, retry once with M1's T_m1.
  - CYCLERs are proved with find_cycle.
- The setup is 3 resident processes. All of them can be resumed.
  - **hostd.sh (one each on host_a and host_b)**: manages the planning and the workers of that host.
    - Plans labels arriving in in/ with tcplan and puts them in the queue.
    - Keeps 15 workers running.
    - Re-queues failed lemmas with fallback.sh.
    - Updates progress.tsv.
    - Keeps working on what it has even if host_c stops.
  - **coqfeed.sh (host_c, ssh/scp only)**: the overall coordinator. host_a and host_b cannot ssh to each other, so everything goes through host_c.
    - Every 5 minutes, checks the verified labels of M2 (out/verify/bNNN.DONE, then rNNN.DONE).
    - Hands a label to a host only when that host has less than 3 h of work left. The host with less work is preferred, so imbalance near the end is less likely.
    - Writes the combined progress of both hosts to ./progress.tsv, ./failed.tsv, ./hist.tsv.
    - Also does the finishing steps and the final audit.
  - **worker.py (process name bb7coqw)**: runs coqc one file at a time.
- Order of processing:
  1. On each host, the normal queue has priority over the long queue (estimated over 600 s, 1 machine per file).
  2. The OUT-rerun labels (r000-) are handed out only after all main-scan labels have been handed out.
- Thread counts:
  - 15 coqc per host. tcplan uses "16 − number of running workers" threads (1 while workers are running).
  - host_a is at 28/32 together with about 12 for M2.
  - host_c runs only coqfeed (1).
- Memory limits:
  - coqc: MemoryMax=3G each.
  - tcplan: 1G.
  - hostd and the worker pythons: 2G together.
  - coqfeed: 1G.
  - audit: 8G.
  - All with MemorySwapMax=0.
- The earlier feed.sh is not used (feed.sh.old). coqfeed.sh and hostd.sh have taken over its role.

## Start / resume
Each is started and resumed with the same command. A lock prevents double starts. Finished work is skipped.
```
# host_a
ssh -n host_a 'setsid nohup systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 $HOME/bb7coq/bin/hostd.sh $SCRATCH/bb7m2/coq 15 16 >> $SCRATCH/bb7m2/coq/hostd.out 2>&1 < /dev/null &'
# host_b
ssh -n host_b 'setsid nohup systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 $HOME/bb7coq/bin/hostd.sh $HOME/bb7coq/base 15 16 >> $HOME/bb7coq/base/hostd.out 2>&1 < /dev/null &'
# host_c
(setsid nohup systemd-run --user --scope -q -p MemoryMax=1G -p MemorySwapMax=0 $SYNC/tools_bb7/m2/coq/coqfeed.sh >> $SYNC/tools_bb7/m2/coq/feed.out 2>&1 < /dev/null &)
```
- On start, hostd puts the files left in run/wNN/ by dead workers back in the queue, then restarts the workers.
- If it was stopped with a STOP file, delete that file before starting (`rm BASE/STOP`; on host_c `rm feed.STOP`).
- After a reboot of host_c, restarting coqfeed alone is enough. The hosts keep running in the meantime.
- The user systemd on host_a and host_b has linger=no. Both have a resident tmux, so the user manager stays alive.
  - If the user manager stops, systemd-run fails. The worker does not treat this as a proof failure: it puts the file back in the queue, records it in BASE/infra.log, and exits.
  - In that case, set up a tmux or login session and then restart hostd.

## Stopping
- Stop quietly (files in progress are finished):
  - `ssh host_a touch $SCRATCH/bb7m2/coq/STOP`
  - `ssh host_b touch $HOME/bb7coq/base/STOP`
  - host_c: `touch tools_bb7/m2/coq/feed.STOP`
  - hostd exits within 60 s. Workers exit after finishing the file they are processing (a long file can take hours).
- Stop immediately (on each host, in this order):
  ```
  kill $(cat BASE/hostd.pid); kill $(pgrep -x bb7coqw); kill $(pgrep -x coqc)
  ```
  - Files in progress stay in run/wNN/. They are put back in the queue the next time hostd starts.
  - Finished files remain in results/.
  - host_c: `kill $(cat tools_bb7/m2/coq/feed.pid)`
- Do not use pkill -f or pgrep -f.

## PIDs (at start)
| Role | Host | PID | How to check |
|---|---|---|---|
| hostd.sh | host_a | 2985316 | `cat $SCRATCH/bb7m2/coq/hostd.pid`, `pgrep -x hostd.sh` |
| hostd.sh | host_b | 92726 | `cat ~/bb7coq/base/hostd.pid` |
| coqfeed.sh | host_c | 4119995 | `cat tools_bb7/m2/coq/feed.pid`, `pgrep -x coqfeed.sh` |
| worker.py | 15 on each of both | BASE/wlog/wNN.pid | `pgrep -x -c bb7coqw` |

## File layout
BASE is `$SCRATCH/bb7m2/coq` on host_a and `$HOME/bb7coq/base` on host_b. On both hosts the scripts are in `~/bb7coq/bin/`; the original files are in this directory.

| Path | Contents |
|---|---|
| host_a BASE/src/<label>.tsv | TC/CYCLER rows extracted from the M2 chunks (for all labels; used for the final cross-check) |
| BASE/in/<label>.tsv | labels handed to this host. Sent to host_b via host_c, with md5 check |
| BASE/plan/<label>.{tcin,cycin,tcplan,plan,queued} | tcplan results and inputs to gen_coq. .queued marks that queueing is done |
| BASE/queue/, queue/long/ | unprocessed .v and .idx. The file name starts with the label (bNNN_F0001, bNNN_L00001, _rN, _FB…) |
| BASE/run/wNN/ | files being processed by a worker |
| BASE/results/<file>.tsv | 1 line per machine: TM kind T P n0 status qed_s file host |
| BASE/logs/<file>.log.gz, done/<file>.v.gz + .idx | full coqc log, the compiled .v |
| BASE/fail/ → fail/handled/ | failed lemmas. fallback.sh processes them and moves them to handled/ |
| BASE/final_fail.tsv | final failures with the budget used up: TM kind T P n0 status file |
| BASE/progress.tsv, walls.tsv | per-host progress (progress_host.py) and a cache of per-file wall times |
| BASE/hostd.log, prep.log, infra.log, wlog/ | logs |
| BASE/FINISH, HOST_DONE, STOP | markers for finishing (FINISH is placed by coqfeed) and for stopping |
| host_c coq/feed.done | list of labels handed out: label host time rows |
| host_c coq/progress.tsv | per-batch progress for both hosts combined (below). The same is also placed at host_a BASE/progress_all.tsv |
| host_c coq/failed.tsv | list of final failures (host TM kind T P n0 status file) |
| host_c coq/hist.tsv | cumulative totals every 5 minutes: epoch done_it pend_it core_s machines proven failed |
| host_c coq/state/, feed.log | coqfeed's working files and log |
| host_c coq/COQ_ALL_DONE / COQ_FAILED | final result (reason and audit summary) |

## Columns of progress.tsv (per batch, host_c sums both hosts)
1. batch: b000-b126, r000-
2. host: host_a, host_b, or host_a+host_b (for b000, part was moved to host_b during validation)
3. machines: number of TC and CYCLER machines
4. TC
5. CYC
6. proven: number of machines that became PROVEN (no duplicates)
7. failed: final failures, i.e. machines that could not be proved even with T_m1
8. retry: machines that failed once and are being retried by fallback
9. pend_files: number of files in the queue plus files running
10. done_it / 11. pend_it: number of Coq iterations done and remaining. TC is T+2P, CYC is T+n0. Labels not yet planned are estimated as t0+3p+span
12. core_s: total coqc wall seconds (= core seconds)
13. state: plan / run / done / prepfail

## Completion conditions
1. When M2 has ALL_DONE and all labels (b000-b126 and r000-) have been handed out, coqfeed places FINISH on both hosts.
2. Each host writes HOST_DONE and stops once there are no unplanned inputs, no planning in progress, no queue, no running files, no workers and no fail/.
3. When both hosts have HOST_DONE, coqfeed runs the final audit.
   - On host_a, the TC/CYCLER rows in the M2 chunks (main scan and rerun) are cross-checked against src/*.tsv.
   - host_b's results/done/logs are copied via host_c to host_a's BASE/host_b_copy/, and audit.py is run on both BASEs.
4. If the audit satisfies all of the following, COQ_ALL_DONE is written; if even one fails, COQ_FAILED (with the reason).
   - 0 problems.
   - The number of MISSING machines equals the number of final failures.
   - No prepfail.
5. Finally, collect.sh fetches the results into results_host_a/ and results_host_b/.

## Progress check (1 line)
```
$SYNC/tools_bb7/m2/coq/coqstatus.sh
```
- Output: proven / machines handed out, labels handed out, batches done, failed, retry, core-h, speed over the last ~2 h, ETA (main scan), worker count and hostd state per host, number of verified M2 batches, feeder state.
- ETA = (pend_it of both hosts + main-scan batches not yet handed out × average cost) / speed over the last 2 h. The OUT rerun (r***) is not included in the ETA until it is handed out.
- Per-host state: `ssh host_a ~/bb7coq/bin/stat.sh $SCRATCH/bb7m2/coq` (for host_b, use BASE `~/bb7coq/base`)

## Measurements and ETA for the first hour (2026-11-30 18:03-19:08 JST)
- Start: hostd started on host_a at 17:59 and on host_b at 18:01; the lock was fixed and it was restarted at 18:05-06. coqfeed started at 18:01 and was restarted at 18:08. Workers have been running, 15 on each host, since 18:04-05.
- Label assignment:
  - At 18:01, b002 went to host_a and b003 and b004 to host_b.
  - At 18:49, b005 went to host_a.
  - b006 (verified at 18:47) is on hold because both hosts have 3 h or more of work left.
- Planning (tcplan): b002/b003/b004 took about 1.5-2 minutes with 16 threads. 0 NF and 0 HALT.
  - b002: TC 1774 + CYC 3, b003: TC 1830 + CYC 3, b004: TC 1787 + CYC 2.
- Results for the hour:
  - 2825 machines newly became PROVEN (1252 in b002, 1573 in b003).
  - 0 each of FAIL, TIMEOUT, BADAX, BADSRC, infra errors and fallbacks.
- Speed per worker (from finished files): host_a 2.21e6 it/s, host_b 3.40e6 it/s. About the same as for b000/b001 (2.08e6/3.35e6).
  - Total: 15 × (2.21 + 3.40)e6 = 8.4e7 it/s.
  - coqstatus's "measured" is 6.35e7. It is low because it took about 40 minutes for the first files to finish. After a few hours it should approach the model value (about 8.2e7).
- Remaining (main scan) is about 5.0e13 iterations: the pend_it of both hosts plus 121 unassigned batches × an average of 4.0e11.
- **ETA (Coq done for main scan b000-b126)**: 5.0e13 / 8.4e7 ≈ 166 h, i.e. **around 2026-12-07 17:00 JST**.
  - The M2 main scan finishes on the morning of 12-05, so Coq is the bottleneck.
  - The TC of the OUT rerun (r000-) is added on top. The number of machines is not yet known, and with large spans each machine is expensive. They are handed out after the M2 rerun finishes.
- Effect on M2: the GPU stays at 100%. b006 had gpu_s 3416 s and verify_s 199 s, about the same as during validation (b002-b004).
- Memory: host_a used 19 GB / available 102 GB, host_b available about 71 GB; other users' processes are untouched.

## Automatic update of the public repository (pubsync.sh, started 2026-11-30)
- Destination: https://github.com/visvirial/busy-beaver-7 (local: tools_bb7/pubrepo, branch main, remote origin).
- pubsync.sh (host_c) does the following every 6 hours.
  1. Runs `pubrepo/scripts/export_results.sh` (host_a/host_b are only read via ssh + tar; the cache is `coq/pubcache/`).
     It writes only the files whose lemmas are all PROVEN to coq/proofs/<shard>/ and certs/<shard>.tsv, updates the STATUS section of the README,
     and runs a grep for private strings (USERNAME, home., /mnt[/]nvme, /home[/]…, values of the host column of results) and check_sources.py.
  2. If something changed, commits ("Add proofs: N new lemmas (YYYY-MM-DD)") and pushes to origin main. If nothing changed, does nothing.
  3. Once COQ_ALL_DONE exists, does one last sync with `--final` and exits. If pubsync.STOP exists, exits within 1 minute.
- If a check fails (a grep hit, check_sources fails, unexpected paths are staged, push fails 5 times),
  it does not commit or push, writes the reason to pubsync.FAILED, and exits. Fix the cause, delete pubsync.FAILED, then restart.
  If host_a/host_b are only temporarily unreachable (export exit code 3), it retries on the next round.
- Resources: 2 CPUs (0,1) via taskset, nice 10, MemoryMax=1G, MemorySwapMax=0.
- Log: coq/pubsync.log, PID: coq/pubsync.pid.
- From 2026-12-01: GitHub Actions (ci.yml / verify.yml) were added to the public repository. Manual commits may land on main, so
  at the start of each round pubsync does `git fetch origin main` + `git merge --ff-only origin/main`, and if a push is rejected it
  does `git rebase origin/main` and retries (on conflict: rebase --abort and pubsync.FAILED).
  CI does not write to main; it writes the verification ledger only to a separate branch ci-verified (verified/ledger.tsv), so it does not conflict with pubsync.
  The old version is pubsync.sh.bak-20261130.

Start / resume (a lock prevents double starts):
```
(setsid nohup systemd-run --user --scope -q -p MemoryMax=1G -p MemorySwapMax=0 -p AllowedCPUs=0-1 $SYNC/tools_bb7/m2/coq/pubsync.sh >> $SYNC/tools_bb7/m2/coq/pubsync.out 2>&1 < /dev/null &)
```
Stopping:
- `touch tools_bb7/m2/coq/pubsync.STOP` (exits within 1 minute; delete it before resuming)
- Stop immediately: `kill $(cat tools_bb7/m2/coq/pubsync.pid)` (if stopped in the middle of an export, check `git status` in pubrepo and discard uncommitted changes with `git checkout -- . && git clean -fd coq/proofs certs` before resuming)
- To sync once by hand: stop pubsync, run `pubrepo/scripts/export_results.sh` with the same arguments as EXPORT_ARGS in pubsync.sh, check the contents, then commit and push.

## 2026-12-01: additional Vast hosts (vast1/vast2) and N hosts
- See VAST.md for details, the stop procedure and costs.
- coqfeed.sh re-reads the host list in hosts.tsv (host_a, host_b, vast1, vast2) every round. The shared part is feedlib.sh. The old version is coqfeed.sh.bak-20261201.
  - A label goes to the active host with the least remaining work (only when below 3 h, as before).
  - rebalance: if a vast host's remaining work is less than 0.7 × the common completion time T* (total remaining / total speed), unstarted files of host_a/host_b (from the back of queue/long, then from the back of queue/) are moved via host_c (md5 check; the .v is removed first, so it does not collide with a worker's claim). Moves are recorded in state/moves.log.
  - The results/done/logs of vast hosts are rsynced every round to vast_hosts/<label>/ (host_c) and host_a BASE/vast_copy/<label>/. The final audit and pubsync read these copies.
- Environment variables were added to worker.py / progress_host.py / prep_batch.sh (BB7_NOSYSTEMD, BB7_COQBIN, BB7_BUSYCOQ, BB7_HOST, BB7_RATE). When unset they behave as before, so ~/bb7coq/bin on host_a/host_b was not updated (old versions are *.bak-20261201).
- The coqfeed start command is the same as before. vast_guard.sh (30 h hard stop) is started following VAST.md.
