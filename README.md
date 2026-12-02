# BB(7) holdouts: Coq non-halting proofs for cyclers and translated cyclers

[![ci](https://github.com/visvirial/busy-beaver-7/actions/workflows/ci.yml/badge.svg)](https://github.com/visvirial/busy-beaver-7/actions/workflows/ci.yml)
[![verify](https://github.com/visvirial/busy-beaver-7/actions/workflows/verify.yml/badge.svg)](https://github.com/visvirial/busy-beaver-7/actions/workflows/verify.yml)

This repository contains machine-checked proofs (Coq 8.20, on top of [busycoq](https://github.com/ccz181078/busycoq))
that a set of 7-state, 2-symbol Turing machines from the current BB(7) holdout list (12,662,080 machines) never halt,
plus a table of holdout machines that do halt. All machines were found by `gpulin`, a GPU decider for **cyclers** and
**translated cyclers** (Lin recurrence). The GPU output is not trusted: each non-halting claim is proven from scratch
in Coq by the **bitpack checker** of this repository (`coq/framework/BP.v`, `BPTC.v`), whose soundness theorems are
proven in Coq against busycoq's Turing machine semantics (`TM.v`). The checker reuses busycoq's proven translated-cycler
decider `TC.v` internally and falls back to it.

## Status

The repository covers **every** `TC` and `CYCLER` machine of the final scan result: one certificate row in `certs/`
and one lemma in `coq/proofs/` per machine. The certificates are built from the gpulin rows and the `tools/tcplan.c`
budgets by `scripts/make_certs.py`, the proof files are rendered from them by `scripts/gen_bitpack.py`, and every
proof file was compiled and its log checked with `scripts/build.sh` before it was committed (and again by the
`verify` workflow, see below).

Until December 2026 the proofs here were busycoq `TC.v` proofs (`decide_TC_spec`) exported from an earlier run on
the compute hosts, which had proven 105,985 of these machines when it was stopped. They were replaced by the
bitpack proofs of all machines; the old files remain in the git history up to commit `163e2d5`.

<!-- STATUS:BEGIN -->
Run state: **finished**: every `TC` and `CYCLER` machine of the final scan result has a bitpack proof here.

| | count |
|---|---|
| holdouts scanned | 12,662,080 |
| translated cyclers proven (`TC`) | 232,846 |
| cyclers proven (`CYCLER`) | 292 |
| lemmas in total | 233,138 |
| proof files (bitpack checker) | 11,098 |
| shards | 129 (`b000` ... `b126` of the main scan, `r000`, `r001` of the `OUT` rerun) |
| machines in `certs/legacy.txt` (proven with `TC.v` instead) | 0 |
| halting holdouts listed in [halters/](halters/) (not Coq-checked) | 6,009 |
| long halters (2^30 < steps <= 2^34) found in a random sample of 245,376 `UNKNOWN` machines ([halters/halters_ext.tsv](halters/halters_ext.tsv)) | 831 (estimated about 41,900 in the whole list) |

Every proof file was compiled with Coq 8.20.1 and busycoq `d7ff927` by `scripts/build.sh` before the commit
(source check, `coqc`, `scripts/check_log.py`): no failure, only the allowed axioms. The machine set of the lemmas
equals the `TC`/`CYCLER` rows of the final scan result exactly.

Last update: 2026-12-02 UTC
<!-- STATUS:END -->

## What is proven

For every machine `M` listed in `certs/`, a proof file in `coq/proofs/` contains a lemma

```coq
Lemma nh_<i>: ~halts (TM_from_str "<M>") c0.
```

- `TM_from_str` (in `coq/framework/Individual72.v`) parses the standard text format: 7 groups of two
  transitions separated by `_`, each transition `<write><move><next state>` such as `1RB`, and `---` for an
  undefined (halting) transition. Parsing never fails silently on these strings: any malformed triple also
  becomes "undefined", so `gen_coq.py` and `scripts/check_log.py` additionally require every TM to match
  `([01][LR][A-G]|---){2}(_([01][LR][A-G]|---){2}){6}`.
- `halts` and `c0` are busycoq's definitions (`TM.v`): `c0` is state `A` on the all-zero tape, and
  `halts tm c` means some configuration reachable from `c` has an undefined transition.
- So each lemma says: started on a blank tape, the machine runs forever.

Every proof has the same one-line shape:

```coq
Proof. apply (bp_TC2_spec _ T%N P%N |d| (R|L)). vm_cast_no_check (eq_refl true). Time Qed.   (* TC *)
Proof. apply (bp_CY2_spec _ T%N P%N n0%N). vm_cast_no_check (eq_refl true). Time Qed.        (* cycler *)
```

`bp_TC2_spec : bp_TC2 tm T P d sg = true -> ~halts tm c0` and `bp_CY2_spec : bp_CY2 tm T P n0 = true -> ~halts tm c0`
are proven in `coq/framework/BPTC.v` (what each framework file proves: [coq/framework/README.md](coq/framework/README.md));
the boolean computation is checked by Coq's `vm_compute` kernel conversion at `Qed`. The arguments come from the
certificate row: `T` (busycoq iteration budget), `P` (period), `|d|` and the direction of `d` (shift per period),
`n0` (cycle-search length). They are only hints: a wrong hint makes `Qed` fail, it can never produce a false lemma.
For `P > 4096` the checker verifies the translation directly and ignores `d`; `d` is used only by the fallback to
busycoq's `check_TC`. See [docs/method.md](docs/method.md).

Until December 2026 the proofs here applied busycoq's `decide_TC_spec` (`TC.v`) directly; the bitpack checker
proves the same statements about 33 times faster from the same kind of certificate (same `T` rule).

## Allowed axioms

Each lemma is followed by `Print Assumptions`. The only accepted assumptions are the primitive 63-bit integer
operations (used by `TC.v` for record times and hashes, and by the bitpack checker for counters and positions):

- `PrimInt63.*` (in practice `int`, `add`, `sub`, `mul`, `lsr`, `land`, `eqb`, `ltb`)
- `Uint63.eqb_refl`, `Uint63.eqb_correct`

These are the assumptions of the upstream busycoq TC proofs plus `PrimInt63.ltb` (the primitive comparison).
No other axiom (in particular no `Admitted`, no classical axioms) appears. `scripts/build.sh` enforces this on
every block (`scripts/check_log.py`).

## Layout

```
coq/framework/   BB72.v, Individual72.v, TC72.v: 7-state instantiation of busycoq;
                 Chunk.v, BP.v, BPTC.v: the bitpack checker (see coq/framework/README.md)
coq/proofs/      <shard>/<shard>_B<nnnn>.v, proof files rendered from certs/ (see coq/proofs/README.md)
certs/           <shard>.tsv, one row per proven machine: gpulin certificate + Coq budget (see certs/README.md)
halters/         halting holdouts: halters.tsv (main scan), halters_ext.tsv (2^34-step sample), see halters/README.md
tools/           the decider, independent checkers and the generators that produced this repository
scripts/         make_certs.py (builds certs/ from the gpulin rows and the tcplan budgets), gen_bitpack.py (renders
                 coq/proofs/ from certs/), build.sh (compile + axiom check), check_log.py, check_sources.py,
                 ci/ (helpers of the GitHub Actions workflows in .github/workflows/)
docs/method.md   decider specification, verification chain, review findings
LICENSE          MIT; LICENSES/busycoq-MIT.txt is busycoq's license (framework files are derived from it)
busycoq/         git submodule, ccz181078/busycoq pinned at d7ff927 (branch BB6)
```

## Checking the proofs

Requirements: Coq 8.20.x (the proofs were checked with 8.20.1; the native compiler is not needed),
GNU make, bash, python3. Each proof file needs about 0.7 GB of RAM while compiling.

```sh
git clone --recursive <this repository>    # or: git submodule update --init
scripts/build.sh -j 4                      # everything (about 150 core-hours for 233,138 lemmas, see below)
scripts/build.sh --framework-only          # busycoq deps + framework only (< 1 minute)
scripts/build.sh coq/proofs/b000/b000_B0001.v   # selected files
python3 scripts/gen_bitpack.py --check     # coq/proofs/ is exactly the rendering of certs/ (no Coq needed)
```

Cost: on the reference machine (one core of a desktop CPU, Coq 8.20.1) the proof files take about 2.0 s per lemma
on average including `Print Assumptions` (measured on the complete shards b008, b016 and b126: 4,743 lemmas in
206 files, 9,723 s, at most 0.72 GB of RAM per coqc process); `scripts/gen_bitpack.py` estimates every file
within a few percent (`0.29 s + T/1.15e8 + P/6.8e7` per lemma, `0.7 s` per file) and packs files of about 45 s.
The whole repository (11,098 files) is estimated at 148 core-hours on that machine (about 1.4 times more on
GitHub-hosted runners). The full local check before the commit took 205 core-hours on two hosts with 38 parallel
coqc processes (1.30 and 1.59 times the estimate per file under full load), 5.6 hours of wall time.
With busycoq's `decide_TC` the same lemmas took about 33 times longer.

`build.sh`:

1. checks that `busycoq/` is at the pinned commit `d7ff927b8c5d89e46ddaf947b25c2d404c56eccb`
   (override with `ALLOW_UNPINNED=1`, not acceptable for the claims);
2. copies the dependency closure of `TC.v` and `Individual.v` from `busycoq/verify/` together with the six
   files of `coq/framework/` into `_build/lib/` and compiles it under the logical prefix `BusyCoq` (it first
   regenerates `Chunk.v` with `tools/gen_chunk.py` and requires byte equality);
3. runs `scripts/check_sources.py`: `coq/proofs/` must be byte-identical to `scripts/gen_bitpack.py`'s rendering
   of `certs/` (no missing, extra or edited file), and, re-derived from the files themselves, the machines in
   `certs/` and the lemmas must match one to one (TC to `bp_TC2_spec`, CYCLER to `bp_CY2_spec`), no machine claimed
   twice;
4. compiles every proof file with `coqc -Q _build/lib BusyCoq` and checks each log with
   `scripts/check_log.py`: every source line is one of the generated forms (claim, proof line, `Print Assumptions`,
   imports), exit code 0, one successful `Time Qed` per lemma, one assumptions block per `Print Assumptions`,
   every assumption in the allowlist.

The result is `_build/summary.tsv` (file, OK/FAIL, seconds, message); the script exits non-zero on any failure.

`_CoqProject` points an IDE at `_build/lib` after `build.sh --framework-only` has run.

## Audits

- `scripts/check_sources.py` (no Coq needed, seconds) is the repository-level audit: proof files vs. the
  rendering of the certificates, certificates vs. lemmas, duplicates.
- `tools/certcheck.c` independently re-checks the gpulin certificates by plain simulation (not needed for the
  Coq claim, useful as a cross-check):
  `gcc -O2 -o certcheck tools/certcheck.c && cat certs/*.tsv | grep -v '^tm' | cut -f1,3-5 | ./certcheck`
  (allocates 4 GiB of virtual memory; prints `OK`/`BAD` per row and a summary).
- `tools/audit.py` is the end-to-end audit used on the original compute-host result directories
  (`results/`, `done/`, `logs/`) against the full gpulin output; it is kept for reference. Usage is in its
  docstring. Its final output will be published once the run has finished.

## Continuous verification

Two GitHub Actions workflows check this repository with Coq 8.20.1 from the official `coqorg/coq:8.20.1` image and
busycoq at the pinned submodule commit.

- **ci** ([.github/workflows/ci.yml](.github/workflows/ci.yml)), on every push and pull request, a few minutes:
  `scripts/check_sources.py`, a scan of the tracked files for absolute home paths, private host names and private
  IP addresses (`scripts/ci/check_private.sh`), the busycoq dependency + framework build (`BB72`, `Individual72`,
  `TC72`, `Chunk`, `BP`, `BPTC`), and a sample of 3 lemmas drawn pseudo-randomly from the repository (seeded by the commit SHA,
  `scripts/ci/sample.py`, rendered from `certs/`) compiled and checked with `scripts/check_log.py`. It is a smoke test of the toolchain,
  not a proof check of the whole repository.
- **verify** ([.github/workflows/verify.yml](.github/workflows/verify.yml)), daily, after every successful `ci` run
  on `main`, and on demand: the incremental full verification. Every proof file whose verification key is not yet
  in the ledger is compiled with `scripts/build.sh` (4 files in parallel per job, up to 200 jobs of at most 5 hours
  each, planned from the estimated compile time of each file, computed from the `T`/`p` columns of `certs/`) and its log is checked with `scripts/check_log.py`
  (exit code 0, one successful `Time Qed` per lemma, only the allowed axioms). A file that fails is listed in the
  run summary, fails the run and is not recorded; a file that runs out of time is retried in the next run.

The **verification key** of a proof file is the sha256 over its `.v`, the six framework files, the pinned busycoq
commit and the Coq version string (exact definition in `scripts/ci/ledger.py`; the keys of the earlier `TC.v` proof
files, format v1, also covered their `.idx` files). Any change of any
of these gives a new key, so the file is verified again. The **ledger** is
[`verified/ledger.tsv` on the branch `ci-verified`](https://github.com/visvirial/busy-beaver-7/blob/ci-verified/verified/ledger.tsv), one row per
verified key (`key file lemmas seconds date run`, where `seconds` is the coqc wall time on one runner core and
`run` the Actions run ID with the logs); [`verified/summary.md`](https://github.com/visvirial/busy-beaver-7/blob/ci-verified/verified/summary.md)
shows verified vs. total files and lemmas and the failures of the last run. The branch is written only by the
`verify` workflow; `main` is never modified by CI. A key in the ledger means: this exact file was compiled by
GitHub-hosted runners with that Coq and passed all checks. It is a convenience, not a replacement for checking the
proofs yourself.

To reproduce a ledger entry locally (or everything with `scripts/build.sh -j N`):

```sh
git clone --recursive https://github.com/visvirial/busy-beaver-7 && cd busy-beaver-7
docker run --rm -it -v "$PWD":/w -w /w coqorg/coq:8.20.1 bash    # or any Coq 8.20.1 installation
scripts/build.sh -j 4 coq/proofs/b000/b000_B0001.v                # compile + check_log.py, see _build/summary.tsv
python3 scripts/ci/ledger.py keys --coq-version "$(coqc --print-version | head -1)" | grep b000_B0001
```

The last command prints the file's key, which can be looked up in the ledger.

## Reproducing the search (optional)

See [tools/README.md](tools/README.md): `gpulin.cu` (CUDA) and `linref3.c` (CPU reference, same output bit
for bit), `certcheck.c`, `hsim.c`, `tcplan.c` (Coq budget planner), `gen_coq.py` (the `TC.v` proof file generator of
the compute hosts) and `gen_chunk.py`.

## Credits and license

The Coq development builds on busycoq (originally by @meithecatte, BB6 branch and `TC.v` maintained by
@ccz181078). The bitpack checker (`Chunk.v`, `BP.v`, `BPTC.v`) was written for this repository.

This repository is released under the MIT License, see [LICENSE](LICENSE).
`coq/framework/BB72.v` and `coq/framework/Individual72.v` are modified copies of busycoq's `verify/BB62.v` and
`verify/Individual62.v`, `TC72.v` instantiates busycoq's `TC.v`, and `BP.v` / `BPTC.v` build on busycoq's `TM.v`
and `TC.v` (the mirror lemmas follow `Flip.v`); busycoq is MIT-licensed, and its license
text is included verbatim in [LICENSES/busycoq-MIT.txt](LICENSES/busycoq-MIT.txt), which applies to those derived
parts. busycoq itself is used as a git submodule and is not redistributed here.

The three files of the 7-state instance (`BB72.v`, `Individual72.v`, `TC72.v`) have been proposed for inclusion in
busycoq as [ccz181078/busycoq#126](https://github.com/ccz181078/busycoq/pull/126) (same content, without the license
header). If it is merged, they will be replaced by the upstream files and the busycoq submodule pin will be moved to
the merge commit. The bitpack checker is not part of that proposal and stays in this repository.
