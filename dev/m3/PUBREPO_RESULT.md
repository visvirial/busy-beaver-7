# Importing the M3 stage 1 (S3) bouncer results into the public repo (2026-12-04)

## 1. Branch and commits

- worktree: `$WORK/pubrepo-bouncers`, branch `bouncers-s3` (branched from main = 38fce28a). **Not pushed. No PR.**
- Commits (5, all with Co-Authored-By / Claude-Session lines):
  1. `a915e515` Add the bouncer checker to coq/framework
  2. `ecb38c6b` Render, build and check bouncer proof files
  3. `c1f3bb2c` Add 351,200 bouncer certificates (stage 1 of the bouncer run)
  4. `8a7852d1` Verify the bouncer proof files in CI
  5. `0f680d5b` Document the bouncer proofs

## 2. Design

### Adopted: commit compressed certificates, render the proof files at build/CI time (pinned by a sha256 manifest)

- `certs/bouncers/sNNNN.certs.gz` (1000 files, gzip -9, mtime 0): copies of the lines of bouncer7 `--certs` **unchanged**.
  `scripts/make_bouncer_certs.py RESULTS` builds them from results/sNNNN/s3/. It takes only machines that are OK in lemmas.tsv and
  stops if there is even one FAILED. It also checks agreement with decided.txt, no duplicates across the whole run, and the line format. 49 MB in total.
- `certs/bouncers/files.tsv` is the manifest. Line 1 is `# machines 351200 sha256 3b932d43…`, which equals `sha256sum decided_s3.txt`.
  After that, one line per file: `file lemmas est_ms sha256` (13,279 lines).
- `scripts/gen_bouncers.py`:
  - `render`: writes `_build/bouncers/<shard>/<shard>_X<nnnn>.v`. Does not write a body whose sha256 disagrees with the manifest.
  - `check`: re-renders everything and compares with the manifest. It also checks:
    - no duplicate machines
    - the count and hash of the set match the manifest
    - none of them is listed in `certs/*.tsv` (TC/CYCLER) or `halters/*.tsv`
  - `manifest`, `locate TM`.
  - Packing: per shard, sorted by estimated time (and TM), split at about 60 s and at most 100 lemmas. Determined by the certificates alone.
- Lemma shape (same as the body compiled in M3, except names changed to `nh_<i>` in the repo's style):
  `Definition sp_i … . Definition sh_i … . Lemma nh_i: ~halts (TM_from_str "<tm>") c0.`
  `Proof. apply (verify_bouncer_t72i_correct _ d n0%N n1%N sp_i sh_i). vm_cast_no_check (eq_refl true). Time Qed.`
  The file ends with `Definition ALL := (…). Print Assumptions ALL.`. Imports are the same as M3 (BouncersT72I → Individual72, in that order).
- Invariants checked every time in CI (check_sources.py in ci): the files verify compiles = the files determined by the committed data (sha256), the machine set = decided_s3.txt (hash).
  Each verify job renders its own files and checks them against the manifest sha256 at that time.

### Size (fresh clone `--single-branch`, excluding submodules)

| | main | bouncers-s3 | Increase |
|---|---:|---:|---:|
| size-pack | 27.00 MiB | 70.58 MiB | **+43.6 MiB** |
| whole clone (.git + checkout) | 133 MB | 226 MB | +93 MB |

For reference: raw certificates are 1.97 GB, rendered .v files are 2.2 GB (`_build/bouncers`, not committed).

### Rejected alternatives

- **Commit the .v files as is**: the checkout would be 2.2 GB. The pack would likely fit in about 100–200 MB with zlib, but CI checkouts and local clones would be too heavy.
- **Commit the certificates uncompressed (text)**: the pack is about the same as the gzip version, but the checkout would be 1.97 GB.
- **Commit compressed .v files**: most of the body is a copy of the certificate, so it would be stored twice. The rendering check gives the same guarantee.
- **xz**: 34 MB, 15 MB smaller than gzip (49 MB). But the convenience of zcat was preferred.
- **Compute the shift sequence on the Coq side to shrink the certificates**: rejected because it means redoing the Coq development and moving away from what has been verified.

## 3. Framework (origin and license)

- Used **unchanged** from busycoq d7ff927: `Bouncers.v` and its dependencies `Subtape.v`, `DirectedCompute.v`. Used from the submodule.
  `Bouncers` was added to the dependency closure in build.sh.
- Our own (this project, MIT): `BouncersVM.v`, `BouncersVM72.v`, `BouncersVMT72.v`, `BouncersT72I.v` (added to `coq/framework/`).
  - A 3-line license header in the same format as the existing files was added at the top: derived from Bouncers.v/TM.v/BB62.v, Maja Kądziołka's MIT, LICENSES/busycoq-MIT.txt.
  - The body without the header is byte-identical to M3's lib. `tail -n +4 | md5sum` is recorded in the framework README:
    - BouncersVM.v: 34e9594…
    - BouncersVM72.v: d713671…
    - BouncersVMT72.v: 2b86702…
    - BouncersT72I.v: 6e102d6…
  - BB72/Individual72 match the repo's versions in body (only the header differs).
- `Print Assumptions verify_bouncer_t72i_correct` is **Closed under the global context**.
  - check_log.py allows no axioms at all in bouncer files. The only allowed assumption block is the single `Print Assumptions ALL`, and its content must be Closed.
  - Upstream busycoq's `verify_bouncer_correct` uses functional_extensionality_dep, but ours does not.
- `build.sh --framework-only` builds 25 files (busycoq 15 + framework 10). 9 s on host_c.
- ledger keys:
  - The keys of bitpack files (v2) are unchanged. Confirmed that all 11,098 give the same value as main's ledger.py. bitpack will not be re-verified on GitHub.
  - Bouncer files use a new format `v3-bouncer`: manifest sha256 + the 4 files BB72/Individual72/Bouncers + busycoq + coq.

## 4. Verification results

- Used **the repository's own `scripts/build.sh` in the repository layout** (source check → lib build → render → coqc → check_log.py).
  Run on a snapshot whose sha256 matches the state just before the commit.

  | Host | Environment | Parallel | Files | Lemmas | Failures | core-h | Wall time |
  |---|---|---:|---:|---:|---:|---:|---:|
  | host_a | **docker `coqorg/coq:8.20.1`** (same image as GitHub, OCaml 4.13.1, default stack 8 MB) | 16 | 3,607 | 69,541 | 0 | 117.0 | 7.3 h |
  | host_b | Coq 8.20.1 / OCaml 5.4.1 | 30 | 5,830 | 114,821 | 0 | 242.1 | 8.1 h |
  | host_c | Coq 8.20.1 / OCaml 4.14.2, nice 19 | 6 → 7 | 1,690 + spare 2,152 | 32,915 + 133,923 | 0 | 43.5 | 4.8 h + 2.2 h |
  | **Total** | | | **13,279 / 13,279** | **351,200** | **0** | **402.6** | **8.1 h** (00:48–08:55 JST) |

- The file set matched the manifest exactly (no duplicates, nothing missing).
- All files check_log.py OK: EXIT 0, successful `Time Qed` = number of lemmas, a single Closed assumptions block, with the syntax check.
- peak RSS: 0.90 GB (host_a/docker), 0.84 GB (host_b), 0.83 GB (host_c).
- Estimates (relative to host_c): per file, host_c 0.98, host_a 1.85, host_b 2.38 times (the latter two include load). Calibration on 12 files on host_c: 591 s measured, 623 s estimated.
- **The stack issue**: the largest certificate (s0387_X0002) gives `Error: Stack overflow.` with the GitHub image's default 8 MB stack.
  It passes with an unlimited stack (59 s, 0.84 GB). build.sh tries `ulimit -s unlimited` and otherwise raises it to the hard limit.
  All 3,607 files passed in the docker run on host_a (default ulimit), so it should work on GitHub too.
- **Machine set**: re-rendered all files independently and extracted the TMs from the statements. 351,200 machines (no duplicates), which when sorted match decided_s3.txt exactly.
  The manifest hash also matches the sha256 of decided_s3.txt (3b932d43…).
- **Overlap**: **0** with each of the TC/CYCLER certs (233,138 machines), halters.tsv and halters_ext.tsv.
  This is built into check_sources.py, so CI checks it every time.
- Negative tests (host_c): confirmed that all of the following FAIL.
  - Altered certificates: n0+1, flipped direction, changed TM (Qed fails)
  - Added Axiom line, Admitted, removed Print Assumptions, redefined halts
  - Altered gz: check and render reject it
  - Duplicate lines, mixing into halters: detected by check
- The existing bitpack proofs (11,098 files) were not recompiled, because the .v files, the 6 framework dependencies and the ledger keys are all unchanged, and the GitHub ledger has verified 11,098/11,098.
  On the ci sample (bitpack 3 + bouncer 2), confirmed they pass with the new lib.

## 5. CI changes and the expected verify run

- ci.yml:
  - check_sources.py now includes the full re-rendering check of the bouncers. About 4 s with 8 in parallel on host_c. Expected to take a few dozen seconds on GitHub's 4 vCPUs.
  - Bouncers* added to the framework build.
  - The sample is now 3 bitpack lemmas + 2 bouncer lemmas (`sample.py --bouncer-out`).
- verify.yml:
  - Added `--min-job-hours 2`. Jobs are 2–5 h, at most 200.
  - ledger.py: bouncer keys, `job` outputs `_build/bouncers/…` paths, cost is the manifest's est_ms.
- Expectations:
  - About 383 runner core-h with the measured runner factor 1.81.
  - Simulating the plan gives **48 jobs × about 2 h, deferred 0, largest file 131 s**. Each job is well under the 6 h limit.
  - With max-parallel 10, wall time **about 10 h**.
  - Disk per job is only the rendering of its own share, a few dozen MB.
- Checked locally: `ledger.py job` → build.sh (given unrendered paths) → `collect` produces verified.tsv lines.

## 6. Privacy

- `scripts/ci/check_private.sh`: OK (12,276 tracked files).
- `git grep -nE 'USERNAME|/home[/]|/mnt[/]nvme|host_a|host_b|vast|host_c\b'`: 0 text hits.
  However, **2 binaries (`certs/bouncers/s0007.certs.gz`, `s0083.certs.gz`) give "Binary file matches"**.
  - The cause is that the real (3-letter) name of host_c + a non-word character happened to appear in the gzip compressed bytes (in 49 MB of random-like bytes about 2 occurrences are expected). It has nothing to do with the content (TM strings and numbers), and no information is leaked.
  - With `git grep -I` it is clean. The commit messages contain no host names or paths either.
- The coq_v .v/aux files (which contain paths) and logs were not committed.

## 7. Points needing the user's decision

1. How to handle **the accidental hits in the 2 .gz files above**.
   - Leave them (recommended; run grep with `-I`).
   - Or rebuild just these 2 at compression level 8 to remove the hits. Content is the same and the manifest does not change. But they would no longer be byte-identical to the output of make_bouncer_certs.py.
2. **Whether to publish the bouncer7 / bpf sources**. For now tools/README only says "not included; the Coq claims do not depend on them". gpulin is published, so to be consistent they would be added in a separate commit.
3. README STATUS and wording: "stage 1 **finished**" and the verification numbers (403 core-h, 8.1 h, etc.) are already written in. S4 is not mentioned.
4. After the push, verify will run about 48 jobs for about 10 h and use the Actions quota. This does not trigger a re-verification of bitpack.

## 8. Cleanup

- host_a: deleted `$SCRATCH/bbverify`. Also deleted the docker container and the `coqorg/coq:8.20.1` image pulled for this.
- host_b: deleted `~/bbverify`. The tmux session bbverify has ended. Other existing sessions were not touched.
- host_c: kept the following in `$WORK/pubrepo-bouncers-work/` (144 MB). The repository copy was deleted.
  - `results/{host_a,host_b,host_c}/` (summary, rss.log, run.log, logs.tar.gz), `results/all_summary.tsv`
  - snap.tar and its sha256
  - split lists, watch.log
- The M3 run dir and existing services were not touched (only read).
