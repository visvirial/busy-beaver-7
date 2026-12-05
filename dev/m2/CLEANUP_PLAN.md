# Cleanup and data retrieval after M2 and the Coq run (plan as of 2026-12-01 17:30)

When: do this only after every condition below is met.
1. `ALL_DONE` exists on host_a.
2. `COQ_ALL_DONE` exists on host_c, so audit.py has passed.
3. pubsync's last `--final` sync has finished.
4. M2-ext (the long halt search) is done. The host_a part runs until the user decides to stop it.

Destination: host_c `$WORK/tools_bb7/m2/data/`. Results end up in the synced folder ($SYNC) through `sync_results.sh`; large files stay in bb7work.

## host_a `$SCRATCH/bb7m2` (about 2.6 GB, as of 12/01)

| path | size | action | reason |
|---|---|---|---|
| out/final_detect.tsv.gz | est. ~15 MB | **move to host_c** | every TC/CYCLER/HALT row (certificate and step count): the main result of M2 |
| out/final_summary.txt, ALL_DONE, progress.tsv, master.log | small | **move to host_c** | counts, the per-batch verification record and the run log |
| out/verify/ (*.DONE, logs) | 22 MB | **move to host_c (tar.gz)** | proof that certcheck and hsim checked every certificate and halter |
| out/rerun/ (in.txt, w/DONE, driver.log) | small | **move to host_c** | record of the SPANMAX 2^20 rerun of the OUT rows |
| out/main/chunks/ | 987 MB | **delete only after extracting the residual list (below)** | raw gpulin output. Only the UNKNOWN rows are needed, as the M3 input |
| → new: residual_m2.txt.gz | est. ~70 MB | **make, keep on host_a and on host_c** | the ~12.39M UNKNOWN TMs: M3's input list (the same order as the batches) |
| out/all.txt | 592 MB | delete | concatenation of list/batches, can be rebuilt |
| list/batches/ | 593 MB | delete | rebuilt from bb7_holdouts_12662080.txt.gz by list/prepare.sh + shufkey.py (md5 in manifest.txt) |
| list/bb7_holdouts_12662080.txt.gz, manifest.txt, *.sh, *.py | 69 MB | **move to host_c** | the input list and the scripts that rebuild it |
| coq/results/, coq/plan/, coq/progress_all.tsv, coq/walls.tsv, coq/logs/ | about 10 MB | **move to host_c** | per-lemma results (PROVEN, Qed time), audit evidence, the plan and the timings |
| coq/done/ (*.v.gz, *.idx) | 4.6 MB | **move to host_c** | the original proof files (the same content is in pubrepo) |
| coq/vast_copy/ | 33 MB | delete after checking it matches host_c `m2/coq/vast_hosts/` | duplicate copy of the Vast hosts' results |
| coq/src, in, queue, run, outbox, fail, wlog | about 15 MB | delete | work queues and intermediate files |
| vast_stage/ | small | delete (right after M2 finishes) | temporary area for the Vast GPU installs |
| ext/in/, ext/sample.txt | 30 MB | in/ deleted after the Vast M2-ext finishes; sample.txt moved to host_c | sample.txt is the record of which machines the search covered |
| ext/host_a/ (chunks, logs, sample.txt) | grows | **move to host_c** when the host_a search is stopped, then delete | results of the long halt search |

## host_a home
| path | size | action |
|---|---|---|
| ~/bb7m1/ (gpulin sources and binaries, m2run/) | 5.7 MB | delete after the host_a M2-ext stops. The sources are already in host_c m1/ and pubrepo/tools |
| ~/bb7coq/ (hostd/worker copies) | 0.1 MB | delete after the Coq run ends (the originals are in host_c m2/coq) |

## host_b
| path | size | action |
|---|---|---|
| ~/bb7coq/base/ (done, results, plan, logs, …) | 23 MB | move results/, done/, plan/, logs/, walls.tsv to host_c `m2/data/coq_host_b/`, then delete ~/bb7coq entirely |
| ~/m3cb, ~/m3gap | 32 MB | delete when the M3 workflows finish (after copying any needed results into host_c m3/) |

## Vast
- The instances are destroyed when their work ends; destroying them deletes their data.
- The Coq hosts' results are already mirrored to host_c `m2/coq/vast_hosts/` every round.

## host_c (bb7work)
- m2/vast/state/xfer/: transfer copies of the chunks from the Vast GPUs. Delete after M2 finishes (host_a has the originals).
- m2/coq/pubcache/: cache of pubsync. Delete after the final sync.
- Stop the services after each job: `systemctl --user disable --now bb7-<name>` (see $WORK/SERVICES.md).

## Procedure (carried out by Claude when the time comes)
1. Make residual_m2.txt.gz on host_a (UNKNOWN rows of out/main/chunks, plus the rows still UNKNOWN after the rerun). Check that the count equals UNKNOWN in ALL_DONE.
2. Copy the "move to host_c" items with `ssh host_a tar -czf - ... | tar -xzf -`. Compare md5 on both sides.
3. Show the user the list of items to delete and their total size. Delete only after approval.

## Done 2026-12-02 10:50 (user approved)
- Copied to host_c m2/data/: host_a_m2_keep.tar.gz (md5 e76ff230..., 5,217 files: final_detect, summaries, logs, verify, rerun, input list + rebuild scripts, coq results/plan/logs/done, ext/sample.txt), coq_host_b.tar.gz (host_b ~/bb7coq/base results/done/plan/logs). host_a coq/vast_copy matched host_c coq/vast_hosts (12,986 files, md5).
- Deleted: host_a bb7m2/out/main, out/all.txt, list/batches, coq/, vast_stage/, ext/in/, ~/bb7coq; host_b ~/bb7coq; host_c m2/coq/pubcache; worktree pubrepo-bitpack and local branch bitpack. host_a bb7m2 is now 367 MB.
- Kept: host_a residual_m2.txt.gz, ext/host_a + ~/bb7m1 (host_a GPU search still running), host_c bitpack_final_work.
