# dev/: working sources of the project (archive)

This directory holds the source code and notes that were actually used while producing this repository: the
experiments, measurement and review scripts, the run orchestration, and the scripts that drove rented machines.
They are kept as they were used, unpolished, for transparency. They are **not** maintained and are not needed to
check the proofs. The maintained tools are in [`tools/`](../tools) and [`scripts/`](../scripts); nothing outside
`dev/` depends on this directory.

Notes:

- Notes and comments were originally written in Japanese and were machine-translated into English; many scripts assume the original machines and directory layout.
- Private host names, user names, home directories and addresses were replaced by placeholders:
  - `HOST_A`/`host_a`, `HOST_B`/`host_b`, `HOST_C`/`host_c`: the three local hosts (also in file names, e.g.
    `host_a_ext.sh`);
  - `$WORK`, `$TMPWORK`: the two working directories on local host C; `$SYNC`, `$SYNC_ROOT`: its synced documents
    folder; `$SCRATCH`, `$NVME`: the scratch disk of local host A; `$HOME`, `USERNAME`: the user's home directory
    and name;
  - `IP_ADDR`, `SSH_PORT`, `PROVIDER_HOST`, `VAST_ID`, `AKASH_ADDRESS`, `PUBLIC_KEY`: addresses, ports, rented
    instance ids and an SSH public key.
  - Spending amounts and caps were removed from the notes; the scripts read their spending cap from the
    environment (`COST_CAP`, `SPEND_CAP`, in USD) instead of a built-in value.

  The placeholders are not defined anywhere (in Python code they are plain strings); set them by hand before
  reusing a script. Regular expressions that searched for private paths were rewritten as `/home[/]` and `/mnt[/]`
  (same meaning, so the repository's own check does not match them), and the attribute `local` of the host class in
  `m3/run/m3.py` was renamed to `is_local` (the check reads `<word>.local` as a host name). Nothing else was changed.
- Files whose content is byte-identical to another file are stored once. [`DUPLICATES.tsv`](DUPLICATES.tsv) lists,
  for each file that is not stored at its original location, where the identical file is (in `dev/`, or in
  `tools/` for the files that later became the maintained tools, e.g. `m2/fix/gpulin.cu` = `tools/gpulin.cu`,
  `m3opt/final/merge/b7/src/bouncers.rs` = `tools/bouncers/bouncer7/src/bouncers.rs`).
- Not included: data, logs, results, generated proof files, build outputs, binaries, runtime state, keys and SSH
  configuration, and third-party code (see below).

## Map

```
plan.md, SCHEDULE.md  overall plan of the BB(7) work and the schedule of the M2 finish (2026-11-29 .. 12-02)
deciders/             survey of existing deciders on BB(7) holdout samples (benchmark scripts)
sample/               holdout sample experiment: rebuilding the holdout list, sampling, simulation, growth classes
status/               reconstruction of the current holdout list (rebuild_current_list.sh) and data notes
m1/                   M1: the GPU decider gpulin (translated cyclers / long pre-periods), its CPU references,
                      measurement on samples, Coq certification of a first batch, independent review with mutants
m2/                   M2: the full run of gpulin over the holdout list (prepare, run, Vast GPUs, gpulin v4 fixes,
                      Coq feeder and workers for the per-lemma proofs, review, halters found, M2-ext halting search,
                      residual list, final summaries)
coqopt/               speeding up the Coq check of TC / cycler lemmas: bitpack checker variants, VM / native
                      experiments, reviews and the switchover measurement
m3/                   M3: the bouncer decider: port of busycoq's beaver bouncers decider to 7 states (bouncer/port),
                      Coq checking strategies (bouncer/coq_*), gap / measurement / pilot runs, GPU prefilter study (gpu/),
                      Coq decider survey (coq/), empirical behaviour survey, reviews, the run orchestrator (run/m3.py,
                      RUNBOOK.md) and the S4 publication scripts (s4pub/)
m3opt/                optimisation round 1 of bpf and bouncer7 (b7enum, b7sim, bpf; reviews; final patches)
m3opt2/               optimisation round 2 of bouncer7 (cycalgo, cycshift, cycstep; reviews)
ext2/                 M2-ext2: the uniform-sample 2^34-step halting search (driver, remote scripts, post-processing)
haltsweep/            the 10^10-step halting sweep of all remaining holdouts: fill_sweep_docs.py (fills the numbers of
                      the documentation from the summary of scripts/make_halters_sweep.py)
planA/                the second gpulin pass (plan A, 2^34 steps over the run-C2 input): make_g_rows.py (gpulin rows ->
                      g shards, tcplan input and halt rows, with the exclusion of already published machines),
                      halt_table.py (halters/halters_gpulin34.tsv), tc_route.sh (tcplan, make_certs.py --add,
                      gen_bitpack.py, build.sh)
ops/                  operations: Akash and Vast helper scripts, watchers, job renicing, result sync, the
                      bouncer-file verification run (bouncer-verify/), the S4 prefetch and verification (s4prefetch/,
                      s4verify/), the job kit deployed on local host C (m3host_c/), SERVICES.md
upstream_pr/          draft of the busycoq pull request with the 7-state framework (ccz181078/busycoq#126)
DUPLICATES.tsv        files stored once (see above)
```

## Third-party code

`m2/halters/src/qsim_port.c` and `m2/gpumiss/src/qfeat.c` are CPU ports of `quick_sim_kernel` from
[David5768/David-BB7-GPU-Deciders](https://github.com/David5768/David-BB7-GPU-Deciders) (MIT License, see
[LICENSES/David-BB7-GPU-Deciders-MIT.txt](../LICENSES/David-BB7-GPU-Deciders-MIT.txt)). The Coq files that
derive from busycoq (`*/lib/*72.v`, `m3/coq/build/*.v`, the bitpack variants) and the Rust crates that derive from
busycoq's `beaver` (`*/src/bouncers.rs`, `turing.rs`) fall under busycoq's MIT License,
[LICENSES/busycoq-MIT.txt](../LICENSES/busycoq-MIT.txt).

The following third-party code was used but is not redistributed here:

- [ccz181078/busycoq](https://github.com/ccz181078/busycoq): unmodified copies of its `verify/*.v` files in the
  Coq build directories, and its `beaver` crate at commit 608ee6cb (the reference for the bouncer port tests);
- [ccz181078/TM](https://github.com/ccz181078/TM) `main.cpp` (used unmodified, and with `#define BB7`, in the
  decider survey and the Coq decider survey);
- [David5768/David-BB7-GPU-Deciders](https://github.com/David5768/David-BB7-GPU-Deciders) at d5bec58 (GPU quick
  sim, n-gram CPS, TC);
- [jeff87654/busy-beaver](https://github.com/jeff87654/busy-beaver) at 830ef24 and
  [sligocki/busy-beaver](https://github.com/sligocki/busy-beaver) at a7dbdec (read for reference);
- the vendored Rust crates of the bouncer7 builds, valgrind headers, and the Coq configuration of the
  `coqorg/coq` image.
