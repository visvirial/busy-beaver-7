# Procedure for switching the public repository to the bitpack checker (SWITCHOVER)

Written: 2026-12-01. Target: github.com/visvirial/busy-beaver-7 (local clone: `tools_bb7/pubrepo`).

The preparation is done on branch `bitpack` (worktree `$WORK/pubrepo-bitpack`). It has not been pushed yet.
This procedure is for the main session to run after the main Coq run (TC.v) has finished and the last pubsync is done.

## 0. Contents of branch `bitpack`

The commits in `git log main..bitpack` are:

| Commit | Contents | Handling at switchover |
|---|---|---|
| `Add the bitpack checker ...` | `coq/framework/{Chunk,BP,BPTC}.v`, `tools/gen_chunk.py`, framework README, `build.sh` | cherry-pick |
| `Render the proof files from certs/ ...` | `scripts/gen_bitpack.py`, `check_sources.py`, `check_log.py`, `ci/ledger.py`, `ci/sample.py`, `export_results.sh`, 2 workflows | cherry-pick |
| `Document the bitpack checker ...` | README.md (STATUS section untouched), docs/method.md, coq/proofs/README.md, certs/README.md, tools/README.md | cherry-pick |
| `Regenerate coq/proofs for the bitpack checker ...` | proof files built from certs/ as of 10b280c (2,900 files) and the file/lemma columns of certs/ | **do not cherry-pick** (regenerate from the final certs/) |

The last, generated commit is a snapshot for verification. The final version is regenerated from the final certs/ in §2.

Key design points:

- `coq/proofs/` is the output of a pure function of `certs/` alone (`scripts/gen_bitpack.py`). `.idx` files are gone.
  - `check_sources.py` checks that "the tree is byte-identical to the generated output" and that "lemmas and certs rows correspond one to one" (re-read independently from the files).
- File names are `<shard>/<shard>_B<nnnn>.v`, one directory per shard.
  - One file takes about 45 s on the reference machine (1 core of host_c), with at most 300 lemmas.
  - Within a shard, machines are sorted by ascending estimated time (ties by TM string) and packed deterministically.
- The lemma form is:
  - Statement: `~halts (TM_from_str "<tm>") c0` (same as now)
  - Proof (TC): `apply (bp_TC2_spec _ T%N p%N |d| R|L)`
  - Proof (cycler): `apply (bp_CY2_spec _ T%N p%N n0%N)`
  - The per-lemma `Print Assumptions` and the final `ALL` are kept.
- Handling of d: for P > 4096, d is not used. d matters only when falling back to busycoq's check_TC (about 18% of TC with P ≤ 4096, and when the direct check fails). The value is passed through as is; this is stated in the README and gen_bitpack.py.
- An escape hatch `certs/legacy.txt` is provided.
  - A TM written on its own line there is emitted with the old `decide_TC_spec` (the tools/gen_coq.py format) into `<shard>_T<nnnn>.v`.
  - It is for certificates that bitpack rejects but TC.v accepts. Currently the file does not exist.
- The CI verification key is v2.
  - key = sha256(.v + 6 framework files + busycoq commit + Coq version)
  - The planner's cost is "estimated seconds on the reference machine × factor" (default 2.0).

## 1. Checking the preconditions (after COQ_ALL_DONE)

```sh
cd $WORK/tools_bb7/m2/coq
ls COQ_ALL_DONE && cat COQ_ALL_DONE                  # the main run has finished (no COQ_FAILED)
tail -5 pubsync.log                                  # contains "final sync done, exiting"
systemctl --user status bb7-pubsync.service | head -5   # inactive (dead)
pgrep -x pubsync.sh || echo "pubsync not running"
cd $WORK/tools_bb7/pubrepo && git fetch -q origin && git status -sb   # main == origin/main, clean working tree
```

- Confirm that the last pubsync has pushed the `[final]` commit (`git log -1 origin/main`).
- If a GitHub Actions verify run is in progress, wait until it finishes.
  - Check with `gh run list -R visvirial/busy-beaver-7 -w verify -L 3`.
  - Changing main while it runs does not break anything, because that run's keys (v1) are recorded as planned. But the work is wasted.

## 2. Create the final branch and regenerate all shards

The `pubrepo` working tree is used by pubsync, so work in a separate worktree.

```sh
cd $WORK/tools_bb7/pubrepo
git worktree add -b bitpack-final $WORK/pubrepo-final origin/main
cd $WORK/pubrepo-final
git cherry-pick <commit1> <commit2> <commit3>     # the top 3 in §0 (excluding the generated commit). Check with `git log --oneline main..bitpack`
```

- A conflict can only occur in README.md (the one paragraph just before the STATUS section). If so, use the bitpack wording. Keep the STATUS section from the final pubsync.

Regenerate the proof files and update the STATUS section.

- Use the official path. `export_results.sh` writes certs/, calls gen_bitpack.py, and runs up to `check_sources`.
- Use a copy of the pubsync cache; do not touch the hosts.

```sh
cp -a $WORK/tools_bb7/m2/coq/pubcache $WORK/pubcache-final
scripts/export_results.sh --cache $WORK/pubcache-final --src x:/x --host x:/a --host x:/b --host x:/c --host x:/d \
    --no-fetch --final --forbid USERNAME --forbid 'home\.' --forbid '/mnt[/]nvme' --forbid '/home[/][a-z]'
#   use the same "number" of --host as EXPORT_ARGS in pubsync.sh (currently 4) (with --no-fetch only the caches host1..hostN are read)
git diff --stat origin/main -- certs | tail -1     # the change in certs/ should be only the file / lemma columns (checked on the next line)
diff <(git show origin/main:certs/b000.tsv | cut -f1-9) <(cut -f1-9 certs/b000.tsv) && echo same-certs-b000
for f in certs/*.tsv; do diff -q <(git show origin/main:$f | cut -f1-9 | sort) <(cut -f1-9 $f | sort) >/dev/null || echo "DIFF $f"; done
python3 scripts/gen_bitpack.py --check && python3 scripts/check_sources.py .
git -C . ls-files | wc -l; scripts/ci/check_private.sh . || true   # untracked files are not checked, so run again after git add
git add -A coq/proofs certs README.md
scripts/ci/check_private.sh .
git commit -m "Regenerate coq/proofs from certs/ for the bitpack checker

Co-Authored-By: ..."                                # end with the 2 specified lines
```

Check:

- `export_results.sh: OK` is printed, and `EXPORT lemmas=` in the output matches the lemma count of the final pubsync.
- Columns 1-9 of all certs match origin/main as a set (only the order and the file/lemma columns change).

Regenerating now (10b280c, 68,707 lemmas) gives 2,900 files. With the final ~84k lemmas, about 3,500 files are expected.

## 3. Full local verification (once host_b / host_a are free)

### 3.1 Estimated time

Measurements are from 1 core of host_c, nice 19, 2 in parallel.

| Item | Value |
|---|---|
| wall per file | 0.99 × the estimate |
| per lemma | mean 2.05 s (Qed + Print Assumptions + amortized loading) |
| RSS | max 719 MB/process |

The overall estimate:

| Target | Estimate (reference machine) |
|---|---|
| current certs (68,707 lemmas, 2,900 files) | **38.4 core-h** |
| final (~84k lemmas, extrapolated proportionally to the added TC) | **about 47 core-h** |
| worst case (230k lemmas extrapolated with the same mean) | about 128 core-h |

The final value can be checked with `python3 - <<<'import sys; sys.path.insert(0,"scripts"); import gen_bitpack as g; b=[]; _,_,e=g.plan(".",b); print(sum(s for n,s in e.values())/3600)'`.

- With host_b 16 threads + host_a 12 threads, 28 in parallel in total, it takes about 1.7-2.2 hours.
- With only 4 threads on host_b, about 12-15 hours.
- Under high load, host_b slows to about 80 s per file (about 1.8 × host_c). When measured on the evening of 12/01, it was sharing the machine with 15 daemon processes.

### 3.2 Procedure

Place the final tree on each host. Do not include `_build`. busycoq is a checkout of d7ff927.

```sh
cd $WORK
rsync -a --exclude _build --exclude .git pubrepo-final/ host_b:bitpack_full/repo/
rsync -a busycoq_pin/ host_b:bitpack_full/busycoq/          # d7ff927 (cloned from github; verify/ confirmed byte-identical to coqopt/lib)
```

- Put the same on host_a (path e.g. `$SCRATCH/bitpack_full`).
- Split the files not by shard but by alternating through the file list (so the load is balanced).

```sh
cd $WORK/pubrepo-final
python3 scripts/ci/ledger.py keys --coq-version x | sort -t$'\t' -k4,4nr | cut -f1 > /tmp/all_files.txt   # heaviest first
awk 'NR%7<4' /tmp/all_files.txt > host_b.list ; awk 'NR%7>=4' /tmp/all_files.txt > host_a.list            # split 4:3
```

- On each host, run build.sh several times, "-j 8 and MemoryMax=8G per scope".
  - 0.75 GB × 8 = 6 GB fits.
  - build.sh shares `_build/summary.tsv`, so each scope uses its own copy of the tree.

```sh
# example for host_b: 2 scopes x -j 8 = 16 threads
ssh host_b 'cd ~/bitpack_full && for k in 0 1; do rsync -a --exclude _build repo/ repo$k/; done'
ssh host_b 'cd ~/bitpack_full && awk "NR%2==0" host_b.list > l0 && awk "NR%2==1" host_b.list > l1'
ssh host_b 'cd ~/bitpack_full && for k in 0 1; do (cd repo$k && nohup systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 \
   -E PATH=$HOME/.opam/default/bin:/usr/bin:/bin -E BUSYCOQ=$HOME/bitpack_full/busycoq \
   nice -n 19 scripts/build.sh -j 8 $(sed "s|^|coq/proofs/|; s|$|.v|" ../l$k) > ../build$k.out 2>&1 < /dev/null &); done'
```

- With many files, the argument length approaches ARG_MAX. About 2,000 files × 30 characters is no problem.
- It is safest to build the library once with `--framework-only` before starting. If started in parallel, each copy builds its own.
- Example of a watcher:

```sh
watch -n 300 'ssh -n host_b "cd ~/bitpack_full; for k in 0 1; do echo \$(wc -l < repo$k/_build/summary.tsv) \$(awk -F\"\\t\" \"\\\$2!=\\\"OK\\\"\" repo$k/_build/summary.tsv | wc -l); done"'
```

When finished, check the last line of each `build*.out` (`N proof files, 0 failed, M lemmas checked`).

- Collect all summaries and confirm that the number of OK files equals the total number of files and that the total number of lemmas equals the number of certs rows.
- `scripts/check_log.py` runs on each log inside build.sh.
- In addition, tally the axioms over all logs and confirm they are only those in the allowlist.

```sh
cat repo*/_build/logs/*/*.log | grep -E '^[A-Za-z0-9_.]+\.[A-Za-z0-9_]+ :' | cut -d' ' -f1 | sort | uniq -c
# expected: only PrimInt63.{add,eqb,int,land,lsr,ltb,mul,sub}, Uint63.eqb_correct, Uint63.eqb_refl
```

If there is a FAIL:

- Identify the lemma with `Error:` in that file's log.
- Fix it in one of two ways:
  - (a) Correct T in certs (e.g. when the find_cycle start point of a cycler is off).
  - (b) Put that TM in `certs/legacy.txt`.
- Then redo the generation in §2. Legacy machines pass with TC.v, so (b) is certain to work.
- Do not push while even one FAIL remains.

After verification, delete `~/bitpack_full` on the hosts (and on host_a).

## 4. Applying to main, and CI

```sh
cd $WORK/pubrepo-final
git log --oneline origin/main..HEAD        # 4 commits (3 cherry-picks + 1 generated)
git push origin bitpack-final:main         # fast-forward (origin/main must not have moved since §2)
```

- pubsync has already exited, so after the push bring the `pubrepo` working tree in line with `git -C $WORK/tools_bb7/pubrepo pull --ff-only`.
- **About the ledger**:
  - The key format changes from v1 to v2 (.idx is gone and the framework becomes 6 files). So every file is treated as unverified and everything is re-verified.
  - The old v1 rows stay in ledger.tsv (harmless). "verified / total" in summary.md counts only the new keys.
  - To keep the record of the old format, before the push make a commit that copies `verified/ledger.tsv` on ci-verified to `verified/ledger-v1-tcv.tsv`. This is a write to GitHub, so it is up to the main session.
- **Estimated time on Actions**:
  - Measured on GitHub runners, the old format ran at 2.37e6 it/s/core (host_c: 3.33e6). So a runner is about 1.4 × slower than host_c.
  - For the current 68,707 lemmas: 38.4 core-h × 1.4 ≈ 54 runner core-h.
  - With the planner factor 2.0, the 2,900 files are split into 20 jobs (each about 1 hour × 4 cores). With max-parallel 10, that is **about 2-3 hours of wall time**, a size that finishes in a single verify run.
  - Even the final (~84k lemmas) is about 66 runner core-h, about 30 jobs, about 3-4 hours of wall time.
  - The measured ratio appears in summary.md as "runner time / reference estimate". If it is far from 2.0, adjust it with the `factor` input of workflow_dispatch.
- The ci.yml sample picks 3 lemmas (estimated 5 s or less) from certs, so it finishes in a few minutes.

## 5. About pubsync

- pubsync.sh does a last sync after COQ_ALL_DONE and **exits by itself**. So pubsync does not need to be changed for the switchover.
- If pubsync is restarted in the future (e.g. for additions after M2):
  - `scripts/export_results.sh` on main is already in the new format. It builds only certs/ from the hosts and regenerates coq/proofs/ with `gen_bitpack.py`. So pubsync.sh can be used as is.
  - The "unexpected paths staged" regex in pubsync.sh (`coq/proofs/[br][0-9]{3}/|certs/[br][0-9]{3}\.tsv$|README\.md$|halters/`) also matches the new file names.
  - However, if `certs/legacy.txt` is used, add `certs/legacy\.txt$` to the regex.
  - New proofs come with renumbering of files (because a shard is packed in order of estimated time). With each addition, the keys of the later files in that shard change and are re-verified. The CI load is small, so this is fine.
- The old-format path (publishing the hosts' .v.gz as is) remains only in export_results.sh before the switchover commit on main. If pubsync is run before the switchover, the one in `pubrepo` (main) is used as is, so it works as before.

## 6. Rollback

If a problem appears after the push (CI failure, a reported issue, etc.):

```sh
cd $WORK/tools_bb7/pubrepo && git pull --ff-only
git revert --no-edit <generated commit> <docs> <render> <framework>     # the 4, newest first
python3 scripts/check_sources.py . && git push origin main
```

- The revert restores the old-format files (.v + .idx) and the old scripts.
- The keys also go back to v1, so the v1 rows remaining in the ledger become valid again and no re-verification happens.
- Do not force-push (to avoid rewriting the public repository's history).
- A partial rollback (only some machines in the old format) can be done with `certs/legacy.txt`. See §3.

## 7. Verified items (2026-12-01, branch bitpack)

Commits on branch `bitpack` (oldest first, none pushed):

```
975a2fd Add the bitpack checker (Chunk.v, BP.v, BPTC.v) to coq/framework
f05ed02 Render the proof files from certs/ for the bitpack checker
3b9426f Document the bitpack checker in README and docs
b8188e5 Regenerate coq/proofs from certs/ for the bitpack checker
```

- **Full regeneration and compilation of 3 shards (host_c, nice 19, MemoryMax=8G, -j 2)**:
  - Targets: b008 (cycler 6), b016 (cycler 5), b126.
  - All 206 files, 4,743 lemmas were OK (`build.sh`'s check_sources → coqc → check_log).
  - Total wall 9,723 s vs. the estimate 9,840 s, i.e. 0.99 ×. Total Qed 8,832 s, max RSS 719 MB.
- **A 4th shard (host_b, Coq 8.20.1 from a different OCaml build, -j 3 under high load)**:
  - All 86 files, 1,898 lemmas of b000 (cycler 2) were OK. Wall was 1.29 × the estimate.
- **TM sets**: for all 4 shards, the set of TMs in the compiled lemmas matched the set of TMs in certs exactly (one to one in each shard).
- **Print Assumptions**: across all logs, only PrimInt63.{add,eqb,int,land,lsr,ltb,mul,sub} and Uint63.eqb_correct / eqb_refl (for b000: 1,898 lemmas + 86 ALL = 1,984 blocks).
- **Negative controls (full path: modify certs → gen_bitpack.py → build.sh) all failed**:
  - The following 9 failed at Qed, and every Error pointed at the modified lemma: T=1000, P+1, P−1 (P>1e5), sign flip of d (P≤4096), |d|+1 (P≤4096), a TC hint for a halting machine, a post-halt T for a halting machine, n0=1 for a cycler, T=1000 for a cycler.
  - The following 2 were rejected by gen_bitpack.py: kind set to CYCLER with d≠0, an invalid TM.
  - The following 4 were detected by check_sources.py / check_log.py: rewriting only T in the proof line, inserting `Definition c0` (check_log: "unexpected line"), hiding code in a header comment, modifying the lemma column of certs.
  - In the unmodified state, check_sources reported 0 problems.
- **The legacy.txt path**: putting 2 TC machines + 1 cycler into legacy produced `_T0001.v`, which compiled with TC.v and passed check_log. Removing them goes back to the original 2,900 files.
- **export_results.sh**:
  - Ran with `--no-fetch` on a copy of the pubsync cache.
  - certs and the proof files were byte-identical to the generated output on the branch. STATUS was updated as well, and it ended with `OK`.
- **Other checks**:
  - check_private.sh: OK.
  - Columns 1-9 of all certs were the same as main (only the file / lemma columns and the order changed).
  - ledger.py plan: 2,900 files, 76.7 runner core-h (factor 2), giving 20 jobs.
- **Pinned busycoq commit**:
  - Cloned d7ff927 from github into `$WORK/busycoq_pin`.
  - The 12 files used were byte-identical to coqopt/lib (resolves the open item in coqopt README §5.8).
  - The submodule of pubrepo is left uninitialized. build.sh uses it via `BUSYCOQ=$WORK/busycoq_pin`.

The raw measurement data is in `tools_bb7/coqopt/switchover_results/`.

| File | Contents |
|---|---|
| `rss.tsv` | per-file wall and RSS on host_c |
| `summary3.tsv` | build.sh results |
| `host_b_results/` | results for b000, negative-control results and logs |
| `negctl.py` | negative-control script |
| `analyze.py` | aggregation |

- The host_b work area `~/bitpack_sw` has been deleted. host_a was not used.
- `_build/lib` and `_build/logs` in worktree `$WORK/pubrepo-bitpack` are kept.
