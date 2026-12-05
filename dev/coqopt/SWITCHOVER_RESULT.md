# Result of the switchover to bitpack (SWITCHOVER_RESULT)

Done: 2026-12-02 00:50–07:30 JST. The procedure of SWITCHOVER.md was carried out, changed to "prove all TC/CYCLER machines of M2 with bitpack, without waiting for the old-format main run to finish". **Nothing has been pushed.**

## 1. Summary of results

| Item | Value |
|---|---|
| Branch / worktree | `bitpack-final` / `$WORK/pubrepo-final` (5 commits on top of origin/main 163e2d5, fast-forward possible) |
| Machines | **233,138** (TC 232,846 + CYCLER 292). Exactly matches the TC/CYCLER lines of final_detect |
| shards | 129 (b000–b126, r000, r001) |
| Proof files | **11,098** (`coq/proofs/<shard>/<shard>_B<nnnn>.v`) |
| Lemmas | **233,138** |
| Failures | **0** (no FAIL / TIMEOUT / SKIP. All files EXIT 0, check_log OK) |
| legacy (TC.v) fallback | **0** (no `certs/legacy.txt`. Also 0 switches to T_m1) |
| Axioms | 244,236 Print Assumptions blocks (233,138 lemmas + 11,098 ALL). All contain only the 10 items PrimInt63.{add,eqb,int,land,lsr,ltb,mul,sub} and Uint63.eqb_refl / eqb_correct. 0 outside the allow list |
| TM set | TMs of the compiled lemmas = TMs of certs = TC/CYCLER of final_detect (1 to 1, kinds also match) |
| halters | Imported finalize's `halters_run/halters.tsv` (6,009 machines, step_check all ok). The README is also taken as is from the version finalize put into the pubrepo working tree |

Commits (`git log --oneline origin/main..bitpack-final`):

```
791dcf3 Prove all 233,138 TC/CYCLER machines with the bitpack checker
f853511 Build certs/ for every TC/CYCLER machine with scripts/make_certs.py
88535c8 Document the bitpack checker in README and docs        (cherry-pick of bitpack 3b9426f)
acf4248 Render the proof files from certs/ for the bitpack checker  (bitpack f05ed02)
2322bf4 Add the bitpack checker (Chunk.v, BP.v, BPTC.v) to coq/framework  (bitpack 975a2fd)
```

The snapshot commit b8188e5 was not brought in. The cherry-picks had no conflicts.

## 2. How the certificates were made (new: `scripts/make_certs.py`)

- Input 1: gpulin lines. Extracted the TC/CYCLER lines from host_a's `bb7m2/out/main/chunks/chunk_000NNN.tsv` (b000–b126) and `out/rerun/w/chunks/chunk_00000{0,1}.tsv` (r000, r001) (the same extraction as coqfeed's hand_out).
  - 233,138 lines in total, matching the TC/CYCLER lines of final_detect.tsv as a set. 0 duplicate TMs.
  - Also byte-identical to the existing `coq/src/*.tsv` (75 labels).
- Input 2: tcplan output.
  - For 75 labels (133,744 machines), the old main run's plan/*.tcplan (host_a, host_b, vast1, vast2) were reused. For labels planned on multiple hosts all values agreed, 0 contradictions.
  - For the remaining 54 labels (99,102 machines), tcplan (tools/tcplan.c, md5 identical to the main run) was run anew. host_b 24 parallel, host_a 14 parallel, 00:51–01:34, 23.3 core-h. All status OK, 0 NF and 0 HALT.
- The rules are the same as the old main run (TC uses T_min; for NF and machines given with --tm1, T_m1 = t0+3p+span+1000; CYCLER uses T = t0+p+span+1000, n0 = p+1).
  - make_certs.py checks that tcplan has confirmed t0, p, d, span, T_m1, n=|d|, p_found. `--expect final_detect.tsv` also checks the set of lines.
- Comparison with the old certs (163e2d5):
  - Of 105,985 lines, 105,894 match exactly in columns 1–9.
  - 91 lines changed only in T (proved with a fallback to T_m1 in the old main run; T_min this time). All passed with bitpack even with T_min.
  - The list is in `$WORK/bitpack_final_work/T_changed_vs_163e2d5.tsv`.
- `scripts/export_results.sh` was deleted. It only outputs machines proved with the host's TC.v, which contradicts the claims of the new README.
  - Instead, make_certs.py → gen_bitpack.py is the official path.
  - The mention of export_results.sh in a comment of check_private.sh was also fixed.
- README, docs/method.md and certs/README.md were updated to the final state.
  - The STATUS section now says "finished" and states that the old TC.v format was replaced (it remains in the history up to 163e2d5).
  - The description of the verification cost was also updated.
- Private information check:
  - `scripts/ci/check_private.sh`: OK (11,268 files).
  - Additionally git grep for `USERNAME|home\.|/mnt[/]nvme|/home[/][a-z]|host_a|host_b|vast`: 0 hits.

## 3. Verification (scripts/build.sh = check_sources → coqc → check_log)

- Setup:
  - host_b: 3 scopes × -j 8 = 24 parallel. After host_a's 2 scopes finished, spare 3 scopes (-j 8 each) were started one by one in place of host_b's finished scopes.
  - host_a: 2 scopes × -j 7 = 14 parallel. gpulin (halting search) was not touched.
  - Everything ran with `systemd-run --user --scope MemoryMax=8G MemorySwapMax=0` and `nice -n 19`. MemoryMax=8G is per build.sh (one scope).
  - Coq 8.20.1 (~/.opam/default on both hosts), busycoq d7ff927 (copy of busycoq_pin, HEAD checked).
- On each host the tree matched the committed tree in the sha256 of coq/ + certs/ both before and after compiling (ffe65c7f…).
- check_sources of each scope: `11098 proof files, 233138 lemmas, 233138 certificate rows, 0 problems`.
- The last line of build.sh was `0 failed` for all 8 scopes (233,138 lemmas in total).
- Tally (`$WORK/bitpack_final_work/final_check.py`, result in `final_check.out`):
  - All 11,098 summary lines are OK. The number of successful Qed in each log matches the number of lemmas.
  - The TM set and axiom results above come from this script.
- Time:

| Item | Value |
|---|---|
| Coq wall | 01:35:28 – 07:10:17 = **5.58 h** |
| Coq core-h | Sum of per-file wall: **205.5 core-h** (host_b 133.1, host_a 72.4) |
| Estimate (reference machine) | 147.9 core-h. Measured/estimated: host_b 1.30, host_a 1.59 (both hosts with all cores busy) |
| For reference: tcplan | 23.3 core-h |

- Logs were collected in host_c's `$WORK/bitpack_final_work/`.
  - `results_logs.tar.gz` (11,098 logs + summary + build*.out, 4.9 MB)
  - `results/*/summary.tsv`
- The work areas host_a `$SCRATCH/bitpack_final` and host_b `~/bitpack_final` have been deleted.

## 4. push

```sh
cd $WORK/pubrepo-final
git fetch origin && git log --oneline origin/main..HEAD     # 5 commits, and origin/main = 163e2d5
git push origin bitpack-final:main                          # fast-forward
git -C $WORK/tools_bb7/pubrepo checkout -- halters      # first discard the uncommitted changes finalize left (same content)
git -C $WORK/tools_bb7/pubrepo pull --ff-only
```

- Note: the working tree of `tools_bb7/pubrepo` has uncommitted changes to `halters/halters.tsv` and `halters/README.md` written by finalize.
  - Their content is identical to what is in 791dcf3.
  - So they have to be discarded with checkout (or stashed) before the pull.
- To keep the ledger v1 records, copy them on the ci-verified side before the push, as in SWITCHOVER.md §4.

## 5. Expected GitHub Actions re-verification (new key v2)

- The key changes to v2, so all 11,098 files become unverified.
- Running `ledger.py plan` on an empty ledger (factor 2.0, 4 cores/job, job-hours 5) gives:
  - 295.8 runner core-h, **75 jobs** (target about 60 min per job).
  - 0 deferred, fits in one verify run.
- max-parallel is 10, so about 8 waves.
  - If factor 2.0 is right, wall time is **about 8 hours**.
  - If the actual runner ratio is about 1.4, each job finishes in about 42 min: **about 6 hours**.
  - There is plenty of margin against the per-job limit (timeout 335 min).
- ci.yml (sample of 3 lemmas) finishes in a few minutes.

## 6. About pubsync

- **Recommended to leave it disabled.**
  - The new main has no `scripts/export_results.sh`.
  - So even if pubsync.sh is started by mistake, it fails at the export stage and commits nothing.
  - The old main run (TC.v) has also stopped, so there is nothing to sync.
- If more machines are added in the future (e.g. additional searches after M2), use the following procedure instead of pubsync.
  1. Rebuild certs/ with `scripts/make_certs.py` from the new gpulin lines and tcplan output.
  2. Regenerate the proof files with `gen_bitpack.py`.
  3. Verify with `build.sh`, then commit.

## 7. Cleanup candidates (kept this time)

| Host | Path | Content |
|---|---|---|
| host_a | `~/bb7coq/` | Scripts of the old main run |
| host_a | `$SCRATCH/bb7m2/coq/` | BASE of the old main run (in, plan, queue, results, logs, done, fail, vast_copy, src, etc.) |
| host_b | `~/bb7coq/` | Scripts and BASE of the old main run |

- `bb7m2/out` (final_detect, chunks) is an M2 deliverable, so it is meant to be kept.
- The old main run's plan/*.tcplan have been copied to host_c's `$WORK/bitpack_final_work/oldplan/`. All tcplan output is in `all.tcplan` (232,846 lines + reused duplicates).
- The old main run's results and fail were used for this decision but were not kept on host_c (they remain on the hosts).
- host_c's `$WORK/bitpack_final_work/` still contains:
  - `src/` (gpulin lines of 129 labels)
  - `final_detect.tsv(.gz)`
  - `lists/`
  - `tcrun/`
  - scripts

## 8. Observations

- host_b was under load 30–40 from other services throughout the work. So the wall time per file was 1.30 times the estimate.
- host_a, sharing with gpulin, was 1.59 times.
- In the old main run's results there was not a single case of Coq rejecting T_min (FAIL). BADAX / TIMEOUT were only due to vast2's infrastructure. This time too, all T_min passed with bitpack.
