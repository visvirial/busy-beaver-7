# BB(7) holdouts: Coq non-halting proofs for cyclers and translated cyclers

[![ci](https://github.com/visvirial/busy-beaver-7/actions/workflows/ci.yml/badge.svg)](https://github.com/visvirial/busy-beaver-7/actions/workflows/ci.yml)
[![verify](https://github.com/visvirial/busy-beaver-7/actions/workflows/verify.yml/badge.svg)](https://github.com/visvirial/busy-beaver-7/actions/workflows/verify.yml)

This repository contains machine-checked proofs (BusyCoq on Coq 8.20) that a set of 7-state, 2-symbol
Turing machines from the current BB(7) holdout list (12,662,080 machines) never halt, plus a table of holdout
machines that do halt. All machines were found by `gpulin`, a GPU decider for **cyclers** and **translated cyclers**
(Lin recurrence). The GPU output is not trusted: each non-halting claim is re-proven from scratch by the
translated-cycler decider `TC.v` from [busycoq](https://github.com/ccz181078/busycoq), which is proven
sound in Coq.

## Status

Proof files are added here as soon as every lemma in them has been accepted by Coq; the counts below are generated
by `scripts/export_results.sh`.

<!-- STATUS:BEGIN -->
Run state: **in progress**: the Coq verification run is still running; this section is updated automatically about every 6 hours (expected to finish around 2026-12-02, evening JST).

| | count |
|---|---|
| translated cyclers proven (`TC`) | 105848 |
| cyclers proven (`CYCLER`) | 137 |
| lemmas in total | 105985 |
| proof files | 4289 |
| shards handed to Coq so far | 70 (125052 TC/CYCLER machines) |
| shards complete (every TC/CYCLER machine proven) | 27 (b000, b001, b002 ... b118, b126) |
| shards partially exported | 36 (b024, b025, b026 ... b115, b116) |
| shards with nothing exported yet | 7 |
| halting holdouts listed in [halters/](halters/) (not Coq-checked) | 547 |

A proof file is exported only after every lemma in it was accepted (`PROVEN`). Machines whose first attempt failed are proven again in later files (`_rN`, `_FB<time>`), so a shard can stay partial for a while.

Last update: 2026-12-01 UTC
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
Proof. apply (decide_TC_spec _ [([T%N],O)]). vm_cast_no_check (eq_refl true). Time Qed.        (* TC *)
Proof. apply (decide_TC_spec _ [([T%N],N.to_nat n0%N)]). vm_cast_no_check (eq_refl true). Time Qed.  (* cycler *)
```

`decide_TC_spec : decide_TC tm ls = true -> ~halts tm c0` is proven in busycoq `verify/TC.v`; the boolean
computation is checked by Coq's `vm_compute` kernel conversion at `Qed`. `T` (iteration budget) and `n0`
(cycle-search length) are only hints: a wrong hint makes `Qed` fail, it can never produce a false lemma.
See [docs/method.md](docs/method.md).

## Allowed axioms

Each lemma is followed by `Print Assumptions`. The only accepted assumptions are the primitive 63-bit integer
operations used by `TC.v` (record times and hashes):

- `PrimInt63.*` (in practice `int`, `add`, `sub`, `mul`, `lsr`, `land`, `eqb`)
- `Uint63.eqb_refl`, `Uint63.eqb_correct`

These are the same assumptions as the upstream busycoq TC proofs. No other axiom (in particular no
`Admitted`, no classical axioms) appears. `scripts/build.sh` enforces this on every block.

## Layout

```
coq/framework/   BB72.v, Individual72.v, TC72.v: 7-state instantiation of busycoq (see coq/framework/README.md)
coq/proofs/      <shard>/<file>.v + <file>.idx, generated proof files (see coq/proofs/README.md)
certs/           <shard>.tsv, one row per proven machine: gpulin certificate + Coq budget (see certs/README.md)
halters/         halting holdouts: halters.tsv, format and caveats in halters/README.md
tools/           the decider, independent checkers and the generators that produced this repository
scripts/         build.sh (compile + axiom check), check_log.py, check_sources.py,
                 export_results.sh (maintainer tool that copies finished proofs from the compute hosts),
                 ci/ (helpers of the GitHub Actions workflows in .github/workflows/)
docs/method.md   decider specification, verification chain, review findings
LICENSE          MIT; LICENSES/busycoq-MIT.txt is busycoq's license (framework files are derived from it)
busycoq/         git submodule, ccz181078/busycoq pinned at d7ff927 (branch BB6)
```

## Checking the proofs

Requirements: Coq 8.20.x (the proofs were checked with 8.20.1; the native compiler is not needed),
GNU make, bash, python3. Each proof file needs about 1-1.5 GB of RAM while compiling.

```sh
git clone --recursive <this repository>    # or: git submodule update --init
scripts/build.sh -j 4                      # everything (several thousand core-hours when complete)
scripts/build.sh --framework-only          # busycoq deps + framework only (< 1 minute)
scripts/build.sh coq/proofs/b000/b000_F0001.v   # selected files
```

`build.sh`:

1. checks that `busycoq/` is at the pinned commit `d7ff927b8c5d89e46ddaf947b25c2d404c56eccb`
   (override with `ALLOW_UNPINNED=1`, not acceptable for the claims);
2. copies the dependency closure of `TC.v` and `Individual.v` from `busycoq/verify/` together with
   `coq/framework/*.v` into `_build/lib/` and compiles it under the logical prefix `BusyCoq`;
3. runs `scripts/check_sources.py`: every proof file must be byte-identical to `tools/gen_coq.py`'s
   rendering of its `.idx`, no machine may be claimed twice, and the machines in `certs/` and the lemmas must
   match one to one (TC to TC, CYCLER to CYC);
4. compiles every proof file with `coqc -Q _build/lib BusyCoq` and checks each log with
   `scripts/check_log.py`: exit code 0, one successful `Time Qed` per lemma, every lemma of the claim form,
   one assumptions block per `Print Assumptions`, every assumption in the allowlist.

The result is `_build/summary.tsv` (file, OK/FAIL, seconds, message); the script exits non-zero on any failure.

`_CoqProject` points an IDE at `_build/lib` after `build.sh --framework-only` has run.

## Audits

- `scripts/check_sources.py` (no Coq needed, seconds) is the repository-level audit: sources vs. index,
  index vs. certificates, duplicates.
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
  `TC72`), and a sample of 3 lemmas drawn pseudo-randomly from the repository (seeded by the commit SHA,
  `scripts/ci/sample.py`) compiled and checked with `scripts/check_log.py`. It is a smoke test of the toolchain,
  not a proof check of the whole repository.
- **verify** ([.github/workflows/verify.yml](.github/workflows/verify.yml)), daily, after every successful `ci` run
  on `main`, and on demand: the incremental full verification. Every proof file whose verification key is not yet
  in the ledger is compiled with `scripts/build.sh` (4 files in parallel per job, up to 200 jobs of at most 5 hours
  each, planned from the `T`/`P` columns of the `.idx` files) and its log is checked with `scripts/check_log.py`
  (exit code 0, one successful `Time Qed` per lemma, only the allowed axioms). A file that fails is listed in the
  run summary, fails the run and is not recorded; a file that runs out of time is retried in the next run.

The **verification key** of a proof file is the sha256 over its `.v`, its `.idx`, the three framework files, the
pinned busycoq commit and the Coq version string (exact definition in `scripts/ci/ledger.py`). Any change of any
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
scripts/build.sh -j 4 coq/proofs/b000/b000_F0001.v                # compile + check_log.py, see _build/summary.tsv
python3 scripts/ci/ledger.py keys --coq-version "$(coqc --print-version | head -1)" | grep b000_F0001
```

The last command prints the file's key, which can be looked up in the ledger.

## Reproducing the search (optional)

See [tools/README.md](tools/README.md): `gpulin.cu` (CUDA) and `linref3.c` (CPU reference, same output bit
for bit), `certcheck.c`, `hsim.c`, `tcplan.c` (Coq budget planner) and `gen_coq.py` (proof file generator).

## Credits and license

The Coq development builds on busycoq (originally by @meithecatte, BB6 branch and `TC.v` maintained by
@ccz181078).

This repository is released under the MIT License, see [LICENSE](LICENSE).
`coq/framework/BB72.v` and `coq/framework/Individual72.v` are modified copies of busycoq's `verify/BB62.v` and
`verify/Individual62.v`, and `TC72.v` instantiates busycoq's `TC.v`; busycoq is MIT-licensed, and its license
text is included verbatim in [LICENSES/busycoq-MIT.txt](LICENSES/busycoq-MIT.txt), which applies to those derived
parts. busycoq itself is used as a git submodule and is not redistributed here.

The three framework files have been proposed for inclusion in busycoq as
[ccz181078/busycoq#126](https://github.com/ccz181078/busycoq/pull/126) (same content, without the license header).
If it is merged, `coq/framework/` will be replaced by the upstream files and the busycoq submodule pin will be moved
to the merge commit; the proof files themselves will not change.
