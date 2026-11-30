# BB(7) holdouts: Coq non-halting proofs for cyclers and translated cyclers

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
Run state: **in progress**: the Coq verification run is still running; this section is updated automatically about every 6 hours (expected to finish around 2026-12-10).

| | count |
|---|---|
| translated cyclers proven (`TC`) | 12283 |
| cyclers proven (`CYCLER`) | 15 |
| lemmas in total | 12298 |
| proof files | 449 |
| shards handed to Coq so far | 9 (16232 TC/CYCLER machines) |
| shards complete (every TC/CYCLER machine proven) | 2 (b000, b001) |
| shards partially exported | 5 (b002, b003, b004, b005, b006) |
| shards with nothing exported yet | 2 |
| halting holdouts listed in [halters/](halters/) (not Coq-checked) | 547 |

A proof file is exported only after every lemma in it was accepted (`PROVEN`). Machines whose first attempt failed are proven again in later files (`_rN`, `_FB<time>`), so a shard can stay partial for a while.

Last update: 2026-11-30 UTC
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
                 export_results.sh (maintainer tool that copies finished proofs from the compute hosts)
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
