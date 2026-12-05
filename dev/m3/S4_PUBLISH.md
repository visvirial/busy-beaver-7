# Importing the M3 stage 2 (S4) bouncer results into the public repo: steps for publication day (prepared 2026-12-04)

On the day the S4 production run finishes (expected the morning of 12/05), run the following from top to bottom. **Push and posting only after the user approves**.
It has the same shape as the S3 import (`PUBREPO_RESULT.md`).

## 0. What is already prepared

| item | location |
|---|---|
| branch `bouncers-s4-prep` (2 commits on top of bouncers-s3 = 9d9f3143, not pushed) | worktree `$WORK/pubrepo-s4prep` |
| import script (outside the repo; knows the M3 paths) | `$WORK/tools_bb7/m3/s4pub/import_s4.sh` |
| filling in the document placeholders | `$WORK/tools_bb7/m3/s4pub/fill_s4_docs.py` |
| making the split lists for local Coq verification | `$WORK/tools_bb7/m3/s4pub/split_lists.py` |
| run_host.sh / watch.sh used in the S3 local verification (reused) | `$WORK/pubrepo-bouncers-work/` |

The 2 commits on the branch:

1. `Accept stage-2 bouncer certificates` — scripts and CI:
   - `gen_bouncers.py`: stage-2 shard names `sNNNN_s2` (`certs/bouncers/sNNNN_s2.certs.gz`, files `sNNNN_s2/sNNNN_s2_X<nnnn>.v`).
     Stage-2 files are packed to about 300 s per file (stage 1 stays at 60 s).
     Per-stage lines `# stage <k> machines <n> sha256 <h>` are added to the manifest and compared by check.
     A stage-1-only manifest without per-stage lines still passes.
     It was confirmed that the 13,279 stage-1 lines (est_ms, sha256) **do not change by a single byte**.
     So the ledger's v3-bouncer keys do not change either, and no re-verification of stage 1 happens.
   - Accept the empty certificate list `[]` (CERTRE in `gen_bouncers.py` and B_DEF in `check_log.py`).
     **S4 has certificates with `sh = []`** (in the pilot, 1 machine in s0003, `1RB0RC_1LC1RA_0RG0LD_1LA0LE_0RD0RF_1LD---_1RE1RC`).
     In M3's Coq this is OK as `[]%N`. With the old scripts make_bouncer_certs stops with "malformed".
   - `make_bouncer_certs.py --mode s4 [--decided FILE]`:
     - Writes `sNNNN_s2.certs.gz`. No file is created for shards with 0 decided machines.
     - Existing files of the same stage are deleted before writing.
     - Stops if a machine overlaps with one in the other stage.
     - Checks that the whole set matches FILE.
   - `sample.py --bouncer-s2-lemmas 1` (1 lemma from stage 2, est ≤ 20 s). Used by the smoke test in ci.yml. Not drawn if there is no stage 2.
2. `Document stage 2 of the bouncer run (placeholders)` — README / certs/README / docs/method.md.
   Numbers are placeholders such as `@S4_DECIDED@`, and **this commit is rebuilt on publication day** (step 5 below).

The Coq framework (`coq/framework/*.v`), build.sh, ledger.py, and verify.yml are **not changed**.
S4 is also compiled with M3's lib (whose content is md5-identical to the repo's BouncersVM*.v / BouncersT72I.v) and the same lemma form. The only differences are the lemma names (`nh_<tm>` → `nh_<i>`) and the number of lemmas per file.

## 1. Confirm S4 has finished

```bash
cd $WORK/tools_bb7/m3/run
./status.sh                         # STATUS: DONE s4 1000/1000 ...
./status.sh --full | tail -20       # FAILED is 0
ls state/s4.ALL_DONE && cat state/gates_s4.txt 2>/dev/null | tail -5
python3 m3.py gates --mode s4       # G5/G6
```

## 2. Recheck on host_c (C5) → decided_s4.txt

```bash
cd $WORK/tools_bb7/m3/run
nice -n 19 python3 m3.py final --mode s4 --require-all     # 10-20 minutes (S3 took 6 minutes)
cat results/final_s4.txt            # should be "FAILED lemmas 0, errors 0"
wc -l results/decided_s4.txt        # about 81,000 (pilot 324 machines/4 shards × 1000)
LC_ALL=C comm -12 results/decided_s3.txt results/decided_s4.txt | wc -l    # 0 (confirmed 0 on the pilot)
```

- With `--require-all`, shards that have s4in.txt (the S4 input made by S3) but no s4.ok are counted as MISSING.
  In S3, s4in.txt is non-empty for all 1000 shards (2,419,091 machines in total).
- If final reports BAD, stop. Examine that shard's `results/sNNNN/s4/`.

## 3. Bring the branch up to date

If bouncers-s3 has been pushed, rebase onto its tip; if it has been merged into main, rebase onto origin/main.
If bouncers-s3 is still 9d9f3143, nothing needs to be done.

```bash
cd $WORK/pubrepo-s4prep
git status --short                  # empty (_build/ is ignored)
git log --oneline -3                # the top 2 are the 2 prep commits
git fetch -q origin 2>/dev/null || true
# example: if bouncers-s3 has extra commits
git rebase bouncers-s3              # conflicts, if any, should only be around README's STATUS
```

## 4. Import (data)

```bash
cd $WORK/pubrepo-s4prep
DOCS=$(git rev-parse HEAD)          # save the document (placeholder) commit
git log -1 --format=%s $DOCS        # should be "Document stage 2 of the bouncer run (placeholders)"
git reset -q --hard HEAD~1          # put the data in first, then reapply the documents on top
TMPDIR=$WORK $WORK/tools_bb7/m3/s4pub/import_s4.sh $WORK/pubrepo-s4prep 2>&1 | tee $WORK/s4pub_import.log
```

What import_s4.sh does (all at nice 19, at most 4 processes, about 3-5 minutes):

1. Checks that final_s4.txt is `FAILED lemmas 0, errors 0`, that s4.ok exists for every shard, and that there is no overlap with S3.
2. Runs `make_bouncer_certs.py RESULTS --mode s4 --decided results/decided_s4.txt`, then `gen_bouncers.py manifest -j 4`.
3. Checks the per-stage lines of the manifest. Stage 1 must match sha256(decided_s3.txt) = 3b932d43…, stage 2 must match sha256(decided_s4.txt).
4. Runs `check_sources.py` and `check_private.sh`, and confirms 0 hits for `git grep -nIE 'USERNAME|host_a|host_b|vast|akash|/home[/]|/mnt[/]|host_c'`.
5. Simulates the CI plan. With stage 1 already in the ledger and stage 2 pending, it prints job counts and wall clock for factor 2.0 and 1.81.

Then:

```bash
git add certs/bouncers
git status --short | head           # only M certs/bouncers/files.tsv and A certs/bouncers/sNNNN_s2.certs.gz
N=$(sed -n 's/^# stage 2 machines \([0-9]*\) .*/\1/p' certs/bouncers/files.tsv); printf "%'d\n" $N
git commit -F - <<EOF
Add $(printf "%'d" $N) stage-2 bouncer certificates

Stage 2 of the bouncer run ran bouncer7 again, with a budget of 10^9 steps and 2^20 cells and at most 100
candidates, on the 2,419,091 machines that stage 1 left undecided with at least 5,000 tape records and at most
200 candidates. The certificates of the machines it decided and proved in Coq are copied unchanged by
scripts/make_bouncer_certs.py --mode s4 into certs/bouncers/<slice>_s2.certs.gz; files.tsv now also lists
the stage-2 proof files and the machine count and set hash of each stage. No stage-2 machine has a stage-1
certificate.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01WFyHvs3X8YnCcmNGiqPsw6
EOF
```

(Replace Co-Authored-By and Claude-Session with what the system-reminder of that day's session specifies.)

## 5. Checking in Coq (repository layout): plan

**All S4 lemmas have already passed Coq inside M3**.

- Conditions: Coq 8.20.1, the same lib and the same lemma text, 10 lemmas per file, timeout 7200 s.
- bbatch check confirmed Closed, no axioms, and that the TM strings match the shard input, and `m3.py final` rechecked on host_c.

Compiling everything again in the repository layout is estimated as follows.

- **About 935 reference core-h**: the gen_bouncers estimate. One free host_c core ≈ 1.0x. The pilot's 324 lemmas = 3.7 core-h, multiplied by 250.
- With the measured Qed totals on the M3 hosts (1.6x including load), about 1,490 core-h.

S3 took 403 core-h / 8.1 h. From here, two options:

### Option A (recommended, fast): 1% sample + full verification in CI

- Pick 1 in 100 stage-2 files (about 108 files, about 810 lemmas, about 9 core-h) and compile them with the repo's build.sh.
  - S4 will be done and the hosts free, so with host_b 26 + host_a 9 + host_c 6 (host_c equivalent) it takes **about 15-20 minutes**.
  - On host_c alone with 4 in parallel, about 2.5 h.
- What about everything: after push, the verify workflow compiles everything (step 7 below). The ledger (ci-verified) becomes the verification record for all of them.
- The README says honestly "all compiled in-run, 1% compiled beforehand in the repository layout, all by the verify workflow" (wording A in step 6).

### Option B (same claim as S3): compile everything locally

- About 935 core-h. With host_b 30 + host_a 15 + host_c 8 = about 47 cores in host_c terms, **about 20 h**.
  - host_a is about 0.58x host_c per core, so 15 jobs ≈ 9. host_b has 30 jobs, but effectively about 26 under load.
- Memory: peak RSS of S4 files (300 s, mean 7.5 lemmas) is ≤ 1.03 GB with M3's 10-lemma files. Even 30 jobs on host_b stay within 31 GB.
- Adding rented hosts (vast/akash) would shorten it. But the rule is "return them as soon as done", and they are assumed to be returned when S4 ends.
  To use them, ask the user to decide on renting anew.
- The README can say "everything compiled beforehand" (wording B in step 6). Push is delayed by 1 day.

### Option C (user decision 2026-12-04): compile everything on Akash

- **User's decision (12/04 16:3x)**: option C. Compile everything (about 935 reference core-h) beforehand on Akash, and write "everything compiled beforehand" in the README (wording B in step 6).
- **Hosts**: use the Akash hosts used for S4 (akash1, ak2-ak9) as they are. Coq 8.20.1 is in /root/.opam/bb, and the S4 lib is already built.
  - Near the end of S4, retire → destroy the 3 Vast machines (return them first because they are expensive). For Akash, when S4 jobs run out, do `m3.py retire akN --drain`, then keep them for verification instead of returning them.
  - If not enough, add more from cheap providers with $WORK/akash/autolease.sh.
- **Expected**: 9 Akash machines ≈ 384 vCPU, about 0.5 host_c per vCPU → about 190 host_c cores → **about 5 h, about $7**. Keeping v60 (Vast) makes it about 3.5 h.
- **Steps**: in the run steps below, replace distribution to hosts and starting with Akash versions.
  - `split_lists.py repo . akash1:15 ak2:56 ak3:56 ak4:56 ak5:15 ak6:15 ak7:15 ak8:56 ak9:56` (without `--every`)
  - Distribution: `rsync -a -e "ssh -F $WORK/tools_bb7/m3/run/vast/ssh_config" snap.tar akN:/root/bbverify/`
  - Start: `ssh -n -F .../vast/ssh_config akN 'cd /root/bbverify && tar xf snap.tar && REAL_COQC=/root/.opam/bb/bin/coqc setsid nohup nice -n 19 ./run_host.sh list_akN.txt SLOTS > run.log 2>&1 &'`
  - First try one file on one machine, to check that run_host.sh / coqc-rss do not assume systemd or a coqc on PATH.
- After collecting the results, close each Akash deployment with `$WORK/akash/akash.py close DSEQ` and remove it from vast/instances.tsv. If it looks like it will pass the guard's hard stop (12/05 18:00), consult the user before extending.

### Run steps (common to options A/B; same method as S3's pubrepo-bouncers-work)

```bash
REPO=$WORK/pubrepo-s4prep; W=$WORK/s4verify; mkdir -p $W/repo && cd $W
git -C $REPO archive HEAD | tar x -C repo                   # the committed state (after the data commit)
mkdir -p repo/busycoq && git -C $WORK/busycoq_pin archive HEAD | tar x -C repo/busycoq   # pin d7ff927
#   (not a git checkout, so build.sh only prints a WARNING on the pin check; the content is the pin's archive)
cp $WORK/pubrepo-bouncers-work/{run_host.sh,coqc-rss} $W/
# option A: 1%                          option B: drop --every
python3 $WORK/tools_bb7/m3/s4pub/split_lists.py repo . host_b:26 host_a:9 host_c:6 --every 100
tar cf snap.tar repo run_host.sh coqc-rss list_*.txt && sha256sum snap.tar > snap.sha256
# distribution (same place as S3)
ssh -n host_b 'mkdir -p ~/bbverify'; rsync -a snap.tar host_b:bbverify/ && ssh -n host_b 'cd ~/bbverify && tar xf snap.tar'
ssh -n host_a 'mkdir -p $SCRATCH/bbverify'; rsync -a snap.tar host_a:$SCRATCH/bbverify/ && ssh -n host_a 'cd $SCRATCH/bbverify && tar xf snap.tar'
# start (inside tmux; one per host; host_c with 8 threads, nice 19, scope)
ssh host_b  -t 'tmux new -d -s bbverify "cd ~/bbverify && nice -n 19 ./run_host.sh list_host_b.txt 26 > run.log 2>&1"'
ssh host_a -t 'tmux new -d -s bbverify "cd $SCRATCH/bbverify && nice -n 19 ./run_host.sh list_host_a.txt 15 > run.log 2>&1"'
cd $W && REAL_COQC=$HOME/.opam/bb/bin/coqc systemd-run --user --scope -q -p MemoryMax=11G -p MemorySwapMax=0 \
  nice -n 19 ./run_host.sh list_host_c.txt 6 > run.log 2>&1 &
```

- coqc on host_a/host_b is the one on PATH (same as S3). For S3, host_a also ran with docker `coqorg/coq:8.20.1`. To include at least one run in the same environment as GitHub, run the host_a part of option A in docker.
- Watcher: adapt `$WORK/pubrepo-bouncers-work/watch.sh` to W and use it (every 10 minutes; ends on FAIL / dead process / completion).
- Pass conditions:
  - Every line of summary is `OK`, and the sum of `lemmas N` matches the number of lemmas in the lists.
  - `awk -F'\t' '$2!="OK"' summary_*.tsv` is empty.
  - peak RSS (rss.log) is below 2 GB.
- Collect results in `$WORK/pubrepo-s4work/results/<host>/` (summary, rss.log, run.log, logs.tar.gz). Delete bbverify on each host.

## 6. Filling in the documents and committing

```bash
cd $WORK/pubrepo-s4prep
git cherry-pick $DOCS               # the placeholder document commit (the HEAD saved in step 4)
# wording for option A (K = number of sampled files, L = their lemmas, H = core-h, X = measured/estimate ratio; filled from the results of step 5)
python3 $WORK/tools_bb7/m3/s4pub/fill_s4_docs.py . \
  --status-check 'The stage-2 lemmas were compiled in the bouncer run itself (the same checker and lemma text, files of 10 lemmas, every log checked: no failure, no assumption); in the repository layout, K of the stage-2 files (every 100th, L lemmas) were compiled with `scripts/build.sh` before the commit, and the `verify` workflow compiles every file (ledger on the `ci-verified` branch).' \
  --local-check 'The sample of K stage-2 files compiled before the commit (L lemmas, no failure) took H core-hours (X times the estimate).' \
  --method-check 'in the repository layout, every 100th stage-2 file was compiled with `scripts/build.sh` before the commit, and the `verify` workflow compiles all of them.'
# wording for option B
#   --status-check 'The stage-2 files were compiled the same way before the commit.'
#   --local-check 'The full local check of the stage-2 files (every one of them, no failure) took H core-hours on N hosts, W hours of wall time; peak RSS was R GB per coqc process.'
#   --method-check 'every one of them was compiled again, in the repository layout, with `scripts/build.sh` before the commit.'
git diff --stat; git diff README.md | head -80          # check the numbers and wording by eye
grep -rn '@[A-Z0-9_]*@' README.md certs/README.md docs/method.md   # should print nothing (fill checks this too)
nice -n 19 python3 scripts/check_sources.py . | tail -1 && scripts/ci/check_private.sh .
git commit -a -F - <<'EOF'
Document stage 2 of the bouncer run

README, certs/README.md and docs/method.md: the stage-2 run (inputs, decider limits, count), the
<slice>_s2.certs.gz files and the per-stage lines of the manifest, the stage-2 cost, and how the stage-2
proof files were checked before this commit.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01WFyHvs3X8YnCcmNGiqPsw6
EOF
git log --oneline -5
```

- Check the README wording:
  - The term `tape records` (bouncer7's records column = number of recorded positions).
  - "(both stages **finished**)".
  - The total core-h (148 + 211 + the S4 estimate, rounded to the tens).
- fill sets `Last update:` to the current day (UTC).

## 7. Push (after user approval) and CI expectations

- Before pushing, report to the user: counts, hashes, results of the local check, CI expectations. **Do not push until approved**.
- CI (ci.yml) runs on every push.
  - check_sources (re-renders stage 2 too; sha256 over about +2.9 GB worth of text adds tens of seconds to a few minutes).
  - framework build.
  - sample (bitpack 3, stage 1 2, **stage 2 1 lemma** (est ≤ 20 s)).
- Expectations for verify.yml (unchanged). The plan was simulated with about 81,000 lemmas / 10,750 files, the pilot's est multiplied by 250:

  | condition | pending | runner core-h | jobs | per job | deferred | wall clock (max-parallel 10) |
  |---|---|---:|---:|---:|---:|---:|
  | factor 2.0 (default) | stage 2 only | 1,872 | 162 | ≤ 2.9 h | 0 | **about 49 h** |
  | factor 1.81 (measured) | stage 2 only | 1,694 | 162 | ≤ 2.65 h | 0 | about 45 h |
  | factor 2.0 | stage 1 also unverified | 2,295 | 161 | ≤ 3.6 h | 0 | about 58 h |
  | factor 2.0, max_jobs 60 | stage 2 only | about 1,200 of 1,872 | 60 | 5 h | 4,264 files → next run | about 30 h + next run about 17 h |

  - Comparison with S3: 383 runner core-h, 48 jobs × about 2 h, about 10 h. S4 is about 4.5x that.
  - Relation to GitHub Actions limits:
    - Jobs have a 6 h limit; the plan is at most 5 h, stop-after 5 h, hard-end 5.5 h. Within the limit.
    - The matrix is limited to 256 jobs; 162 jobs fit.
    - The limit for one workflow run is 35 days.
    - **None is exceeded**. It is a public repo, so there is no per-minute billing either.
  - Concern (unconfirmed): how matrix jobs waiting on max-parallel are handled if they wait more than 24 h.
    - The 24 h queue limit stated in the GitHub docs is about self-hosted runners.
    - If this is a worry, run it manually via workflow_dispatch with `max_jobs=60`, keeping one run to about 30 h.
      The rest becomes deferred and is picked up by the next day's cron run.
    - Or raise `max-parallel: 10` in verify.yml as far as the account's concurrency allows (about 25 h at 20).
    - The file was not changed this time.
  - Bumping cache/keys is **not needed**:
    - The v3-bouncer keys of the stage-1 files (manifest sha256 + framework + busycoq + coq) are unchanged, so the 13,279 ledger lines stay valid.
    - Stage 2 has new file ids and sha256s, so it becomes pending automatically.
    - The lib cache key is determined by `coq/framework/*.v`, `tools/gen_chunk.py`, `scripts/build.sh`, none of which changed.
  - The push trigger of verify is workflow_run after ci succeeds. The daily cron only queues in the concurrency group `verify`.
- After push, once verified/summary.md shows all stage-2 files as verified, the README statement holds.

## 8. Cleanup

- Delete `$WORK/s4verify` and `bbverify` on each host. Keep the results in `$WORK/pubrepo-s4work/results/`.
- Cleaning up the M3 run dir is RUNBOOK.md chapter 7.
- Copy the S4 result summary to the synced folder ($SYNC) after aggregation (no work inside it).

## Appendix: what was checked during preparation (2026-12-04)

- The pilot (results/s0000..s0003/s4, 324 machines) was imported with `import_s4.sh --pilot`.
  - make_bouncer_certs, the manifest, and the stage line hash (= sha256 of the sorted 324 machines, fc019558…) passed.
  - check_sources reported 0 problems, check_private OK.
  - It produced 4 shards, 43 files (1-21 lemmas per file, est 115-406 s).
  - The pilot certificates were **removed from the branch** (not committed).
- Overlap of S3 and S4: the intersection of the 324 pilot machines and decided_s3.txt is 0.
- Stage 1 unchanged: rebuilding the manifest with the new code, the 13,279 stage-1 lines matched the existing files.tsv (only one stage-1 line is added).
- With the repo's build.sh (Coq 8.20.1 / OCaml 4.14.2, host_c, 3 parallel, nice 19, scope MemoryMax=8G), 3 stage-2 files with 34 lemmas were compiled.
  - Targets: s0000_s2_X0001 (21), s0001_s2_X0003 (9), and s0003_s2_X0010 (4), which contains `sh = []`.
  - Result **3/3 OK, 34 lemmas, 0 failures**. check_log.py OK, `Closed under the global context` for each file, and `[]%N` also passed.
  - Time 504 + 634 + 572 = 1,710 s, 1.72x the estimate of 995 s (host_c at load about 22, nice 19).
- The publication-day flow (4 → 6) was tried end to end in a throwaway worktree using the pilot data.
  - The flow: reset → import_s4.sh --pilot → data commit → cherry-pick → fill_s4_docs.py.
  - No placeholders remained after fill, and check_sources / check_private were OK.
  - The trial worktree and pilot data were deleted.
- Negative cases: all of the following were caught by check.
  - Mixing a stage-1 machine into a stage-2 file (duplicate)
  - Tampering with a stage line
  - An invalid shard name `s0001_s3`
  - Renaming a stage-2 file to a stage-1 name
- S4 certificate size: about 33 KB per machine raw (S3: 5.7 KB), about 346 B/machine gzipped. For 81k machines, about 28 MB gzipped, about 2.9 GB rendered.
- Validity of the estimate formula: S4 pilot measured Qed / gen_bouncers estimate = 1.60 (1.69 for S3 on the same hosts).
  The formula applies to S4 as is (about 1.0x on a free host_c core).
