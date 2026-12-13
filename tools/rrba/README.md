# RRBA runner

The programs of the RRBA run: busycoq's RRBA deciders (`verify/RRBA.v`, by ccz181078) applied to BB(7) holdouts in a
cascade of four parameter sets, and the Coq batch scripts that turn every decided machine into a lemma of
`coq/framework/RRBA72.v`. Nothing here is trusted by the Coq claim: a lemma states
`~halts (TM_from_str "<tm>") c0` and is proven by `rrba72_loop1_correct` / `rrba72_loop2_correct` with the
parameters of the deciding configuration; a wrong parameter only makes `Qed` fail.

| file | role |
|---|---|
| `extract/RRBA72x.v` | Coq extraction of `RRBA72.decide_loop2 (TM_from_str s) ...`, the boolean that the lemmas evaluate by `vm_compute` |
| `main.ml` | driver: reads `configs.tsv`, tries the configurations in order on each input machine with a CPU-time limit per attempt, prints one row per machine |
| `build.sh` | extraction (needs `_build/lib` from `scripts/build.sh --framework-only`) and `ocamlfind ocamlopt` -> `bin/rrba72`, prints sha256 of `rrba72.ml` and the binary |
| `configs.tsv` | the cascade: RL (loop1, `min_b` (8, 16), `n_skip` 1, `maxT` 1000), RA (loop2, (0, 16), `k` 5, 1000), RB (loop2, `k` 6, 3000), RC4 (loop2, `n_skip` 1, `k` 6, 10^4, 4 s limit) |
| `rbatch.py` | Coq batches: `gen` renders `N` lemmas per file, `run` compiles them (a failing file is split down to the failing lemma), `check` re-renders every OK file from the certificates, checks the logs (one Qed per lemma, one assumptions block within the CTL allowlist) and that every proven machine is a line of the input |
| `run_shard.sh` | one shard: `rrba72` -> `dec.tsv`, `dec.certs`, `undecided.txt` -> `rbatch.py` gen / run / check -> `decided.tsv` |
| `test/` | regression test `run_test.sh` (11 machines of the 200-machine test run with known verdicts; CI workflow `rrba-tools.yml`) |

## Building

Requirements: Coq 8.20.1 and OCaml 4.14 with `ocamlfind` and the `coq-core` findlib package (an opam switch with
`coq.8.20.1` has all of them).

```sh
scripts/build.sh --framework-only     # _build/lib with RRBA72.vo
tools/rrba/build.sh                   # tools/rrba/bin/rrba72 (+ the extracted rrba72.ml), prints their sha256
```

The extracted `rrba72.ml` depends only on the Coq sources and the Coq version; the binary also on the OCaml compiler.

## Running one shard

```sh
systemd-run --user --scope -p MemoryMax=3G nice -n 19 tools/rrba/run_shard.sh SHARD.txt OUT/SHARD
```

Outputs in `OUT/SHARD`: `dec.tsv` (`tm  DECIDED|UNDECIDED  config  attempts  cpu-s`), `dec.certs`
(`tm cfg minb0 minb1 n_skip loop1 k maxT`), `undecided.txt`, `c/v/*.v` (lemma files) and `c/r/*.log`, `decided.tsv`
(`tm  config`, the machines whose lemma compiled and passed the check), `lemmas.tsv`, `files.tsv`, `job.log`.
`STAGES=decide` runs the decider only; `STAGES=coq` the Coq stages after a decide run in the same directory.

The CPU-time limits make the decided set depend slightly on the host speed (a machine decided just below the limit
on one host may hit it on a slower one); the decided set of a shard is what `decided.tsv` lists, and every one of
those machines has a compiled lemma.

## Publishing a stage

Name every input chunk `<letters><4-5 digits>` (e.g. `c0123`) and give its `run_shard.sh` job the output directory
`OUT/<chunk>`. When all jobs of the stage are finished:

```sh
scripts/make_rrba_certs.py --stage a --input STAGE_INPUT.txt OUT/c*   # certs/rrba/aNNN.certs.gz, chunks/a.tsv,
                                                                      # docs/rrba_stageA_configs.tsv
scripts/gen_rrba.py manifest                                          # certs/rrba/files.tsv
scripts/check_sources.py                                              # includes gen_rrba.py check
```

`make_rrba_certs.py` takes the `dec.certs` line of every machine in `decided.tsv` unchanged (see certs/README.md);
`scripts/gen_rrba.py render` re-renders the proof files from them with the lemma lines of `rbatch.py`, and
`scripts/build.sh` (and the `verify` workflow) compile them as `rrba/<shard>/<file>`.

## Stages B-D: `rrba-rs`

Stages B, C and D of the RRBA run (certs/README.md) were decided with `rrba-rs`, a Rust port of
`RRBA72.decide_loop2` and of `main.ml` with the same command line, rows and CPU-limit semantics, put in place of
`bin/rrba72` (`BIN=<dir with the rrba-rs binary as rrba72>`; binary sha256 `18042119a1af...`, see docs/method.md for
its validation against `rrba72` and the OCaml extraction). The decide stage ran as `STAGES=decide` on one host and the
Coq stages as `STAGES=coq` on the rented hosts, with the unchanged `run_shard.sh` and `rbatch.py` of this directory
(`NB=10`, `CTO=1800`); the publication joined the two halves of every chunk and fed them to `make_rrba_certs.py`
(`--stage b`, `c`, `d`). Its source and build are in `tools/rrba-rs/`; the regression test below exercises `rrba72` only.

## Regression test

```sh
tools/rrba/test/run_test.sh [BIN]
```

needs `_build/lib` and the runner. It checks the sha256 of the extracted `rrba72.ml` (`test/rrba72.ml.sha256`, the
extraction of the run), runs `run_shard.sh` on `test/in.txt` (verdicts without CPU times, `dec.certs` and `decided.tsv`
byte for byte against `test/*.expected`), then `make_rrba_certs.py` and `gen_rrba.py` in an empty repository root
(certificate file, chunk table and manifest byte for byte) and compiles the rendered proof file with
`scripts/build.sh`. All its machines are decided or rejected far below the CPU limits, so the result does not depend on
the host speed. About 3 minutes after the build.
