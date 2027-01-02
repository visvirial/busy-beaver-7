# Certificates

Built by `scripts/make_certs.py` from the gpulin result rows (`TC` and `CYCLER`) of every shard of the final scan
and the `tools/tcplan.c` budgets: one row per machine, all 233,138 `TC`/`CYCLER` machines of the scan (shards
`b000` ... `b126`, `r000`, `r001`), plus the 21,214 `TC`/`CYCLER` machines of the second gpulin pass (plan A, 2^34
steps over the run-C2 input; shards `g000` ... `g021`, added with `make_certs.py --add`, see docs/method.md 2g), plus the 7
translated cyclers among the children of halters (not holdouts; shard `k000`, `--add` with `tools/linref3.c` rows at
2^34 steps, see docs/method.md 2h) and 10 more machines from the second gpulin pass over them (shard `k001`) and 147 among the 26,217 children listed by Andrew Ducharme (shard `k002`). Machines proven by the other
checkers have their own directories, described below. The proof files in `coq/proofs/` are rendered from these rows by `scripts/gen_bitpack.py`, which also writes the `file` and
`lemma` columns. Rows are sorted by file and lemma. (Until December 2026 a row was added only after the machine's
`TC.v` lemma had been accepted on the compute hosts; see the git history up to commit `163e2d5`.)

One file per shard, `certs/<shard>.tsv`, tab-separated, with a header line `tm kind t0 p d L R T n0 file lemma`:

| column | meaning |
|---|---|
| `tm` | the machine, standard text format (7 groups, `---` = undefined transition) |
| `kind` | `TC` (translated cycler, `d != 0`) or `CYCLER` (`d = 0`) |
| `t0` | gpulin certificate: a step count at which the recurring configuration is taken |
| `p` | period in steps (`p > 0`) |
| `d` | head shift per period (`0` for cyclers) |
| `L`, `R` | leftmost / rightmost visited cell at detection (head starts at 0); span = `R - L + 1` |
| `T` | Coq iteration budget: the number of busycoq `TC_state` iterations before the period check (TC: `T_min` of `tools/tcplan.c`, or the fallback `T_m1 = t0 + 3p + span + 1000`; cyclers: `t0 + p + span + 1000`); the bitpack checker reaches exactly the same configuration |
| `n0` | cyclers: `p + 1`, the length of the `find_cycle` search after `T` iterations (used when `p <= 4096`); `0` for TC |
| `file` | proof file, `<shard>/<file>` under `coq/proofs/` (without `.v`), written by `scripts/gen_bitpack.py` |
| `lemma` | lemma name in that file (`nh_<i>`), written by `scripts/gen_bitpack.py` |

In the proof, a TC row becomes `bp_TC2_spec _ T p |d| (R if d > 0, L if d < 0)` and a cycler row
`bp_CY2_spec _ T p n0` (see coq/framework/README.md). All values are hints: a wrong one makes `Qed` fail. For
`p > 4096` the bitpack checker finds the translation itself and does not use `d`; `d` matters only for the fallback
to busycoq's `check_TC`.

Optional `certs/legacy.txt` (one machine string per line): machines to be proven with busycoq's `TC.v`
(`decide_TC_spec`, files `<shard>_T<nnnn>.v`) instead of the bitpack checker. It does not exist as long as the
bitpack checker accepts every row.

Meaning of `(t0, p, d)` (checked independently by `tools/certcheck.c`): let `X` be the configuration after `t0`
steps from the blank tape and `Y` the configuration `p` steps later. Then `X` and `Y` have the same state,
the head of `Y` is `d` cells right of the head of `X`, and `tape_X[x] = tape_Y[x + d]` for every cell `x`
the machine can read during the next periods: `x >= lo` if `d > 0`, `x <= hi` if `d < 0`, `x` in `[lo, hi]`
if `d = 0`, where `[lo, hi]` is the head range during the `p` steps. This implies the machine repeats the
same `p`-step segment forever, shifted by `d` each time.

The Coq proof does not trust the certificate: `p`, `d` and `T` are only hints for the checker, and every
non-halting claim follows from the checker's soundness theorem. The certificate documents how the machine was found
and lets anyone re-check the GPU result without Coq.

Not included on purpose: the internal columns of the gpulin output that only describe which detector slot
fired (`q a b hash src`), and the compute-host column of the internal result files.

## Bouncer certificates (`certs/bouncers/`)

`certs/bouncers/<shard>.certs.gz` (shards `s0000` ... `s0999`, gzip-compressed text) hold one line per machine
proven by the bouncer checker in stage 1 of the bouncer run, 351,200 machines in total, and
`certs/bouncers/<shard>_s2.certs.gz` those of stage 2, 83,381 machines in 1,000 files (a slice without
any stage-2 machine has no file). The input of the bouncer run were the 12,422,945 holdouts
that the gpulin scan left undecided (`UNKNOWN` rows of the main scan and the rows of the `OUT` rerun that are not
`TC`, `CYCLER` or `HALT`), cut into 1000 stride slices `s0000` ... `s0999`; the lines are in the order the bouncer decider
(`bouncer7`, a 7-state port of meithecatte's bouncer decider `beaver/src/decider/bouncers.rs` in the busycoq
repository, which produces certificates for busycoq's `Bouncers.v`) wrote them. Format
(space-separated, exactly as `bouncer7 --certs` prints it; either list may be empty, `[]`):

```
<tm> <dir> <n0> <n1> [(w, r); ...] [(k, n); ...]
```

| field | meaning |
|---|---|
| `tm` | the machine, standard text format (7 groups, `---` = undefined transition) |
| `dir` | `L`: the machine bounces at the left end of the tape; `R`: the same for the mirrored machine |
| `n0` | concrete steps from the blank tape to the start configuration (head at the edge, reading a blank) |
| `n1` | symbolic steps of one bounce cycle |
| `[(w, r); ...]` | `split`: how the tape beside the head is cut into a symbolic tape: `w` plain cells, then a repeated block of `r` cells, and so on (the rest is plain) |
| `[(k, n); ...]` | `shifts`: one entry per shift rule used during the `n1` symbolic steps, in order: tail length `k`, proven by `n` concrete steps |

Each line becomes one lemma `~halts (TM_from_str "<tm>") c0` proven with
`verify_bouncer_t72i_correct _ <dir> <n0> <n1> <split> <shifts>` (coq/framework/README.md). All values are hints: a
wrong one makes `Qed` fail.

Certificates may also have the form written by `bouncer7 --certs ... --pf` (tools/bouncers/README.md), with the four
parameters of the chunked n0 prefix after `n1`:

```
<tm> <dir> <n0> <n1> <m> <k> <nl> <nr> [(w, r); ...] [(k, n); ...]
```

Such a line is proven with `verify_bouncer_pf72i_correct _ <dir> <m> <k> <nl> <nr> <n1> <split> <shifts>`
(coq/framework/BouncersPF.v; `n0` is then informational). All lines of one shard must have the same form; the
stage-3 shards (below) always use this form, the stage-1 and stage-2 shards never.

The proof files are not committed. `scripts/gen_bouncers.py render` writes them to `_build/bouncers/<shard>/` (about
2.2 GB of text; `scripts/build.sh` does this automatically); the packing into files (sorted by estimated Qed time,
files of about 60 s on the reference machine, at most 100 lemmas) is a deterministic function of the certificate
lines (files of about 60 s for stage 1, about 300 s for stage 2 and about 600 s for stage 3, whose lemmas take much
longer).
`certs/bouncers/files.tsv` is the manifest: one row per proof file (`file lemmas est_ms sha256`; `est_ms` is
the estimated compile time on the reference machine), and a first line `# machines <count> sha256 <hash>` with the
number of machines and the sha256 of their sorted list (one machine per line), followed by one such line per stage
(`# stage <k> machines <count> sha256 <hash>`). `scripts/gen_bouncers.py` refuses to
write a file whose text differs from the manifest, and `scripts/check_sources.py` re-renders every file and compares.
`scripts/gen_bouncers.py locate <tm>` prints the file and lemma of a machine.

`scripts/make_bouncer_certs.py` built this directory from the result tree of the bouncer run (`--mode s3` for stage 1,
`--mode s4` for stage 2, `--mode s5` for stage 3; it requires that every certificate's lemma was compiled successfully in that run and copies
the lines unchanged).

**Stage 2.** Stage 2 ran `bouncer7` again on the machines of each slice that stage 1 left `UNDECIDED` with at least
5,000 tape records and at most 200 bouncer candidates (2,419,091 machines), with a budget of 10^9 steps and 2^20
cells and at most 100 candidates per machine. Its certificates have the same format and are checked by the same
lemma form; no stage-2 machine also has a stage-1 certificate.

**Stage 3 (run C2).** Run C2 ran `bpf` and `bouncer7` (`tools/bouncers/run_shard.sh s5`) on the 11,491,770 machines
that were left after the bouncer stages 1 and 2, the CTL stages and the halters, cut into 9,000 stride slices
`c0000` ... `c8999` (`tools/bouncers/make_shards.py --nshard 9000 --prefix c`), with a budget of 10^10 steps and
2^22 cells, records up to 8 GiB and at most 1000 candidates per machine. Its certificates carry the prefix
parameters (`bouncer7 --pf`) and are proven with `verify_bouncer_pf72i_correct`. `certs/bouncers/c2_NN.certs.gz`
(`c2_00` ... `c2_89`) holds the lines of the slices `cNN00` ... `cNN99`, slice by slice in the decider's order; a
group without any proven machine has no file. No stage-3 machine has a stage-1 or stage-2 certificate, a CTL
or RRBA certificate or a row in `halters/*.tsv`. Run C2
decided 76,412 machines, and the lemma of every one of them compiled in its Coq pass: 76,412 machines
in 90 files, rendered into 11,310 proof files. Two more shards of the same form, `c2_90` (5 machines) and `c2_91` (27 machines), hold children of
halters (docs/method.md 2h).

## CTL certificates (`certs/ctl/`)

`certs/ctl/<shard>.certs.gz` (gzip-compressed text, sorted by machine) hold one line per machine proven by
busycoq's CTL deciders. Shard `aNNN` holds the machines of stage A of the CTL run that were decided in the input
chunks `c(10*NNN)` ... `c(10*NNN+9)` (chunks of 5,000 machines of the stage-A input list; 240 shards,
44,422 machines); shard `bNNN` likewise for stage B (chunks of the stage-B input list, which is the stage-A input
minus the stage-A decided machines; 240 shards, 175,381 machines) shard `cNNN` for stage C (the stage-B input
minus the stage-B decided machines and the halters of `halters/halters_sweep.tsv`; 240 shards, 173,004 machines)
and shard `dNNN` for stage D (the stage-C input minus the stage-C decided machines; 240 shards, 79,459 machines);
shard `eNNN` for stage E (the children of halters with more than one `---`, which are not in the holdout list, in
chunks of 200 or 50 machines; 20 shards, 59,453 machines, see docs/method.md 2h) and shard `f000` for stage F (children
that were still open, 1,504 machines; chunk `c0000` is the 82 children of `halters_gpulin34` halters, `c0001` ... `c0008` are pieces
of 200 of the 1,422 decided children of accelerated halters) and shard `g000` for stage G (176 children of 12 later halters),
shards `h000` ... `h002` for stage H (6,134 children of 228 halters), `i000` for stage I (519 holdouts decided by dfgih and Claude Sonnet 5.6) and
`j000`, `j001` for stage J (5,017 children of 189 halters).
These `bNNN` names are unrelated to the main-scan shards of `certs/`. Format (space-separated):

```
<tm> <constructor> <n> <n> ...
```

| constructor | arguments |
|---|---|
| `CPS_LRU_FAR` | `maxT maxS bsz bmaxT len1 len2 len3 LRU_n` |
| `RWL_mod_FAR` | `maxT maxS bsz bmaxT mnc mod len1 len2` |
| `CPS_LRU` | `simT maxT maxS bsz bmaxT len1 len2 len3 LRU_n` |
| `RWL_mod` | `simT maxT maxS bsz bmaxT mnc mod len1 len2` |
| `RNGS_mod_QSym_FAR` | `maxT maxS len1 len2 LRU_n mnc mod NG_n len_h bs_n` |
| `NG` | `simT maxT maxS NG_n len1 len2 LRU_n asth` (n-gram CPS with history, stage I; `asth` is `true` or `false`) |

(constructors of `DeciderParameter` in busycoq's `CTL.v`; `maxT`/`maxS` are step and size limits of the Coq run,
`bsz`/`bmaxT` the block size and its simulation limit, the others parameters of the tape language). Each line
becomes one lemma `~halts (TM_from_str "<tm>") c0` proven with `decide_nonhalt_spec _ (<constructor> <n> ...)`; all
values are hints, a wrong one makes `Qed` fail. A FAR certificate (`CPS_LRU_FAR`, `RWL_mod_FAR`, `RNGS_mod_QSym_FAR`)
with `maxT >= 2*10^7` (the limits raised 10 or 100 times) is proven with `decide_nonhalt_cps_spec` of
`coq/framework/CTLIter72.v` instead (same arguments, same FAR closure with a memory-bounded fuel iterator, see
coq/framework/README.md); its file imports `CTLIter72` as well. 4,909 files contain such a lemma (149 of stage B,
1,936 of stage C, 2,824 of stage D); all other files are rendered exactly as before.

As for the bouncers, the proof files are not committed: `scripts/gen_ctl.py render` writes them to `_build/ctl/`;
the packing (sorted by estimated Qed time, files of about 120 s on the reference machine, at most 100 lemmas) is a
deterministic function of the certificate lines. `certs/ctl/files.tsv` is the manifest (`file lemmas est_ms
sha256`, plus `# machines <count> sha256 <hash>` and `# stage <letter> machines <count> sha256 <hash>`).
`scripts/make_ctl_certs.py` built this directory from the decider result of each stage and its Coq check (only terms
whose lemma compiled; every machine must be in that stage's input list). For stage C it also took the certificates
found later for machines whose printed certificate failed in Coq (`--rescue`, coq_pass `r` below); a decided machine
without any compiled lemma would be left out (none in stage C).

**Provenance.** `certs/ctl/provenance/<stage>.tsv.gz` (gzip-compressed, header `tm chunk config coq_pass`,
tab-separated, sorted by machine) records where each certificate of that stage came from:

| column | meaning |
|---|---|
| `tm` | the machine (one row per certificate of the stage, no other rows) |
| `chunk` | the input chunk `cNNNN` (5,000 machines of the stage input list; stage E: 200 or 50 children, numbered as in docs/method.md 2h; stage F: a piece of the list of decided machines, see above; stages H and J: one chunk per group of configurations, see docs/method.md 2h; stage I: `c0000`) the machine was decided in; the shard is `<stage><NNNN // 10>` |
| `config` | the deciding configuration: 1-based line number in `docs/ctl_stage<STAGE>_configs.txt` (the stage's cascade, in order) of ccz181078's C++ decider, see docs/method.md (stage I: the settings of dfgih's decider) |
| `coq_pass` | `1`: the term printed by `main.cpp to_coq` for that configuration compiled as is; `2`: it needed `maxT` and `maxS` raised 10 times (the stored term is the raised one); `3`: raised 100 times (stages C and D); `r`: the stored term is not the one printed for the deciding configuration but another certificate whose lemma compiled (stage C only: 118 machines, 117 of configuration 8 and 1 of configuration 6, whose printed term failed at every limit, with `NG_n`/`bs_n` found by a corrected C++ search, see docs/method.md; 4 machines whose lemma was compiled from the term of another configuration of the cascade in a test sample of the Coq check; stage F: 1 machine); `config` is still the deciding configuration |

The provenance is documentation only: the proofs do not depend on it. `scripts/gen_ctl.py check` (and therefore
`scripts/check_sources.py`) checks that every certificate has exactly one provenance row, that the chunk belongs to
the certificate's shard and that the configuration exists.

## RRBA certificates (`certs/rrba/`)

Stage A of the RRBA run is committed: 770,762 machines in 484 shards (`a000` ... `a538`; a shard without any
proven machine has no file), 7.3 MB gzip-compressed. The chunks are those of run C2 of the bouncer decider
(`bouncer7`, stage 3 of `certs/bouncers/`, see above): the list of the 11,491,770 machines left after the bouncer
stages 1 and 2, the CTL stages A-D and the halters, split into 9,000 stride chunks `c0000` ... `c8999` (line `i` of
the list, from 0, goes to chunk `i mod 9000`, in list order; `tools/bouncers/make_shards.py --nshard 9000 --prefix c`). The input of stage A were the 4,016 chunks
whose C2 run had finished (`c0003` ... `c5383`, 5,128,432 machines), each minus the machines that C2 decided in it
(33,947 in total): 5,094,485 machines. Stage A ran only the first row `RL` of the cascade (`docs/rrba_stageA_configs.tsv`) and
decided 770,762 of them (15.1%); the lemma of every DECIDED machine compiled in the run. `certs/rrba/chunks/a.tsv`
lists the 4,016 chunks (input count and sha256 as run, DECIDED, proven). Because every chunk was run only after its
C2 run had finished and without the machines C2 decided, no RRBA machine has a stage-3 bouncer certificate, and the
input of each chunk (count and sha256 in `chunks/a.tsv`) equals the chunk of the C2 list minus its stage-3 machines
(checked against the committed stage-3 certificates before publication; `scripts/check_sources.py` checks the
disjointness).

Stages B, C and D of the RRBA run are committed as well (1,507,380 machines in 2,014 shards,
13.6 MB), and so is stage E (168,005 machines in 355 shards, 1.6 MB). They were decided by `rrba-rs`, a Rust port of `RRBA72.decide_loop2` used as a drop-in
replacement of `rrba72` (see docs/method.md), and only machines whose lemma then compiled in the Coq check of the run
got a certificate:

| stage | shards | input | cascade (`docs/rrba_stage<STAGE>_configs.tsv`) | DECIDED | proven (certificates) |
|---|---|---|---|---|---|
| B | `b000` ... `b538` | the 4,323,723 machines of the 4,016 stage-A chunks that stage A did not decide | `RA` -> `RB` -> `RC4` | 235,465 | 235,465 |
| C | `c000` ... `c899` | 4,984 further C2 chunks (c0000 ... c8999) whose C2 run had finished, each minus the machines C2 decided in it: 6,320,873 machines | `RL` | 975,701 | 975,701 |
| D | `d000` ... `d899` | the 5,345,172 machines of the stage-C chunks that stage C did not decide | `RA` -> `RB` -> `RC4` | 296,270 | 296,214 |
| E | `e000` ... `e354` | the 8,870,535 holdouts open on 2026-12-23, in 3,549 chunks `o0000` ... `o3548` of 2,500 machines (consecutive pieces of the sorted list) | `V2` -> `V8` -> `V4` -> `V3` -> `V6` -> `V5` | 168,005 | 168,005 |

11 of these lemmas (1 of stage B, 10 of stage D, all `RC4`) hit the 1,800 s limit per file of the run's Coq check and were
compiled later, one per file with a longer limit (see docs/method.md 2c'). 56 DECIDED machines of stages B-D already had a
`TC`/`CYCLER` certificate of the second gpulin pass (plan A, `certs/gNNN.tsv`, published first) and get no RRBA
certificate. Every chunk of stages B, C and D was run only once, its input was checked
against the run outputs of the stage it comes from (stage A, run C2, stage C) before publication, and no machine of
stages B-D has a stage-A, stage-3 (or any other C2-decided), TC/CYCLER, bouncer or CTL certificate or a halters row.
Together: 11,491,770 machines in the C2 list - 76,412 of stage 3 = 11,415,358, - 770,762 RRBA machines of stage A =
10,644,596; minus the 21,214 `TC`/`CYCLER` machines and 21,151 halters of the second gpulin pass = 10,602,231,
- 1,507,380 RRBA machines of stages B-D = 9,094,851, - 224,332 machines of the accelerated simulator (`certs/accel/`)
- 168,005 RRBA machines of stage E, - 1,211 halters found by ctpoyo, 519 CTL machines of stage I and 1 halter found by calr3 = 8,700,783 open holdouts.

`certs/rrba/<shard>.certs.gz` (gzip-compressed text, sorted by machine) hold one line per machine proven by busycoq's
RRBA deciders (`RRBA.v`, by ccz181078; 7-state instance `coq/framework/RRBA72.v`). The RRBA run applies the cascade
of `tools/rrba/configs.tsv` to its input list in chunks, one `tools/rrba/run_shard.sh` job per chunk (named
`<letters><digits>`, e.g. `c0123`); shard `aNNN` holds the machines of stage A of the RRBA run proven in the chunks
numbered `10*NNN` ... `10*NNN+9`, and shards `bNNN` ... `eNNN` likewise those of stages B to E (every
stage has its own letter, cascade and chunk table). (These names live
in `certs/rrba/` and are unrelated to the CTL shards of `certs/ctl/` or the main-scan shards of `certs/`.) Format
(space-separated, the line of `dec.certs` that `run_shard.sh` wrote for the machine; unchanged in stages A to D, with a smaller `maxT` and the
ninth field in stages E, F and J):

```
<tm> <config> <minb0> <minb1> <n_skip> <loop1> <k> <maxT> [fast]
```

| field | meaning |
|---|---|
| `tm` | the machine, standard text format (7 groups, `---` = undefined transition) |
| `config` | name of the deciding row of the cascade (`RL`, `RA`, `RB`, `RC4`; stage E: `V2` ... `V8`; stages F and J: all of these; stage G: `RL`, `RA`, `RB`, `RC4`); `docs/rrba_stage<STAGE>_configs.tsv` is the cascade of the stage (a copy of the run's `tools/rrba/configs.tsv`), and the six numbers must be that row's parameters (a `fast` line may have a smaller `maxT`) |
| `minb0 minb1` | the pair `min_b` (thresholds of `find_all_loop1` in `RRBA.v`) |
| `n_skip` | the number of `preprocess` passes of `find_loop2` |
| `loop1` | `1`: `loop1_as_loop2 = true` (`decide_loop1_spec'`, `rrba72_loop1_correct`); `0`: `false` (`decide_loop2_spec'`, `rrba72_loop2_correct`) |
| `k` | the bound `k` of `decide_loop2` |
| `maxT` | the limit `maxT` of `decide_loop2` on the number of rules built (not of machine steps) |
| `fast` | only in stages E, F and J: the lemma uses the faster search of `coq/framework/RRBAFast72.v`. All lines of a shard have it, or none |

Each line becomes one lemma `~halts (TM_from_str "<tm>") c0` proven with
`rrba72_loop<1|2>_correct _ (<minb0>%nat, <minb1>%nat) <n_skip> <k> <maxT>%N` (`rrba72_fast<1|2>_correct` for a `fast`
line; coq/framework/README.md); the
theorems hold for all arguments, so the values are hints: a wrong one makes `Qed` fail.

As for the bouncers and the CTL machines, the proof files are not committed: `scripts/gen_rrba.py render` writes them
to `_build/rrba/<shard>/<shard>_R<nnnn>.v` (in stages A to D the lemma lines are exactly those that `tools/rrba/rbatch.py`
compiled in the run); the packing (sorted by estimated Qed time, files of about 120 s, in stage E about 300 s, on the reference machine, at most 100
lemmas) is a deterministic function of the certificate lines. `certs/rrba/files.tsv` is the manifest (`file lemmas est_ms
sha256`, plus `# machines <count> sha256 <hash>` and `# stage <letter> machines <count> sha256 <hash>`).
`scripts/make_rrba_certs.py` builds this directory from the finished `run_shard.sh` output directories of a stage: only
machines whose lemma compiled and passed `rbatch.py check` in the run (`decided.tsv`) get a line; a DECIDED machine
whose lemma failed is left out and counted. With `--maxt TABLE` it writes `fast` lines with the `maxT` of the table.

**Chunk table.** `certs/rrba/chunks/<stage>.tsv` (header `chunk input input_sha256 decided proven`, tab-separated,
sorted by chunk) has one row per input chunk of the stage: the number of input machines, the sha256 of the chunk's
input list (one machine per line, in input order), the number of machines `rrba72` decided and the number proven
(certificate lines). `certs/rrba/slow.tsv` lists the measured time of the 3,051 lemmas that are far slower than the
estimate formula; it is used only for packing and planning. `scripts/gen_rrba.py check` (and therefore `scripts/check_sources.py`) requires that the proven
counts of the chunks of every shard add up to its certificate lines. Like the CTL provenance, the table is
documentation: the proofs do not depend on it.

**Stage table.** `certs/rrba/stages.tsv` (header `stage input runner`, tab-separated) states for every stage where its
input comes from and which runner decided it: input `C2` means that each chunk is the chunk of the C2 list minus the
machines C2 decided in it (stages A and C), `OPEN` that the chunks are pieces of the list of open holdouts (stage E) or the lists of open children of halters (stages F, G and J), a stage letter means that each chunk is that stage's input of the same
chunk minus the machines that stage DECIDED there (stage B from A, stage D from C); the runner is `rrba72` (stage A)
or `rrba-rs` with the sha256 of its binary (stages B-G and J). `scripts/gen_rrba.py check` checks on the chunk tables that
every stage with certificates is listed, that a stage with input `p` has exactly the chunks of `p` with undecided
machines, each with input = input(`p`) - DECIDED(`p`), and that no chunk is in two stages with input `C2`. The
machine lists of the chunks were checked against the run outputs before publication (their sha256 are in the chunk
tables). The machines of a FAILED lemma are not in the next stage's input of that chunk either (the next stage starts
from DECIDED, not from proven), so they stay open.

## Halt certificates (`certs/halt/`)

`certs/halt/<table>.tsv` (plain text, tab-separated, header `tm steps rounds`, sorted by machine) holds one row for
every machine of `halters/<table>.tsv`, for the four tables `halters` (6,009 rows), `halters_ext` (5,841),
`halters_sweep` (18,475) and `halters_gpulin34` (21,151): 51,476 machines; and for `halters_children`
(1,406 halting children of halters, not holdouts, docs/method.md 2h), `halters_children2` (471 more of them) and `halters_ctpoyo` (2 halters found by ctpoyo).

| column | meaning |
|---|---|
| `tm` | the machine, standard text format (7 groups, `---` = undefined transition) |
| `steps` | the step count of the halter table (steps until the undefined transition is reached, counting it); not used by the proof, only for the time estimate and the check against the table |
| `rounds` | the hint `p` of `bp_HALT_spec` (coq/framework/BPHalt.v): the simulator runs at most `p * 1024` chunk macro steps; `steps / 1024 + 2` (every macro step is at least one machine step, so `steps / 1024 + 1` would suffice) |

Each row becomes one lemma `halts (TM_from_str "<tm>") c0` (a positive claim) proven with
`bp_HALT_spec _ <rounds>%positive`. The value is a hint: a wrong value, or a machine that does not halt, makes `Qed`
fail.

The proof files are not committed: `scripts/gen_halt.py render` writes them to `_build/halt/<table>/<table>_H<nnnn>.v`;
the packing (sorted by estimated Qed time, `0.4 s + steps / 2e8` per lemma on the reference machine, files of about
120 s, at most 100 lemmas) is a deterministic function of the rows. `certs/halt/files.tsv` is the manifest (`file
lemmas est_ms sha256`, plus `# machines <count> sha256 <hash>` and `# table <table> machines <count> sha256 <hash>`).
`scripts/gen_halt.py certs` wrote the certificate files from the halter tables; `scripts/gen_halt.py check`
(and therefore `scripts/check_sources.py`) re-renders every file and compares it with the manifest, and requires that
the machines of `certs/halt/<table>.tsv` are exactly those of `halters/<table>.tsv` with the same `steps`, that
`rounds * 1024 >= steps`, and that no halting machine has a TC/CYCLER certificate (the bouncer, CTL and RRBA checks
already exclude every machine of `halters/*.tsv`).

## Accelerated-checker certificates (`certs/accel/`)

`certs/accel/<shard>.certs.gz` holds one line per machine that the accelerated block simulator
([tools/blocksim/](../tools/blocksim/README.md)) decided and that `accel_halts` / `accel_nonhalts` of
[BlockSim72.v](../coq/framework/BlockSim72.v) proves. Shards `h<NNN>` hold halting machines, shards `n<NNN>` machines that
never halt (translated cyclers and cyclers); 1,000 machines per shard, sorted by machine within each kind. The
100 machines of shard `n100` and the machines of the shards `h900` ... `h940` and `n920` ... `n940` (13,417 halting, 95 not) are
children of halters (docs/method.md 2h) and not in the holdout list. The shards `h950` and `h951` are 1,205 holdouts found by ctpoyo.
All others are holdouts as well.

    <tm> <H|N> <p> <K> <N> <steps>

| field | meaning |
|---|---|
| `tm` | the machine, standard text format |
| `H` / `N` | the claim: halts / does not halt |
| `p` | block size of the run-length encoded tape, 1 to 12 |
| `K` | largest number of cell-by-cell steps inside one window |
| `N` | largest number of chain operations: those counted by `tools/blocksim`, plus 16 |
| `steps` | `H`: steps until the undefined transition is reached, counting it, as computed by `tools/blocksim`; `N`: `-` |

Each line becomes one lemma. `p`, `K` and `N` are hints: bad values can only make `Qed` fail, never prove a false claim. **`steps` is a
simulation result, not a proven number**: the lemma says that the machine halts, not when.

The proof files are not committed: `scripts/gen_accel.py render` writes them to `_build/accel/<shard>/<shard>_A<nnnn>.v`.
`certs/accel/files.tsv` is the manifest (`file lemmas est_ms sha256`, plus the count and set hash of all machines and of
either kind). `scripts/gen_accel.py check` (and therefore `scripts/check_sources.py`) re-renders every file, compares it
with the manifest, and requires that no machine has a certificate of another family or a row in `halters/*.tsv`.

## Dedicated proofs (`certs/special/`)

`certs/special/index.tsv` has one row per machine with a hand-written proof in [coq/special/](../coq/special/README.md): `tm`, `claim` (`H`: halts),
`module` and `theorem` of the proof, `proof` (`exact`: the theorem is the claim; `compute`: it has a premise `<computation> = true`, and the claim
file carries out the computation), `uses` (framework files besides the common ones), `est_ms`, `steps` (from a separate program, not proven) and
`source`. `scripts/gen_special.py` renders the claim file of each machine from this row; `certs/special/files.tsv` is the manifest.
