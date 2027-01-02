# Method

## 1. The decider (`gpulin`)

`tools/gpulin.cu` (CUDA) runs each machine from the blank tape for at most `MAXSTEPS` steps and reports
`HALT`, `CYCLER`, `TC` (translated cycler), `OUT` (visited span exceeded `SPANMAX`), `UNKNOWN` or `BADTM`
(malformed input line). `tools/linref3.c` is a plain CPU reference of the same specification (the header of
`linref3.c` is the normative description); on every regression configuration the two produce byte-identical
output (all 13 columns).

### Criterion (Lin recurrence)

A certificate is `(t0, p, d)`. Let `X` be the configuration at step `t0` and `Y` the one at step `t0 + p`.
The machine is a (translated) cycler if `X` and `Y` have the same state, the head moved by `d`, and the tape
of `X` equals the tape of `Y` shifted by `d` on every cell the machine can still read:

- `d > 0`: `tape_X[x] = tape_Y[x + d]` for all `x >= lo`, where `lo` is the leftmost head position during the
  `p` steps (cells right of a right-record head are blank in both);
- `d < 0`: mirror image, `x <= hi`;
- `d = 0` (cycler): equality on the head range `[lo, hi]`; the detector actually compares the whole visited
  tape, which is stronger.

Then the same `p`-step segment repeats forever, so the machine never halts.

### Where the snapshots `X` come from

- `C` slot (cyclers): a full-tape snapshot at steps `0, 1, 2, 4, ..., 2^k`, compared whenever state and head
  position repeat (a head-word + position-aware tape hash is only a filter; the decision is an exact compare).
- `R` / `L` slots (translated cyclers): a full-tape snapshot at the first right (left) record after each
  `2^k`, compared at every later record in the same state.
- `r` / `l` slots: the `K` cells at the head at record number `1, 2, 4, ..., 2^j`.
- Snapshots are taken only before `LINBUDGET` (rounded up to a power of two `2^K`); existing snapshots stay
  checked until `max(2^K, LINEND)` (`LINEND` defaults to `MAXSTEPS`).

### Budgets of the BB(7) run

- Input: the current BB(7) holdout list, 12,662,080 machines (TBD: exact source and hash), shuffled into 127
  batches `b000`..`b126`.
- `MAXSTEPS = LINBUDGET = 2^30`, `K = 4096`.
- Main scan with `SPANMAX = 2^19`; every `OUT` row is run again with `SPANMAX = 2^20` (shards `r000`, ...).
  A machine that stays within `2^19` cells gives the same row at `2^20`, so the result equals a single run
  at `2^20`.
- With `MAXSTEPS = LINBUDGET` the grace window is empty, so some translated cyclers whose recurrence is
  confirmed only after `2^30` steps are reported `UNKNOWN`. This affects completeness only, never soundness.

## 2. Coq certificate

The proofs of this repository use the **bitpack checker** (`coq/framework/BPTC.v`, section 2a). Its budget `T` is
the budget of busycoq's `TC.v` decider (this section): the bitpack checker reaches exactly the configuration that
`TC.v` reaches after `T` iterations and falls back to `TC.v`'s own checks. An earlier run on the compute hosts
proved 105,985 of the machines with `TC.v` alone before it was replaced (git history up to commit `163e2d5`).

`TC.v` does not use the gpulin certificate. It is busycoq's decider, instantiated for 7 states
(`TC72 := TC BB72`), whose soundness theorem is

```coq
decide_TC_spec : decide_TC tm ls = true -> ~halts tm c0
```

Parameter `ls = [([T], n0)]`: run `T` iterations of the record-based `TC_state` (one iteration = one step, or
one record event when the head enters an unvisited cell), then

- `n0 = O` (translated cyclers): `check_TC` looks for the smallest `n` such that the last `2n` records are
  periodic with period `n` (records are compared by length, direction and a hash of the transition
  segment), then simulates the candidate period `p` on a bounded configuration and compares. Cost about
  `T + 2p` iterations.
- `n0 = p + 1` (cyclers): `BoundedConfig.find_cycle` runs `n0` steps looking for a repeated configuration.
  `check_TC` cannot prove a cycler (no new records). `T = t0 + p + span + 1000`.

Budget for translated cyclers (`tools/tcplan.c`): `T_min`, the first record event at which `check_TC`
succeeds, found by an exact C emulation of `TC_state` and `check_TC`. If Coq rejects `T_min` (for example
because Coq's segment hash and the emulation's hash disagree), or `tcplan` finds none, the conservative
`T_m1 = t0 + 3p + span + 1000` is used instead (at least two full record periods after `t0`, plus one record
event per visited cell). A wrong budget can only make `Qed` fail; it cannot make a false lemma.
`scripts/make_certs.py` applies this rule to the gpulin rows of every shard and writes `certs/`.

The boolean is checked with `vm_cast_no_check (eq_refl true)`: the kernel re-checks the conversion
`decide_TC ... = true` at `Qed` with the VM. Assumptions are only the `PrimInt63` primitives and
`Uint63.eqb_refl` / `Uint63.eqb_correct` (63-bit record times and hashes).

## 2a. The bitpack checker used by the repository

`bp_TC2_spec tm T P d sg : bp_TC2 tm T P d sg = true -> ~halts tm c0` and
`bp_CY2_spec tm T P n0 : bp_CY2 tm T P n0 = true -> ~halts tm c0` (`coq/framework/BPTC.v`) are proven in Coq
against the same `TM.v` semantics. `bp_TC2` runs the first `T` iterations with macro steps over 10-cell chunks
(one table lookup per macro step, the table entries proven correct by `mkent_spec`) and produces exactly the
configuration that busycoq's `TC_state.upds` reaches after `T` iterations. It then checks the period: for
`P > 4096` directly, by running `P` steps from a configuration whose far-left tape is an arbitrary stream and
requiring the result to be the same configuration shifted (left translations by mirroring the machine); otherwise,
or if that fails, with busycoq's `check_TC` (period list from `P`, `d` and its sign). For cyclers, after the `T`
iterations the direct check (translation 0) or busycoq's `find_cycle` with `n0` steps. The certificate values are
hints only; `d` is not used by the direct check. Assumptions: `PrimInt63.*` (now including `ltb`) and
`Uint63.eqb_refl` / `Uint63.eqb_correct`. Speed: about 33 times faster than `decide_TC` on the same certificates.
Details: coq/framework/README.md.

## 2b. Bouncers

A bouncer is a machine whose tape, seen at the moments when the head returns to one end, consists of blocks that
are repeated once more on every return. busycoq's `Bouncers.v` (`verify_bouncer`) checks a certificate for this
behavior: after `n0` concrete steps from the blank tape the head is at one end reading a blank; the tape is cut into
plain cells and repeated blocks (`split`); `n1` symbolic steps are executed, where passing over a repeated block is
one shift rule (`shifts`: tail length and the number of concrete steps that prove it); if the machine is back in the
same state at the same end and the new symbolic tape is a special case of the old one, it never halts.

- **Decider**: `bouncer7`, a 7-state port of meithecatte's `beaver/src/decider/bouncers.rs` (busycoq), which
  produces exactly these certificates. Stage 1 ran on the 12,422,945 machines left undecided by the GPU scan, with a
  budget of 10^8 steps and 2^18 cells, after an exact prefilter that only drops machines without any bouncer
  candidate (the prefilter cannot drop a machine that `bouncer7` would decide). It decided 351,200 machines.
  Stage 2 ran on the 2,419,091 machines that stage 1 left undecided with at least 5,000 tape records and at most
  200 bouncer candidates, with a budget of 10^9 steps and 2^20 cells and at most 100 candidates per machine (the
  same prefilter first). It decided 83,381 more machines.
  Stage 3 (run C2, `tools/bouncers/run_shard.sh s5`) ran on the 11,491,770 machines left after stages 1 and 2, the
  CTL stages A-D and the halters, cut into 9,000 slices `c0000` ... `c8999`, with a budget of 10^10 steps and 2^22
  cells, tape records up to 8 GiB and at most 1000 candidates per machine (the same prefilter first; it kept
  5,597,376 machines, 48.7%). It decided 76,412 more machines
  (0.66%); `bouncer7 --pf` also wrote the prefix parameters of the stage-3 checker (below). No decided
  machine halts within the budget (0 halters among the decider's results, as expected after the halting
  sweep). As in stages 1 and 2, every slice was also checked by a spot check of the prefilter (3 dropped machines per
  slice re-run without it: none decided) and by `certsim`, an independent simulator, on 2 certificates per slice for
  at least 10^10 steps: 15,271 of 17,303 consistent with the certificate to the end,
  2,032 consistent until `certsim`'s fixed tape of 2^25 cells was exhausted, none contradicting it.
  Some certificates take `certsim` days, so its run was capped at 12 h of wall-clock time per slice (`XCMAX` in
  `run_shard.sh`; slices started before the cap was added were stopped the same way after 12 h): in
  450 slices the cap was reached first and 683 sampled certificates were not
  finished (their rows are absent; the rows finished before the cap are counted above). The sample is a cross-check
  only: every certificate is checked by Coq.
- **Coq**: `verify_bouncer_t72i_correct` (`coq/framework/BouncersT72I.v`): the same certificate semantics as
  `verify_bouncer`, reimplemented with structural `Fixpoint`s over binary step counts so that `vm_compute` evaluates
  it in time linear in the steps (busycoq's `Program`/well-founded definitions are exponential under `vm_compute`),
  with the machine and its mirror image tabulated once. Soundness is proven from `Bouncers.v`'s own lemmas; unlike
  busycoq's `verify_bouncer_correct` it needs no functional extensionality, so the lemmas are axiom-free.
  Stage-3 lemmas use `verify_bouncer_pf72i_correct` (`coq/framework/BouncersPF.v`): the same check, except that the
  `n0` concrete steps of the prefix run over 10-cell chunks; the parameters `m k nl nr` that say how the prefix is
  computed are hints like the others, and the theorem holds for all of their values (also axiom-free).
- **Proof files** are rendered from the certificates (`scripts/gen_bouncers.py`), not committed; the manifest
  `certs/bouncers/files.tsv` pins the sha256 of every rendered file. Every one of the 351,200 stage-1 lemmas was
  compiled in the bouncer run on the compute hosts (files of 30 lemmas) and again, in the repository layout, with
  `scripts/build.sh` before the commit. Every one of the 83,381 stage-2 lemmas was compiled in the bouncer run
  (files of 10 lemmas, the same checker and lemma text); The stage-2 files were compiled in full before publication, split over several machines by file list; the logs were checked with scripts/check_log.py.
  Every one of the 76,412 stage-3 lemmas was compiled in the Coq pass of run C2 (files of 4 lemmas, the same
  checker and lemma text; 225.6 s per lemma on average, at most 2,036 s); a spread of 8 stage-3 proof files was compiled again from the repository layout with `scripts/build.sh` before the commit (no failure).

## 2c. CTL machines (stages A, B, C and D of the CTL run)

A closed tape language (CTL) proof shows that a set of configurations, described by a finite automaton over the
tape contents, contains the start configuration, is closed under the machine's step relation and contains no
halting configuration. busycoq's `CTL.v` (ccz181078) contains several such deciders that build the automaton
themselves and are proven sound in Coq once for all machines: `FAR` ("finite automata reduction") with the
languages `CPS_LRU` (closed position set with an LRU history of `len` symbols) and `RWL_mod` (repeated word list
modulo `mod`), on block machines of block size `bsz`, and `RNGS_mod` (repeated n-grams of `NG_n` symbols modulo
`mod`; `RS_mod` is its special case `NG_n` 1); and `CTL` with the same languages after `simT` concrete
steps (the `MitM_CTL` configurations of the C++ decider). `decide_nonhalt tm arg` runs the decider selected by `arg`
inside Coq (`vm_compute`), and `decide_nonhalt_spec` states that `true` implies non-halting.

- **Decider**: ccz181078's C++ decider (github.com/ccz181078/TM, branch `FAR`, commit
  `1776181277e86f59862a18c3e0a1214df6b05808`, `main.cpp`), the same algorithms as `CTL.v`. It was built for 7
  states (`#define BB7` instead of `#define BB6`) with one more change that does not affect any result: `exec` mode
  also prints each machine's result and run time to stderr. Which configuration decided each machine, in which input
  chunk, and whether its Coq term needed raised limits is recorded in `certs/ctl/provenance/` (see
  certs/README.md). Stage A applied a cascade of 19 configurations (`docs/ctl_stageA_configs.txt`, in order) to the
  11,982,511 holdouts that are neither proven by the bitpack or bouncer checker nor listed as halters; each machine
  was given to the next configuration only if the previous ones failed. It decided 44,422 machines (0.37%).
  Stage B applied 3 more configurations (`docs/ctl_stageB_configs.txt`, `maxT` 10^6) in the same way to the
  11,938,089 machines that stage A left undecided and decided 175,381 machines (1.47%).
  Stage C applied 8 more configurations (`docs/ctl_stageC_configs.txt`: `RS_mod` and `RNGS_mod` with `maxT` 10^6,
  same decider binary) in the same way to the 11,744,233 machines left after stage B (its undecided machines minus
  the halters of `halters/halters_sweep.tsv`) and decided 173,004 machines (1.47%).
  Stage D applied 8 more `RS_mod`/`RNGS_mod` configurations (`docs/ctl_stageD_configs.txt`, `maxT` 10^6; larger
  `NG_n` and `mod` 6) in the same way to the 11,571,229 machines left after stage C and decided 79,459 machines
  (0.69%).
- **Certificates**: for each decided machine, `main.cpp to_coq` re-runs the deciding configuration and prints the
  `DeciderParameter` term (for example `CPS_LRU_FAR 200000 100000 6 3200 1 2 0 0`: `maxT maxS bsz bmaxT len1 len2
  len3 LRU_n`). The Coq decider can need more steps than the C++ run: in stage A, 2,272 of the 44,422
  lemmas (5.1%) failed with the printed limits, and all of them passed with `maxT` and `maxS` raised 10 times; in
  stage B, 149 of the 175,381 (0.08%), all of which passed the same way. The certificate stored in `certs/ctl/` is the term whose lemma compiled.
  Stage C prints every certificate as `RNGS_mod_QSym_FAR` (`RS_mod` with `NG_n` 1). Of its 173,004 lemmas,
  169,494 compiled as printed, 3,234 with `maxT` and `maxS` raised 10 times and 154 with them raised 100 times.
  Stage D likewise: of its 79,459 lemmas, 76,635 compiled as printed, 2,812 with tenfold and 12 with 100-fold
  limits; none failed.
- **Stage-C n-gram mismatch and rescue**: 118 lemmas (117 of configuration 8, `RNGS_mod` `NG_n` 12, and 1 of
  configuration 6) failed at every limit (100-fold `maxT`, or a time-out there). For the first 36 of them, all of
  configuration 8, the cause was established: the C++ and Coq deciders build different n-grams. The C++ `RNGS_mod::push` takes the last `NG_n`
  symbols with `Word::pop(NG_n)`, which pads a shorter word with zeros to length `NG_n`; `CTL.v` takes
  `firstn NG_n (y'::x0)`, which does not pad. So during the first `NG_n - 1` symbols after the first nonzero one the
  two automata differ, the C++ one being coarser; for these machines it closed in C++ but not in Coq, where
  `decide_nonhalt` just returns `false` (no soundness question: Coq rejects the certificate; the padded n-grams are
  also true n-grams, since the tape outside is blank). With that one line of the C++ decider changed to behave like
  `CTL.v` (`t.pop(min(NG_n, t.len))`), the C++ result predicted the Coq result on all samples checked (all 36
  failures fail, 200 compiled configuration-8 lemmas and 120 retried lemmas of configurations 2-7 pass, given
  enough steps). A search over `NG_n` and `bs_n` with the corrected decider found certificates for all 118
  (`maxT` 2*10^7): 113 with `NG_n` 11 and `bs_n` 4 (`RNGS_mod_QSym_FAR 20000000 10000000 0 0 0 1 2 11 24 4`), 5
  with other values (`NG_n` 4, 14 or 16); every lemma compiled (29.9 s on average, at most 185 s). 4 more machines
  have a compiled lemma whose certificate was printed by another configuration of the cascade (a test sample of the
  Coq check). These 122 are marked `coq_pass` `r` in `certs/ctl/provenance/c.tsv.gz`, with `config` still the
  deciding configuration; every machine decided by stage C has a certificate.
- **Coq**: `decide_nonhalt_spec` from `CTL.v` (unmodified upstream file, commit `4075252`; this version is
  axiom-free apart from primitive integers and arrays) instantiated by `coq/framework/CTL72.v`
  (`Module CTLDecider72 := CTLDecider BB72.`, derived from upstream `CTL62.v`). Lemmas with a FAR certificate and
  `maxT >= 2*10^7` (the raised-limit retries and the stage-C rescue) use `decide_nonhalt_cps_spec` of
  `coq/framework/CTLIter72.v`: the same FAR closure, run by a continuation-passing fuel iterator instead of
  `Eqb.N_iter_until`, whose recursion keeps old persistent-array versions alive in the VM so that memory grows with
  the work (up to 9.7 GB for one `maxT 2*10^8` lemma); its soundness proof reuses `CTL.v`'s `FAR.upd_spec` and
  `FAR.init_WF` (see coq/framework/README.md).
- **Proof files** are rendered from the certificates (`scripts/gen_ctl.py`), not committed; the manifest
  `certs/ctl/files.tsv` pins the sha256 of every rendered file. Every lemma was compiled in the CTL run on the compute
  hosts (files of 40 lemmas for the first pass, 10 for the retries; the same lemma statement, proof by busycoq's
  `solve_cert` tactic, which expands to the same proof term) and again in the repository layout with
  `scripts/build.sh` before the commit (stage A: all 624 files, 44,422 lemmas; stage B: all 35,220 files, 175,381 lemmas; no failure, every log
  accepted by `scripts/check_log.py`; stage C: all 14,863 files, 173,004 lemmas; stage D: all 18,048 files, 79,459 lemmas). Stage-B lemmas are much slower, so their files hold at most 5 lemmas
  (`EST_T_STAGE` in `scripts/gen_ctl.py`); the stage-A packing is unchanged. Stage-C files hold at most 13 lemmas
  (`EST_T_STAGE`, fitted on the stage-C Coq check: 9.8 s per lemma on average with the printed limits), stage-D
  files at most 5 (27.8 s per lemma).

## 2c'. RRBA machines (busycoq's RRBA deciders)

- **Decider**: busycoq's `RRBA.v` (`decide_loop2`, by ccz181078), run as OCaml extracted from the very Coq function
  the lemmas evaluate (`tools/rrba/extract/RRBA72x.v`, `tools/rrba/build.sh`), in a cascade of four parameter sets
  (`tools/rrba/configs.tsv`: RL = loop1 with `min_b` (8, 16), RA, RB, RC4 = loop2 with `k` 5/6 and `maxT` up to 10^4)
  with a CPU-time limit per machine and configuration (`tools/rrba/run_shard.sh`).
- **Coq**: `rrba72_loop1_correct` / `rrba72_loop2_correct` of `coq/framework/RRBA72.v` (`Module RRBA72 := RRBA BB72.`
  plus a bridge to `Individual72`'s `halts`, see coq/framework/README.md), with the parameters of the deciding
  configuration as arguments; a wrong parameter can only make `Qed` fail.
- **Axioms**: the CTL allowlist (primitive integers and arrays and their specification axioms; `RRBA.v` keeps its
  hash tables in primitive arrays), checked by `scripts/check_log.py`.
- **Publication**: the `dec.certs` line of every machine whose lemma compiled in the run (`scripts/make_rrba_certs.py`)
  goes to `certs/rrba/`; the proof files are re-rendered from it by `scripts/gen_rrba.py` (manifest
  `certs/rrba/files.tsv`) and verified like the bouncer and CTL files (`scripts/build.sh`, `verify` workflow). The
  runner itself is rebuilt and regression-tested in CI (`rrba-tools` workflow, `tools/rrba/test/`).
- **Stage A** (`certs/rrba/aNNN`): only the first row `RL` of the cascade (`docs/rrba_stageA_configs.tsv`: loop1,
  `min_b` (8, 16), `n_skip` 1, `maxT` 1000, 30 s CPU per machine), `rrba72` built from commit `ed3c1a7` (extracted
  `rrba72.ml` sha256 `1fad464d...`, the value of `tools/rrba/test/rrba72.ml.sha256`; the binary was relinked statically
  for the compute hosts). Input: the 4,016 chunks of run C2 of `bouncer7` whose C2 run had finished (stride chunks
  `c<i mod 9000>` of the 11,491,770 machines left after the bouncer stages 1 and 2, the CTL stages A-D and the halters,
  see 2b), each minus the machines C2 decided (stage 3 of the bouncer proofs):
  5,094,485 machines, of which 770,762 (15.1%) were decided. Every DECIDED lemma compiled in the Coq check of the run
  (`run_shard.sh`, files of at most 100 lemmas, 8,970 files): no failure, every log accepted by `rbatch.py check`;
  2.0 s median Qed time per lemma (at most 12.7 s) and 2.27 s of coqc wall time per lemma on the compute hosts. The
  certificates were taken unchanged by `scripts/make_rrba_certs.py`; per machine, the result of exactly one run of its
  chunk is used.
- **Runner of stages B-D: `rrba-rs`.** A Rust port of `RRBA72.decide_loop2` (and of the driver `tools/rrba/main.ml`):
  same command line, input, output rows and CPU-limit semantics as `rrba72`, used unchanged in `run_shard.sh` in place
  of `bin/rrba72`. It transcribes `RRBA.v` and the extraction phase by phase (primitive 63-bit integers, `PArray`
  out-of-range semantics, saturating `N` subtraction, list orders); every hash lookup is confirmed by a full
  comparison, and arithmetic that would leave the exact range (`N` above 2^64, counts above 2^26, more than 2^29 bytes
  of rule storage) ends the attempt as `TIMEOUT`, never as an answer. The binary used (statically linked, x86-64,
  profile-guided build) has sha256 `18042119a1af88e69f045c14329dad5c354a844c0b6cb9d38b0e183c3c91e53f`; its source is
  in `tools/rrba-rs/`, whose `build.sh` rebuilds this binary byte for byte from the recorded PGO profile. It is not trusted: a wrong `NONHALT` would only produce a lemma that fails in Coq, a
  wrong rejection only a machine that stays open. Equivalence evidence against `rrba72` and the OCaml extraction it is
  built from:
  - every configuration on its reference set with the production CPU limits (`RL` on 3,000 machines of the stage-A
    input, `RA`, `RB`, `RC4` each on 2,000 machines of the cascade input): no attempt with a different verdict among
    those `rrba72` finished; `rrba-rs` also finished the 2 `RB` and 566 `RC4` attempts that `rrba72` left at the CPU
    limit (2 of them `NONHALT`);
  - the production cascade `RA` -> `RB` -> `RC4` on the same 2,000 machines: 5,391 attempts agree, none differs;
  - 50,749 further machines with recorded `RL` verdicts of stage A: all identical (7,603 `NONHALT`);
  - full internal dumps (every rule of phase A, loop lists, verdict and failing phase) identical to the OCaml
    extraction run without CPU limit on 15 machines x {`RL`, `RA`, `RB`} and on 40 `RC4` machines that `rrba72` had
    left at its limit (up to 1,338 s each in OCaml), and verdict and failing phase identical on 7,362 random
    (machine, configuration) pairs;
  - the regression test `tools/rrba/test/` (`RL` -> `RA` -> `RB` -> `RC4`) gives the expected rows byte for byte.

  It is about 50 to 480 times faster than `rrba72` on the same host (the cascade `RA` -> `RB` -> `RC4`: about 5 ms
  per machine instead of about 3 s), so
  it finishes attempts that `rrba72` abandons at the CPU limit; the decided set of a chunk is therefore a little
  larger than `rrba72`'s would have been, and every decided machine still has to pass Coq.
- **Stages B-D** (`certs/rrba/bNNN`, `cNNN`, `dNNN`; `rrba-rs`; `docs/rrba_stage<STAGE>_configs.tsv`):
  - stage B: `RA` (loop2, `min_b` (0, 16), `n_skip` 0, `k` 5, `maxT` 1000, 30 s CPU), `RB` (`k` 6, `maxT` 3000, 20 s)
    and `RC4` (`n_skip` 1, `k` 6, `maxT` 10^4, 4 s) on the 4,323,723 machines that stage A did not decide (its
    4,016 chunks): 235,465 DECIDED (24,830 `RA`, 51,952 `RB`,
    158,683 `RC4`);
  - stage C: `RL` (as in stage A) on 4,984 further chunks of run C2 whose C2 run had finished
    (6,320,873 machines after removing the 42,465 that C2 decided in them):
    975,701 DECIDED;
  - stage D: the cascade of stage B on the 5,345,172 machines that stage C did not decide:
    296,270 DECIDED (30,649 `RA`, 66,005 `RB`, 199,616
    `RC4`).

  Coq check: `run_shard.sh` (Coq stages only, `rbatch.py`, files of at most 10 lemmas, 1,800 s per coqc run, a
  failing file split down to single lemmas) on rented hosts, Coq 8.20.1, busycoq `d7ff927`, the library compiled on
  each host. 1,507,369 lemmas compiled there (235,464 / 975,701 / 296,204), every
  log accepted by `rbatch.py check` (one `Qed` per lemma, axioms within the allowlist); 11 more
  (`RC4`, 1 of stage B and 10 of stage D) hit the 1,800 s limit. They compiled on 2026-12-23 with one lemma per file and a
  longer limit (253 to 1,095 s of Qed time, 8 coqc in parallel) and passed the same check, so 1,507,380 are proven
  (235,465 / 975,701 / 296,214). 56 DECIDED
  machines that already had a plan-A `TC`/`CYCLER` certificate (2g) get no RRBA certificate. Coq time:
  3,805 core-hours of coqc wall time, median Qed time 2.5 s
  (22.9 s for `RC4`), at most 1787.9 s. A publication script built `certs/rrba/`
  with `scripts/make_rrba_certs.py` from the decide output of every chunk joined with its Coq result, after checking
  on the full run data: the input of every chunk follows the rule of `certs/rrba/stages.tsv` (stage B: the stage-A
  input of the chunk minus the stage-A machines; stage C: the C2 chunk, i.e. lines `i`, `i + 9000`, ... of the C2
  list, minus every machine C2 decided in it; stage D: the stage-C input minus the stage-C DECIDED machines; every
  chunk with leftovers of the earlier stage is present); every machine of stages B-D is in the C2 list, in no other
  stage, not decided by C2 and without any other certificate or halters row; and the certificates of every stage are
  exactly the machines whose lemma compiled.
- **Stage E** (`certs/rrba/eNNN`; `rrba-rs`, the same binary; `docs/rrba_stageE_configs.tsv`): the cascade
  `V2` -> `V8` -> `V4` -> `V3` -> `V6` -> `V5` (`maxT` 3,000 to 30,000, `k` up to 7, 60 s CPU per configuration) on the
  8,870,535 holdouts open on 2026-12-23: 168,005 DECIDED, 168,005 proven (28,653 `V2`, 3,589 `V4`, 3,880 `V3`, 124,822 `V6`, 7,061 `V5`).
  The lemmas were compiled on rented hosts (Coq 8.20.1, busycoq `d7ff927`, `rbatch.py`).
- **Faster certificates for stage E.** These lemmas are expensive because `maxT` is large: busycoq's loop search compares
  every rule with every earlier one, so its cost grows with the square of `maxT`. Two changes reduce it. `RRBAFast72.v`
  proves the same theorems for a faster search (coq/framework/README.md), and each certificate has a `maxT` close to the
  smallest one that still decides the machine. A smaller `maxT` can only make `Qed` fail. The lemma lines of the 165,516 machines proven on the rented hosts were compiled once more with `RRBAFast72.v` and the smaller `maxT` before publication: 10,952 files,
no failure, 1,310 core-hours of coqc wall time, at most 3.0 GB of RAM per coqc process. The other 2,489 machines (checked later on a local host) were compiled only with `RRBAFast72.v`.

## 2d. Halting sweep (simulation; the Coq proofs of these halters are in 2e)

`tools/haltsim.c` simulated each of the 11,982,511 machines of the stage-A input (all holdouts that are neither
proven by the bitpack or bouncer checker nor listed as halters) from the blank tape for at most 10^10 steps.

- **Simulator**: exact, unbounded tape (doubled and re-centred when the head comes near an end; a configurable
  memory limit gives `ERROR` instead of a silent stop). Default macro mode: a bit-packed tape whose aligned 8- and
  16-cell windows are crossed with one lookup in a per-machine table (state, entry side, contents) -> (contents,
  state, exit side, steps), filled lazily along the actual trajectory, and 64- to 256-cell windows crossed with
  content-keyed memoised crossings built from their two halves (the engine of `tools/bouncers/bpf.c` without the
  record logic). Halting inside a window, or a crossing that would pass the limit, falls back to single steps, so
  the step count of a halt is exact and never above the limit. Steps are counted as in bbchallenge (the halting
  transition counts). Early stops are only the two non-halting proofs `cycle` (a table fill shows that the head
  never leaves an 8-cell window: more steps than configurations) and `escape` (all blank tape ahead of the head and
  a cycle of states that reads 0 and keeps moving in the same direction).
- **Validation** before the sweep: macro and `--naive` mode agree on status and step count for 3,000 uniformly
  sampled input machines (10^8 steps) and 20,000 random 7-state machines (10^6 steps, also with a tiny initial
  tape to exercise the tape growth); macro mode reproduces the step counts of all 5,841 machines of
  `halters_ext.tsv` (limit 2e10).
- **Check of the result**: every `HALT` machine was run again in `--naive` mode (byte tape, one transition per loop
  iteration, no simulation code shared with the macro engine) and is listed in `halters/halters_sweep.tsv` only if
  it halts at exactly the same step. `scripts/make_halters_sweep.py` builds the table and checks that the sweep rows
  cover the input exactly, that every machine is in the input, that `tools/hcanon.c` gives the canonical form equal
  to the machine string, and that no machine is already in `halters.tsv` or `halters_ext.tsv` with a different
  step count. The numbers are in halters/README.md.

## 2e. Halting proofs (Coq)

Every machine of the four halter tables (`halters/halters.tsv`, `halters_ext.tsv`, `halters_sweep.tsv`,
`halters_gpulin34.tsv`) is also proven to halt in Coq.

- **Coq**: `bp_HALT_spec tm p : bp_HALT tm p = true -> halts tm c0` (`coq/framework/BPHalt.v`). `bp_HALT` runs the
  chunked macro-step simulator of `BP.v` (tables of (state, entry side, 10-cell chunk) -> exit, built once per
  machine with busycoq's `BoundedConfig.step`) from the blank tape for at most `p * 1024` macro steps, without
  integer counters, and then single-steps inside the chunk where the run stopped; it is `true` only if an undefined
  transition is reached there. The configuration is proven reachable from `c0` at every macro step, so `true`
  gives a reachable halted configuration.
- **Axioms**: none (`Closed under the global context`, checked for the theorem in CI and for every file by
  `scripts/check_log.py`).
- **Certificates**: `certs/halt/<table>.tsv`, `tm steps rounds` with `rounds = steps / 1024 + 2` (a hint); written by
  `scripts/gen_halt.py certs` from the halter tables, rendered into proof files by `scripts/gen_halt.py` (manifest
  `certs/halt/files.tsv`) and verified like the bouncer, CTL and RRBA files (`scripts/build.sh`, `verify` workflow).
- **Validation**: 20 halters of 1.8e8 to 1.72e10 steps from all three tables proven before use; negative controls
  (a too small `p`, a translated cycler) fail at `Qed`. Full compile of all 30,325 lemmas before
  publication: 30,325 checked, no failure, every one closed under the global context (2,921 files of about
  300 s, 392 core-hours of coqc wall time; the checker was `BPHalt.v` up to comments and the module name).
  The 21,151 lemmas of `halters_gpulin34.tsv` (2g) were compiled in the 9,783 files of the repository layout with
  `scripts/build.sh` before their commit: no failure.

## 2g. Second gpulin pass (plan A)

`gpulin` (unchanged, md5 as in `tools/README.md`) ran once more over the 11,491,770 machines of the run-C2 input, with
`MAXSTEPS = LINBUDGET = 2^34`, `SPANMAX = 2^20`, `K = 4096` (one pass, on rented RTX 4090 GPUs, 2026-12-11 to
2026-12-13).

- **CPU re-check of every claim** (before anything else used it): every `TC`/`CYCLER` row was re-simulated by
  `tools/certcheck.c` (`OK` for all 39,145) and recomputed by `tools/linref3.c`, which gave the same row; every
  `HALT` row was re-run by `tools/plainsim.c` (a plain step-by-step simulator, byte tape of 2^28 cells, no code shared
  with `gpulin`), which halts at exactly the claimed step for all 21,151.
- **Families**: machines already proven here by another family were left out (17,689 bouncers of run C2 and one RRBA
  machine of stage A, all `TC`), and so were 241 `TC` machines that stage 2 of the RRBA run proves (they will be
  published with that stage). The other 21,214 `TC`/`CYCLER` machines get certificates exactly as in 2a (`tcplan`
  budget, `scripts/make_certs.py --add`, shards `g000` ... `g021` of 1,000 machines in input order; `tcplan` confirmed
  every row, `T_min` for all 21,163 `TC`). Their proof files are rendered by `scripts/gen_bitpack.py` and checked like
  all bitpack files.
- **Halters**: all 21,151 halt after more than 10^10 steps (the sweep of 2d covered every machine of this input up to
  10^10 steps; one below would contradict it) and at most 2^34. `tools/hcanon.c` (a third simulator) confirms the
  canonical form. They are listed in `halters/halters_gpulin34.tsv` and proven in Coq as in 2e.

## 2h. Children of halters (outside the holdout list)

A halter that stops at an undefined transition `---` stands, in tree normal form, for all machines that fill it.
With one `---` the only child is the halting machine itself (`---` -> `1RZ`); with two or more, filling the halting
transition (2 writes x 2 moves x 7 states = 28 children, all states being used) leaves machines that can still halt at
another `---` or run forever. They are not in the 12,662,080-machine holdout list. Five sets of parents were enumerated (December 2026); a sixth set of children is a
list by Andrew Ducharme, described at the end of this section. Every decided child
is proven in Coq here:

| parents | children | run forever | halt | open | shards |
|---|---|---|---|---|---|
| 2,155 of the 223,072 halters of 2i | 74,004 | 57,449 | 11,208 | 5,347 | CTL `e000` ... `e015`, `f000`; accel `h900` ..., `n100` |
| 167 of `halters_gpulin34.tsv` | 5,348 | 3,822 | 825 | 701 | CTL `e016` ... `e019`, `f000`, `g000`; bitpack `k000`, `k001`; RRBA `f000`; accel `h900` ..., `h920`, `n920` |
| 228 of `halters_sweep.tsv` | 7,728 | 6,167 | 1,198 | 363 | CTL `h000` ... `h002`; bitpack `k001`; RRBA `f000`, `g000`; bouncers `c2_90`; accel `h900` ... |
| 173 of `halters.tsv` and `halters_ext.tsv` | 5,964 | 4,513 | 1,042 | 409 | CTL `j000`; accel `h930`, `h931`, `n930`, `n931` |
| 16 of the halters of ctpoyo (2j) | 672 | 543 | 90 | 39 | CTL `j001`; accel `h935`, `n935` |
| (list by Andrew Ducharme, see below) | 26,217 | 343 | 931 | 24,943 | bitpack `k002`; RRBA `j000`; bouncers `c2_91`; accel `h940`, `n940` |
| total | 119,933 | 72,837 | 15,294 | 31,802 | |

The table `halters/halters_children.tsv` has 1,406 halting children of the 167 and the 228 parents, all with at most 2^34 steps
(`bp_HALT_spec`), and `halters/halters_children2.tsv` 471 of the sixth set (1.00 * 10^10 to 2.10 * 10^11 steps, the same checker); the other
halting children (13,417) are in `certs/accel/`.

The first two sets were enumerated on 2026-12-21:

- the 2,155 of the 223,072 halters found beyond 10^10 steps by an accelerated block simulator (`tools/blocksim/`;
  proven to halt in `certs/accel/`, see 2i) that have more than one `---`: 60,340 children, plus 13,664
  grandchildren of the 488 children halters that still had two `---`;
- the 167 halters of `halters/halters_gpulin34.tsv` with two or three `---` (their halting transition and step count
  agree with that table): 4,676 children, plus 336 grandchildren of 12 children halters with two `---`.

The second generation left no known halter with more than one `---`; children that halted only in a later pass added 336
machines (see the end of this section). Each generation was
run through the 19 configurations of CTL stage A (`docs/ctl_stageE_configs.txt`) in chunks of 200 (first generation)
or 50 machines (second generation), numbered `c0000` ... `c0120`, `c0130` ... `c0157`, `c0160` ... `c0183` and
`c0190` ... `c0196` in this order; 59,453 children were decided and every lemma compiled (472 after raising `maxT`
and `maxS` tenfold). They are CTL stage E (`certs/ctl/eNNN`, provenance `e.tsv.gz`), built with
`scripts/make_ctl_certs.py --stage e --input <all children>`.

The block simulator also classified 107 children as translated cyclers. `tools/linref3.c` (`MAXSTEPS = LINBUDGET =
2^34`, `SPANMAX = 2^20`, `K = 4096`) finds 7 of them (all children of one `halters_gpulin34` halter, t0 about
1.43 * 10^10); `tools/certcheck.c` confirms all 7 and `tools/tcplan.c` gives `T_min` for each. They are the bitpack
shard `k000` (`make_certs.py --add`). For the other 100 it reports `UNKNOWN`: no period is detected within 2^34 steps,
which does not say when the period starts. The block simulator detects them between 3.7 * 10^10 and 2.7 * 10^13 steps
(median 6.4 * 10^11). All 100 are proven with the accelerated checker (2i), in the shard `n100` of `certs/accel/`.

**Later passes on the open children** (2026-12-24/25). After stage E and the block simulator, 1,024 children of the
`halters_gpulin34` halters and 6,769 children of the accelerated halters were open.

- CTL stage F: Andrew Ducharme ran the configurations of stages B, C, D and E on both lists. Those of stages B-D
  (`docs/ctl_stageF_configs.txt`) decided 82 of the first and 1,422 of the second list, those of stage E none. All
  1,504 lemmas compiled: 1,486 with the printed certificate, 17 with `maxT` and `maxS` raised tenfold. The remaining
  one failed there too and is proven with `RNGS_mod` `NG_n` 2, `bs_n` 1 (`coq_pass` `r`).
- RRBA stage F (`docs/rrba_stageF_configs.tsv`: `RL`, `RA`, `RB`, `RC4` and the six configurations of stage E) decided
  19 of the 1,024 machines (chunk `k0000`) and 0 of the 5,347 children of the accelerated halters that CTL stage F left (chunk
  `k0002`). Chunk `k0001` holds the 383 machines still open in a third enumeration, the children of the 228 halters of
  `halters/halters_sweep.tsv` with two or three `---`; 11 were decided. The earlier results of that enumeration are CTL stage H, RRBA stage G, the bouncer shard `c2_90`
  and the halters below. All 30 lemmas compiled.
- Second gpulin pass (`MAXSTEPS` = 2^34) on the 6,642 machines still open in the three enumerations: 268 halters, 5
  translated cyclers and 5 cyclers. `tools/plainsim.c` confirmed all halting steps (1.04 * 10^10 to 1.64 * 10^10), and
  `tools/certcheck.c` and `tools/linref3.c` the other 10, which are the bitpack shard `k001`. All 268 halters are children of
  `halters_gpulin34` halters.
- CTL stage G: 12 of the 268 halters have a second `---`. Of their 336 children, the configurations of stages A-D
  (`docs/ctl_stageG_configs.txt`, chunk `c0000`) decided 176, 69 halt within 2^34 steps and 91 are open. The children
  have one `---` each, so they have no children of their own.
- A deeper run of the block simulator on the open children of the 167 `halters_gpulin34` halters found 33 more halters (`h920`)
  and 11 cyclers (`n920`).

**The 228 halters of `halters_sweep.tsv`** with two or three `---` have 6,384 children and 1,344 grandchildren. CTL stage H
(`docs/ctl_stageH_configs.txt`) decided 6,134, `bouncer7` 5 (shard `c2_90`), RRBA stage G 8, RRBA stage F 11 and the second
gpulin pass 9. 1,069 halt within 10^10 steps and 129 later.

**The 173 halters of `halters.tsv` and `halters_ext.tsv`** with more than one `---` had been missed; Andrew Ducharme noticed it on
2026-12-28. They were enumerated together with 16 halters of ctpoyo (2j): 5,292 children and 1,344 grandchildren of the 48 halting
children that still had two `---`. No halter among the grandchildren has a second `---`. CTL stage J (`docs/ctl_stageJ_configs.txt`:
the configurations of stages A-D) decided 5,017: chunks `c0000` (stage A) and `c0001` (stages B-D) for the 173 halters, `c0010` and `c0011`
for the 16. The block simulator decided 1,132 halters and 39 machines that never halt, all proven with the accelerated checker. The ten RRBA
configurations of stage F and `bouncer7` (10^10 steps) decided none of the machines that were left.

**The list of 26,217 children by Andrew Ducharme** (`7x2_branch_holdouts_26217.txt`, Discord #bb7, 2026-12-31) has the machines that his own deciders
left open on branches outside the holdout list. The machines he had decided before are not counted here. None of the 26,217 is
a holdout or a child in the five sets above. Results (all lemmas compiled):

- RRBA stage J (the ten configurations of stage F, chunk `k0003`) decided 124.
- The block simulator (10^9 operations) on the other 26,093 found 926 halters (1.00 * 10^10 to 1.71 * 10^17 steps, the same step count on other block
  grids) and 49 machines that never halt; `bouncer7` (10^10 steps) decided 27, 4 of them among these 49. The 45 others are the shard `n940`.
- `gpulin` (`MAXSTEPS` = 2^34) on the 25,095 machines still open found 147 translated cyclers (shard `k002`) and 5 halters, all confirmed on CPUs.

Of the 931 halters, 471 are proven with `bp_HALT_spec` and 460 with the accelerated checker (`h940`). Each has a single `---`, so they have no
children of their own. 24,943 machines are open.

A child follows its parent up to the parent's halting step, but this does not rule out RRBA: `maxT` limits the number of
rules that are built, not the number of machine steps, and one rule can cover any number of steps.

## 2i. Machines decided by accelerated simulation (`certs/accel/`)

- **Search**: `tools/blocksim/` simulates a machine on a run-length encoded tape. Crossing a run of equal blocks costs one
  operation, however long the run is, so many machines can be followed far beyond 10^10 steps. On the open holdouts it
  found 223,072 halters (1.28 * 10^10 to 3.43 * 10^14 steps), 1,244 translated cyclers and 16 cyclers. Every halter was run
  again on other block grids (one of them step by step instead), with the same step count (tools/blocksim/README.md).
- **Coq**: `accel tm p K N` of `coq/framework/BlockSim72.v` is a simulator of the same kind, written in Coq, and
  `accel_halts` / `accel_nonhalts` state that its answers `Some true` / `Some false` are correct. A proof therefore costs
  as many operations as the search needed, not one per machine step: the halter with the most steps (3.43 * 10^14) takes about 23 s.
- **Axioms**: none (`Closed under the global context`, checked for the theorems in CI and for every file by
  `scripts/check_log.py`).
- **Certificates**: block size `p`, window limit `K` (100,000 for all holdouts but one, which needs 300,000; 100,000 to 400,000 in the shards `h9NN` and `n9NN`) and operation
  limit `N` (the operations the search counted, plus 16). All are hints. The step count of a halter is in the certificate
  for information; it is not part of the claim.
- **Validation**: all 224,432 lemmas (with the 100 children of 2h) compiled before publication, without a failure. Negative controls (a much too small `N`)
  fail at `Qed`.

## 2j. Results of others on the open holdouts

- **ctpoyo** (Discord, #bb7, 2026-12-26) searched 100,000 open holdouts for halters and published 1,211, with step counts. An
  independent simulation gave the same step counts for all of them. 1,205 are proven with the accelerated checker (`h950`, `h951`;
  1.74 * 10^10 to 6.41 * 10^15 steps, `K` = 200,000), 2 with `bp_HALT_spec` (`halters/halters_ctpoyo.tsv`) and 4 with dedicated proofs
  ([coq/special/README.md](../coq/special/README.md)).
- **dfgih and Claude Sonnet 5.6** (Discord, #bb7, 2026-12-27) decided 519 open holdouts as non-halting with n-gram CPS deciders. Their `ngram_length` and
  `history_length` are the arguments `NG_n` and `len1` of the constructor `NG` of `CTL.v`. The certificates are
  `NG 0 3000000 3000000 <ngram_length> <history_length> 0 0 true`: CTL stage I (`i000`; `docs/ctl_stageI_configs.txt` lists the
  settings used). All 519 lemmas compiled, about 0.4 s each.
- **calr3** (Discord, #bb7, and [GitHub](https://github.com/calr3/busy-beaver-research), 2027-01-02) found that `1RB1RA_1RC1LB_1LD0LF_1LG0LE_---1LF_1LD0RC_0RA0LC`
  halts, after about 10^957878 steps, and proved it in Lean 4. The Coq proof here is separate but follows the same rules
  ([coq/special/README.md](../coq/special/README.md)).

## 2f. Coverage of the holdout list

The families are disjoint (`scripts/check_sources.py`), and each later run took as input what the earlier ones left:

```
   12,662,080  holdouts
 -    233,138  TC / CYCLER (2a)
 -    434,581  bouncers of stages 1 and 2 (2b)
 -    472,266  CTL machines of stages A-D (2c)
 -     30,325  halters (2d; proven to halt in 2e)
 = 11,491,770  input of run C2
 -     76,412  bouncers of stage 3 (run C2, 2b)
 = 11,415,358  left after run C2
 -    770,762  RRBA machines of stage A (2c'; run on the C2 survivors of 4,016 of the 9,000 chunks)
 = 10,644,596
 -     21,214  TC / CYCLER of the second gpulin pass (2g)
 -     21,151  halters of the second gpulin pass (2g; proven to halt in 2e)
 = 10,602,231
 -  1,507,380  RRBA machines of stages B-D (2c'; on what stage A, resp. C2 and stage C, left in their chunks)
 =  9,094,851
 -    223,072  halters found by accelerated simulation (2i)
 -      1,260  translated cyclers and cyclers found by accelerated simulation (2i)
 -    168,005  RRBA machines of stage E (2c')
 =  8,702,514
 -      1,211  halters found by ctpoyo (2j)
 -        519  CTL machines of stage I (2j)
 -          1  halter found by calr3 (2j)
 =  8,700,783  open holdouts
```

## 3. Verification chain

1. **GPU** (`gpulin`): scan, produce `(t0, p, d, L, R)` for `TC` / `CYCLER`, and the step count for `HALT`.
2. **CPU, per batch, before anything else uses it**:
   - `certcheck` (independent code, written from the definition) re-simulates every `TC`/`CYCLER`
     certificate; a single `BAD` stops the run;
   - `hsim` (independent simulator) re-runs every `HALT` claim and must halt at exactly the same step;
   - the output must list the input machines in input order.
3. **Certificates**: `tcplan` computes the budget of every `TC` row; `scripts/make_certs.py` writes `certs/` for
   every `TC`/`CYCLER` machine of the final scan result (it checks that the rows are exactly the `TC`/`CYCLER`
   rows of the final result list and that `tcplan` confirms each certificate's `t0`, `p`, `d` and span).
3a. **Coq in this repository**: `scripts/gen_bitpack.py` renders `coq/proofs/` from `certs/` for the bitpack
   checker; `scripts/build.sh` (locally, before the commit) and the `verify` workflow compile every file and check
   every log with `scripts/check_log.py`.
3c. **CTL**: decider results of each stage -> `main.cpp to_coq` certificate terms -> Coq in the CTL run (pass 1 as
   printed, pass 2/3 with larger limits for the failures; in stage C, a corrected search for the remaining failures) -> `scripts/make_ctl_certs.py` writes `certs/ctl/` (only
   terms whose lemma compiled, only machines of that stage's input) -> `scripts/gen_ctl.py` renders the proof files,
   checked against the manifest -> `scripts/build.sh` and the `verify` workflow compile them as in 3a (CTL allowlist).
3b. **Bouncers**: `bouncer7` certificates -> Coq in the bouncer run (every certificate of the decided machines was
   compiled; the lemma texts were compared with the rendering of the certificates and the machine strings with the
   input lines byte for byte) -> `scripts/make_bouncer_certs.py` writes `certs/bouncers/` (only certificates whose
   lemma was accepted) -> `scripts/gen_bouncers.py` renders the proof files, checked against the manifest ->
   `scripts/build.sh` and the `verify` workflow compile them as in 3a (no assumption allowed).
3d. **Halting sweep**: `haltsim` macro mode -> `haltsim --naive` re-run of every `HALT` row ->
   `scripts/make_halters_sweep.py` (exact step match, input membership and coverage, canonical form) ->
   `halters/halters_sweep.tsv`.
3e. **Halting proofs**: halter tables -> `scripts/gen_halt.py certs` writes `certs/halt/` (exactly the machines of
   the tables, `check` enforces it) -> `scripts/gen_halt.py` renders the proof files, checked against the manifest ->
   `scripts/build.sh` and the `verify` workflow compile them as in 3a (no assumption allowed).
3f. **Accelerated simulation**: `tools/blocksim/` output -> `scripts/gen_accel.py certs` writes `certs/accel/` ->
   `scripts/gen_accel.py` renders the proof files, checked against the manifest -> `scripts/build.sh` and the `verify`
   workflow compile them as in 3a (no assumption allowed).
4. **Audit** (`scripts/check_sources.py`, and before the commit a comparison of the compiled lemmas with the
   final result list): every `TC`/`CYCLER` machine of the scan has exactly one lemma, every lemma is about a
   machine of the scan with the right kind, no source was altered.

Only the Coq parts of steps 3a, 3b, 3c and 3f (from the certificates on) matter for the non-halting claims of this repository; steps 1-3 explain where the machines and
the hints come from. The halting claims rely on steps 3e and 3f (Coq); steps 2 and 3d (simulation) give their step counts, which
are not part of the Coq claim. (Until December 2026 step 3 was a
`TC.v` run on the compute hosts, `tcplan` -> `tools/gen_coq.py` -> `coqc`, and only machines proven there were
exported; that run proved 105,985 machines before it was replaced.)

Validation of the earlier `TC.v` run on the first two batches: 3,678 machines (3,674 TC + 4 cyclers), all proven in 176 files, every
assumption block within the allowlist, `TM_to_str (TM_from_str s) = s` proven for all 3,678 strings.
Current and final numbers: see the Status section of the top-level README.

## 4. Review findings that were fixed

Decider (`gpulin` v4 vs. the first version used for a pilot run):

- The cycler slot stored only `KC` cells around the head and missed cyclers wider than `KC/2` (22 known
  cyclers of span ~12k were missed). Now a full-tape snapshot with an exact compare.
- All checks stopped at `2^K`, so translated cyclers whose record snapshot needed more steps to recur were lost.
  Added the grace window (`LINEND`).
- Input lines starting with `-` (e.g. `---1RB_...`) were silently dropped; a malformed line made `gpulin` abort
  and `linref3` reuse the previous machine's transitions. Now: fewer than 7 states are padded with halting
  transitions, malformed lines give `BADTM`, same rules in both programs.
- Driver: the chunk count accepted stray files, so a missing chunk could go unrecomputed (the order check still
  failed loudly). Now exactly chunks `0..N-1` are counted and verified.
- Independent review of the GPU code: mutation tests (13 seeded bugs, every unsound compare mutant caught by
  `certcheck`), `compute-sanitizer` memcheck/initcheck/racecheck/synccheck clean, GPU == CPU reference on 21
  stress configurations. With the hash filter removed the output is identical (the filter is lossless).

Checkers:

- `certcheck`: `p <= 0` is now rejected; transitions of missing state rows are treated as halting.
- When matching result tables by machine string, `join` mis-pairs keys containing `_`/`-` under the default
  locale; comparisons are done with `awk` instead.

Coq pipeline:

- `TC.v` counts each record event as an iteration, so the real step count after `T` iterations is
  `T - (#visited cells)`. The first budget rule `t0 + 3p + 64` failed for machines with a small period and a
  wide tape; the rule now includes `+ span`.
- The worker accepted a `.v` file that proved a different machine than its index row; it now requires the
  compiled source to be byte-identical to `gen_coq.render(index)`.
- A truncated `Print Assumptions` output was accepted; the worker now requires the exact expected set per
  lemma (this repository's `check_log.py` requires one block per `Print Assumptions` and every entry in the
  allowlist).
- Only `Finished transaction ... (successful)` counts as a finished lemma.
- `gen_coq.render` rejects strings that are not exactly 7 groups (a malformed string would silently parse into
  a different machine, see README).
- Infrastructure failures (no timing line from the process wrapper) re-queue the file instead of marking it
  failed; a file containing a forbidden token no longer crashes the worker.

Halters (independent check):

- Halting and the step counts were confirmed by re-simulation, and novelty by a normalized search
  (relabelings and mirrors) with positive controls.
- An earlier explanation of why a public GPU simulation did not report these halters (a per-machine wall-clock
  timeout) was not supported by the data and was withdrawn; the cause is unknown.
- Exact-string wiki searches in the `---` notation have no positive control and are not counted as evidence.
