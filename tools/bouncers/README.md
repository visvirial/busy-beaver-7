# Bouncer decider tools

The programs that produced `certs/bouncers/`: the decider `bouncer7`, the exact prefilter `bpf`, the independent
certificate simulator `certsim`, the Coq batch runner `bbatch.py` of the bouncer run, and the glue that runs one
shard (`make_shards.py`, `run_shard.sh`). Up to commit `60f8fd4d` the sources were exact copies of the ones the run
used (the comments are the original working notes); since then `bpf.c` and `bouncer7/src/bouncers.rs` are a faster
version with exactly the same output (see [Faster version](#faster-version-after-the-run)). The binaries of the run
are built from commit `60f8fd4d`; `build.sh`, `make_shards.py`, `run_shard.sh` and `test/` were written for this directory
and do the same as the run's own scripts without their host management. None of this is trusted by the Coq claim:
every certificate is checked in Coq by `verify_bouncer_t72i_correct` (`coq/framework/BouncersT72I.v`).

| file | role |
|---|---|
| `bouncer7/` | Rust crate: 7-state port of meithecatte's bouncer decider (`beaver/src/decider/bouncers.rs` in busycoq) with a batch CLI; writes one certificate line `tm dir n0 n1 [(w, r); ...] [(k, n); ...]` per decided machine (`--certs`); with `--pf` the line also carries the parameters of the chunked-prefix checker, `tm dir n0 n1 m k nl nr [...] [...]` (`src/pf.rs`) |
| `pfparams.c` | inserts the chunked-prefix parameters `m k nl nr` into existing certificate lines (`pfparams CERTS [OUT]`; a plain simulation of `n0` steps, the same rules as `bouncer7 --pf`; about 3.5e8 steps/s) |
| `bouncer7/split_bits.patch` | the change from the plain port to the version used in the run (already applied in `bouncer7/src/`): bit-packed record tapes and an exactly equivalent bit-parallel `split_tapes`; `BOUNCER7_SLOWSPLIT=1` selects the original code at run time |
| `bpf.c` | exact prefilter: reproduces `bouncer7`'s record detection and candidate enumeration (`find_progressions`) without tape copies and without `split`; with `--first` it stops at the first candidate. `bouncer7` can only decide a machine that has a candidate, so dropping the machines with none loses nothing |
| `certsim.c` | independent plain simulator (no code shared with `bouncer7` or busycoq) that replays a certificate: no halt within the step budget, the head at the edge reading a blank after `n0` steps, and the tape matching the split pattern again with growing repetition counts |
| `bbatch.py` | Coq batches: `gen` renders the lemmas of a certificate file (checker `t72i`, or `pf` for certificates with the prefix parameters; list literals longer than 1,500 pairs are split), `run` compiles them (splitting a failing file down to the failing lemma), `check` re-renders every lemma from the certificates and checks the logs (`Closed under the global context`) and that every proven machine is a line of the input |
| `make_shards.py` | the stride split of the input list into shards `s0000` ... `s0999` (`--nshard`, `--prefix`: run C2 uses `c0000` ... `c8999`) |
| `run_shard.sh` | one shard: `bpf --first` -> `bouncer7` -> spot check of the prefilter -> `certsim` sample -> (stage 1) input list of stage 2 -> `bbatch.py` gen/run/check; modes `s3`, `s4` (stages 1 and 2) and `s5` (run C2); `STAGES=decide` / `STAGES=coq` split a shard into a decider pass and a later Coq pass |
| `build.sh` | builds `bpf`, `certsim`, `pfparams`, `bouncer7` (and with `--static` the static `bpf.static`, `certsim.static`) into `bin/` |
| `test/run_test.sh` | regression test on 14 machines of shard `s0000` (both stages) against the rows of the run; run by CI |

## Building

Requirements: x86-64 Linux, GCC, rustup (the toolchain is pinned in `bouncer7/rust-toolchain.toml`), and network
access for cargo on the first build (the dependency versions are pinned in `bouncer7/Cargo.lock`).

```sh
rustup toolchain install nightly-2026-11-26 --profile minimal
tools/bouncers/build.sh            # bin/bpf, bin/certsim, bin/bouncer7, prints the sha256
tools/bouncers/build.sh --static   # also bin/bpf.static, bin/certsim.static
tools/bouncers/test/run_test.sh    # regression test against the rows and certificates of the run
```

The sha256 values below are those of the binaries of the run, i.e. built from commit `60f8fd4d`.

| binary | build | sha256 of the binary used in the run |
|---|---|---|
| `bpf` | `gcc -O3 -march=x86-64-v3 -pthread -o bpf bpf.c` | `0a7f97673f083e6d034412465b4d84b344b52138789bac47479989e7f423f36c` |
| `certsim` | `gcc -O2 -o certsim certsim.c` | `143faa6ba502bb4426dc68d95c8d5432016feb5f863257f48a63c3aaa7ba9dfa` |
| `bpf.static` | as `bpf`, plus `-static` | `17b81123243ec339d03b1e5a608e70129c050aed614f33f23bfb7fe1a886f20f` |
| `certsim.static` | as `certsim`, plus `-static` | `f0dec81b232df6db39a72bfb151ad631b9ce83272ae2361c4848bd102b6b564d` |
| `bouncer7` | `cargo build --release --locked` with rustc 1.102.0-nightly (6c709eb42 2026-11-25) = `nightly-2026-11-26` | `c2ecaa87ca3576c203e9d7eb19a20242c5484135180905037cbbe914dc49a2eb` |

- The four C binaries were built with GCC 15.3.0 (Ubuntu 15.3.0-4ubuntu1, glibc 2.44 headers) and are
  bit-reproducible with that compiler: rebuilding from this directory gives the sha256 values above. Other
  compilers give other binaries with the same output. `bpf` needs a CPU with AVX2 and BMI2 (x86-64-v3) at run time.
  The dynamic binaries need glibc >= 2.38; the static copies were used on hosts with an older glibc.
- `bouncer7` embeds absolute paths (the build directory in the debug info, which also enters some symbol hashes,
  and the cargo registry path in one panic message of a dependency), so its sha256 depends on where it is built.
  Rebuilt from this directory on the original build host with the same toolchain, the binary differs from the run's
  only in the symbol table and debug sections: after `objcopy --strip-all --remove-section=.note.gnu.build-id` both
  are byte-identical (`.text`, `.rodata`, `.data.rel.ro` and `.data` identical). Elsewhere, check the output instead
  (`test/run_test.sh`).
- Stable rustc 1.100.0 crashed (LLVM SIGSEGV) on this crate on the build host, hence the nightly. An earlier build
  of the plain port (without `split_bits.patch`, stable 1.100.0, sha256 `e133c4e4c1312e92...`) gives the same
  output on every test set below (with the patched binary, `BOUNCER7_SLOWSPLIT=1` selects the original split code).
- Rust unit tests: `cd tools/bouncers/bouncer7 && cargo test --release`.

## Reproducing the bouncer certificates

The input is the list of the 12,422,945 machines that the GPU scan left undecided: the main-scan rows with status
`UNKNOWN` plus the rows of the `OUT` rerun (`SPANMAX = 2^20`) whose status is not `TC`, `CYCLER` or `HALT`, in scan
order (md5 of the lines `8d94f0c7b3ccaeffb350d164cae15906`; see tools/README.md for the scan).

```sh
scripts/build.sh --framework-only                     # _build/lib: busycoq deps + framework (Coq 8.20.1)
tools/bouncers/build.sh
tools/bouncers/make_shards.py residual.txt shards     # 1000 stride shards s0000.txt ... s0999.txt (~12,423 machines)
# stage 1, one single-threaded job per shard (run each in a memory-limited cgroup, about 3 GB)
tools/bouncers/run_shard.sh s3 shards/s0000.txt results/s0000/s3
# stage 2, on the list written by stage 1 (results/<shard>/s3/s4in.txt), about 4 GB per job
tools/bouncers/run_shard.sh s4 results/s0000/s3/s4in.txt results/s0000/s4
# certs/bouncers/ from all shards, then the manifest
scripts/make_bouncer_certs.py results --mode s3
scripts/gen_bouncers.py manifest
```

Settings of the two stages (`run_shard.sh`):

| | stage 1 (`s3`) | stage 2 (`s4`) |
|---|---|---|
| input | every machine of the shard | stage-1 `UNDECIDED` machines with at least 5,000 records and at most 200 candidates (machines dropped by `bpf` count with 0 candidates and `bpf`'s record count) |
| `bpf` | `--first --threads 1 --time-limit 100000000 --space-limit 262144 --max-record-mb 512` | `--first --threads 1 --time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048` |
| `bouncer7` (on the `bpf` survivors) | `--threads 1 --time-limit 100000000 --space-limit 262144 --max-record-mb 512 --certs dec.certs` | `--threads 1 --time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100 --certs dec.certs` |
| Coq (`bbatch.py`) | `gen --n 30 --checker t72i --pa all`; `run --jobs 1 --noscope --timeout 3600` | `gen --n 10 --checker t72i --pa all`; `run --jobs 1 --noscope --timeout 7200` |
| spot check / `certsim` | 5 dropped machines; `certsim 100000000` on 20 certificates | 3 dropped machines; `certsim 1000000000` on every certificate |
| memory per job | 3 GB | 4 GB (records up to 2 GB plus the bit-packed copy) |

All other `bouncer7` options are at their defaults (`--triples first --split greedy --cycle-factor 0`, cycle limit =
time limit), i.e. the upstream algorithm. In both stages the space limit cannot be reached: the record cap bounds the
visited span by `sqrt(2 * max_record_bytes) + 1` cells, so `bpf` is exactly equivalent to `bouncer7`'s candidate
count there. Example cost (shard `s0000` of stage 1, 12,423 machines): `bpf` 594 core-seconds, `bouncer7` on the
6,052 survivors 10,511 core-seconds, 359 machines decided, Coq 1,321 seconds for 12 files.

The run checked, besides `run_shard.sh`'s own checks, that the shard files equal the stride split of the input
(`shards.tsv`), that every Coq-proven statement's machine string is a line of the shard input, and that no machine
was proven twice; `scripts/make_bouncer_certs.py` checks again that every certificate it takes has an `OK` lemma, that
`decided.txt` is that set and that no machine occurs twice. The proof files of this repository are then rendered
from `certs/bouncers/` by `scripts/gen_bouncers.py` (the same statements and proof scripts as `bbatch.py`'s; only
the lemma names, the line layout and the packing into files differ) and compiled by `scripts/build.sh`.

## Faster version (after the run)

After the bouncer run, `bpf.c` and `bouncer7/src/bouncers.rs` were optimized without changing any output (the run
itself used the sources of commit `60f8fd4d`). `main.rs`, the options, the decision rules and the output formats are
unchanged.

- Both programs advance the simulation in macro steps of 8 cells, using lazily built tables of
  (machine, window contents, state, entry side) -> (exit state, side, window contents, steps, visited cells). A macro
  step is used only when no record can occur inside the window and the step budget is not exceeded; otherwise the
  original single-step code runs. `bpf` also uses a 16-cell table, a cache of longer traversals and AVX2 counting.
- `bouncer7` keeps records as bit strings and builds the symbol tape only when needed (`record_bytes` still counts
  the same length, so `RecordMemory` happens at the same point), enumerates the candidates of `find_progressions` in
  closed form in the original order (AVX2 prefilter, exact `u64` recheck), and uses a faster symbolic cycle check.
  `BOUNCER7_CHECKENUM=1` asserts at run time that the new candidate enumeration equals the original one.
- `bouncer7/.cargo/config.toml` aligns loops to 64 bytes (code layout only). Setting `RUSTFLAGS` overrides it: the
  output is the same, stage 2 can be up to about 15% slower. Without AVX2 at run time `bouncer7` falls back to scalar
  code with the same results.

Equivalence was checked against the run's binaries on every column except the time and on every certificate line:
the regression sets of `test/`, 6,000 stage-1 input machines outside the test sets (1,246 certificates), the
step-limit boundary (T-1, T, T+1) of the halting and out-of-space rows, BB(5) machines and the BB(5) bouncer
champions, and the option grid of `bouncer7` (`--max-candidates`, `--cycle-limit` 10 and 1000, `--triples` x
`--split`, `--cycle-factor`, `--max-record-mb`). Not checked: `--cycle-limit` 1 to 3, which the run does not use.

Measured speed (same inputs, alternating runs, ratio of CPU time new/old): `bouncer7` 0.083 with the stage-1 and
0.058 with the stage-2 settings, `bpf` about 0.26; the peak memory of a stage-2 `bouncer7` job fell from about 4.7 GB
to 0.7 GB. Machines whose time goes to the symbolic cycle check gained less in this round (about 0.76; see the second round below). With GCC 15.3.0 the new `bpf`
builds to sha256 `624689bc5d7332c155344cd077a8e2a64d0f1cb28e649be24ab8fb6d5d7a5257`; `certsim` is unchanged.

A second round replaced the hot path of the symbolic cycle check in `bouncer7` (`bouncers.rs`, `turing.rs`) by a
byte-tape implementation (`check_cycle_bytes`) with its own shift rules and macro steps of 8 cells. The old symbolic
code stays as the reference (`BOUNCER7_CHECKENUM=1` compares both at run time) and as the fallback for more than 254
repeaters or an empty repeater, which the run never reaches. The output is again unchanged: checked against the run's
binaries on 498 cycle-heavy stage-1 and stage-2 machines (every column except the time, every certificate line), on
the 12 sets of the first round (including `bpf`), on 1,067 further machines against the rows of the run, at the
cycle-limit boundaries, with `--cycle-factor 0.1`, with overflow checks enabled, and by `test/run_test.sh` and
`cargo test`. Measured speed against the first round (same inputs, alternating runs, ratio of CPU time new/old):
0.168 on cycle-heavy stage-1 machines and 0.382 on cycle-heavy stage-2 machines, about 0.95 on the others.

## Test sets of the decider

Before the run, the patched `bouncer7` was compared with the plain port and with upstream `beaver`: BB(5) random
machines (2,000,000, upstream limits: every column and certificate equal to upstream `beaver`), the 971 known BB(5)
bouncers, 735,480 halting BB(5) machines (none decided), BB(5)/BB(6) champions and 107 halting 7-state machines
(none decided), 2,000 random machines of the input with the stage-1 settings and 64 with the stage-2 settings (every
column except the time and every certificate equal to the plain port). `bpf` was checked against `bouncer7` on about
1.38 million decided machines (none dropped). `certsim` and Coq were run on the certificates as described above.

## Provenance and license

- `bouncer7/src/bouncers.rs` and `bouncer7/src/turing.rs` are ported from busycoq's `beaver` (`beaver/src/decider/bouncers.rs`
  and `beaver/src/turing.rs`, by Maja Kądziołka / @meithecatte, busycoq commit `608ee6cb`); the header of each file
  lists the changes of the port. busycoq, including `beaver`, is MIT-licensed; its license text is
  [LICENSES/busycoq-MIT.txt](../../LICENSES/busycoq-MIT.txt) and applies to these two files.
- `bouncer7/src/main.rs`, `split_bits.patch`, `bpf.c` (which follows the logic of `bouncers.rs`), `certsim.c`,
  `bbatch.py` and the scripts were written for this project and are under the repository's MIT license.
- The crate's dependencies (`array-init`, `bumpalo`, `enum-map`, `itertools`, at the versions of `Cargo.lock`)
  are downloaded by cargo from crates.io and are not included here.

## Run C2 (`run_shard.sh s5`)

Run C2 applies the decider again, with larger limits (the "L1" settings), to the machines that are left after the
bouncer stages 1 and 2, the CTL stages and the halters (11,491,770 machines, none of them in `certs/` or
`halters/` when the run started; stage A of the RRBA run, `certs/rrba/`, was later run on the machines that C2 left
undecided). Its certificates carry the prefix parameters (`bouncer7 --pf`) and are checked with the `BouncersPF`
checker (`bbatch.py --checker pf`). On a sample of 5,000 of these machines the L1 settings decided 42 (0.84%).
The run itself ({{C2_WALL_START}} to {{C2_WALL_END}}, about {{C2_CORE_HOURS}} core-hours of CPU time:
{{C2_DECIDE_CPU_HOURS}} for the decider stages, {{C2_COQ_CPU_HOURS}} for Coq) kept {{C2_BPF_SURVIVORS}} machines
after `bpf` and decided {{C2_DECIDED}} ({{C2_DECIDED_PCT}}); every certificate was proven in Coq.

```sh
tools/bouncers/make_shards.py residual_after_D.txt.gz shards --nshard 9000 --prefix c   # c0000 ... c8999, 1,276-1,277 machines
STAGES=decide tools/bouncers/run_shard.sh s5 shards/c0000.txt results/c0000/s5   # no Coq needed
STAGES=coq    tools/bouncers/run_shard.sh s5 shards/c0000.txt results/c0000/s5   # later, possibly on another host
```

The proven certificates become stage 3 of `certs/bouncers/` (`c2_NN.certs.gz` = slices `cNN00` ... `cNN99`):
`scripts/make_bouncer_certs.py results --mode s5 && scripts/gen_bouncers.py manifest`.

| | run C2 (`s5`) |
|---|---|
| input | the machines left after the CTL stages (see above) |
| `bpf` | `--first --threads 1 --time-limit 10000000000 --space-limit 4194304 --max-record-mb 8192` |
| `bouncer7` (on the `bpf` survivors) | `--threads 1 --time-limit 10000000000 --space-limit 4194304 --max-record-mb 8192 --max-candidates 1000 --certs dec.certs --pf` |
| Coq (`bbatch.py`) | `gen --n 4 --checker pf --pa all`; `run --jobs 1 --noscope --timeout 21600` |
| spot check / `certsim` | 3 dropped machines; `certsim 10000000000` on 2 certificates (at least 1e10 steps, about 30 s each) |
| memory per job | 2 GB (decider about 1.1 GB, coqc up to 1.3 GB) |

`STAGES=decide` runs the stages up to the `certsim` sample, `STAGES=coq` then only the Coq stages in the same
OUTDIR (it requires the finished decider stages); without `STAGES` the job runs everything, as for `s3` and `s4`.
Splitting the passes lets the decider run on hosts without Coq and keeps a host restart from losing finished
Coq work together with decider work. Measured on one core (shard of 300 machines, 12 of them known deciders): `bpf`
0.77 s per machine, `bouncer7` 2.3 s per `bpf` survivor (51%), peak RSS 10 MB (`bpf`) and 1.07 GB (`bouncer7`).

## Certificates for the chunked-prefix checker (`--pf`, `pfparams`)

`coq/framework/BouncersPF.v` (`verify_bouncer_pf72i_correct`) checks a bouncer certificate with a concrete prefix
that is 25 to 30 times faster than that of `verify_bouncer_t72i_correct` (coq/framework/README.md). It needs four
more numbers per certificate: running `n0` steps from the blank tape (the mirrored machine for direction `R`) with
the tape cut into chunks of 10 cells (chunk 0 = cells 0 ... 9, the head starts on cell 0),

- `m`: the number of times the head moves into another chunk within the first `n0` steps,
- `k`: `n0` minus the step of the `m`-th such move,
- `nl`, `nr`: head position minus leftmost visited cell, resp. rightmost visited cell minus head position, right
  after the `m`-th move.

`bouncer7 --certs FILE --pf` writes them after `n1` (`tm dir n0 n1 m k nl nr [...] [...]`), computed by a separate
simulation of `n0` steps of each decided machine after the decider has finished (`src/pf.rs`; the TSV output, the
decision and the plain certificate fields are unchanged, the `time_s` column does not include it).
`pfparams CERTS [OUT]` adds them to existing certificate lines. The values are hints: Coq accepts the lemma for any
values, but only the right ones reproduce the tape of the original checker, so wrong ones make `Qed` fail.
`test/run_test.sh` checks that `bouncer7 --pf` writes the plain certificates with the parameters inserted and that
`pfparams` computes the same parameters; `scripts/gen_bouncers.py` and `bbatch.py --checker pf` render such lines
with the `BouncersPF` checker, and `scripts/gen_bouncers.py` also has a (slow) Python version, `pf_params`, used by CI.
