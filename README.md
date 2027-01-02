# BB(7) holdouts: Coq proofs of non-halting and halting

[![ci](https://github.com/visvirial/busy-beaver-7/actions/workflows/ci.yml/badge.svg)](https://github.com/visvirial/busy-beaver-7/actions/workflows/ci.yml)
[![verify](https://github.com/visvirial/busy-beaver-7/actions/workflows/verify.yml/badge.svg)](https://github.com/visvirial/busy-beaver-7/actions/workflows/verify.yml)

This repository contains machine-checked proofs (Coq 8.20, on top of [busycoq](https://github.com/ccz181078/busycoq))
about 7-state, 2-symbol Turing machines from the BB(7) holdout list (12,662,080 machines):

| holdouts | count |
|---|---|
| proven to run forever | 3,685,537 |
| proven to halt | 275,760 |
| open | 8,700,783 |

It also covers 119,933 machines outside that list, children of halters with more than one undefined transition
(72,837 proven to run forever, 15,294 proven to halt, 31,802 open; see [docs/method.md](docs/method.md) 2h).

The proofs come from six families, each with its own checker: translated cyclers and cyclers (bitpack checker), bouncers,
CTL (closed tape languages), RRBA (rule-based loop search), halting machines, and machines decided by an accelerated
simulator on a run-length encoded tape. Five halters have a dedicated proof each. [What is proven](#what-is-proven) shows the lemma of each family.

The first set of machines was found by `gpulin`, a GPU decider for **cyclers** and **translated cyclers** (Lin recurrence). The GPU output is not trusted: each non-halting claim is proven from scratch
in Coq by the **bitpack checker** of this repository (`coq/framework/BP.v`, `BPTC.v`), whose soundness theorems are
proven in Coq against busycoq's Turing machine semantics (`TM.v`). The checker reuses busycoq's proven translated-cycler
decider `TC.v` internally and falls back to it.

A second set of machines is proven non-halting as **bouncers**: `bouncer7` (a 7-state port of meithecatte's bouncer
decider from busycoq's `beaver/`) found a certificate for 434,581 of the machines that the GPU scan left undecided
and, in a later run with larger limits (run C2), for 76,412 of the machines left after the CTL stages and
the halter searches,
and each certificate is checked in Coq by the **bouncer checker** of this repository (`coq/framework/BouncersVM.v`,
`BouncersVMT72.v`, `BouncersT72I.v`, and `BouncersPF.v` with a faster concrete prefix for the run-C2 certificates),
a `vm_compute`-friendly reimplementation of busycoq's bouncer verifier `Bouncers.v` whose soundness is proven from
`Bouncers.v`'s own lemmas, with no axioms at all.

## Status

**Translated cyclers and cyclers.** The repository covers **every** `TC` and `CYCLER` machine of the final scan result: one certificate row in `certs/`
and one lemma in `coq/proofs/` per machine. The certificates are built from the gpulin rows and the `tools/tcplan.c`
budgets by `scripts/make_certs.py`, the proof files are rendered from them by `scripts/gen_bitpack.py`, and every
proof file was compiled and its log checked with `scripts/build.sh` before it was committed (and again by the
`verify` workflow, see below).

A second `gpulin` pass (plan A) ran the 11,491,770 machines of the run-C2 input once more with `MAXSTEPS =
LINBUDGET = 2^34` (16 times the main scan) and `SPANMAX = 2^20`. Every claim was re-checked on CPUs (`TC`/`CYCLER`:
`tools/certcheck.c` and `tools/linref3.c`; `HALT`: `tools/plainsim.c`, exact step). It found 39,145 `TC`/`CYCLER`
machines, of which 17,690 were already proven here by another family (17,689 bouncers of run C2, 1 RRBA machine)
and 241 are proven by stage 2 of the RRBA run (to be published with that stage); the other 21,214 (21,163 `TC`,
51 `CYCLER`) are in the shards `g000` ... `g021` of `certs/` and `coq/proofs/`, with the same checker and
certificate format. Its 21,151 halters (10^10 to 2^34 steps) are in `halters/halters_gpulin34.tsv`.

**Children of halters.** In tree normal form, a holdout that halts by reaching an undefined transition `---` stands
for all machines that fill that transition, and a halter with more than one `---` has children that can halt later
or run forever. Two such sets of halters were enumerated in December 2026: the 167 halters of
`halters/halters_gpulin34.tsv` that have two or three `---`, and the 2,155 of the 223,072 halters found by an
accelerated (block) simulator beyond 10^10 steps ([tools/blocksim/](tools/blocksim/README.md); proven to halt here, see
below) that have more than one. Their children (28 per halter: the halting transition filled with every write, move and state; halters among
the children that still have two `---` were enumerated once more) are
**not** in the 12,662,080-machine holdout list, so they do not change the holdout counts below. The stage-A CTL
cascade decided 59,453 of the 79,016 children, and each of them is proven non-halting here (CTL stage E, shards
`e000` ... `e019` of `certs/ctl/`). 7 translated cyclers among them (t0 about 1.43 * 10^10) are proven by the bitpack
checker (shard `k000` of `certs/` and `coq/proofs/`). The block simulator found 100 more translated cyclers among the
children, for which `tools/linref3.c` does not detect a period within 2^34 steps; they are proven with the accelerated
checker (shard `n100` of `certs/accel/`). Larger CTL configurations decided 1,504 more children and further RRBA
configurations 30 (stages F of the CTL and RRBA runs, shards `f000` of `certs/ctl/` and `certs/rrba/`; 11 of
the 30 belong to a third enumeration, see docs/method.md 2h); all of them are proven here. A second pass of
`gpulin` with 2^34 steps over the children still open found 10 more translated cyclers and cyclers (bitpack shard `k001`)
and 268 more halters; 12 of these have a second `---`, and CTL configurations decided 176 of their 336 children (CTL stage G,
shard `g000` of `certs/ctl/`).

Three more sets of parents were enumerated: 228 halters of `halters/halters_sweep.tsv` (7,728 children), 173 halters of
`halters/halters.tsv` and `halters/halters_ext.tsv` that had been missed until Andrew Ducharme pointed them out (5,964
children), and 16 of the halters found by ctpoyo (672 children). The halters among all children are proven to halt here as
well. In these five enumerations together, 72,494 children are proven to run forever, 14,363 are proven to halt and
6,859 are open.

A sixth set is a list of 26,217 further children that Andrew Ducharme posted in Discord #bb7 on 2026-12-31, the machines his own
deciders had left open. 343 of them are proven to run forever here, 931 are proven to halt and 24,943 are open. The table in
docs/method.md 2h gives the numbers and the shards of every set.

Until December 2026 the proofs here were busycoq `TC.v` proofs (`decide_TC_spec`) exported from an earlier run on
the compute hosts, which had proven 105,985 of these machines when it was stopped. They were replaced by the
bitpack proofs of all machines; the old files remain in the git history up to commit `163e2d5`.

**Accelerated simulation.** The block simulator ([tools/blocksim/](tools/blocksim/README.md)) runs a machine on a run-length
encoded tape and covers up to 10^14 steps in millions of operations. Among the holdouts it found 223,072 machines that
halt after 1.28 * 10^10 to 3.43 * 10^14 steps and 1,260 that never halt (1,244 translated cyclers and 16 cyclers). Each has a
Coq proof with `coq/framework/BlockSim72.v`, a checker that works on the same kind of tape and uses no axiom
(certificates in `certs/accel/`).

**Results of others.** ctpoyo found 1,211 more halters among 100,000 open holdouts (1,205 of them halt after 1.74 * 10^10 to
6.41 * 10^15 steps) and allowed their use here. All of them are proven to halt: 1,205 with `BlockSim72.v` (shards `h950`, `h951` of
`certs/accel/`), 2 with `BPHalt.v` (table `halters/halters_ctpoyo.tsv`) and 4 with a dedicated proof each
([coq/special/](coq/special/README.md)); the last four halt after up to about 5.8 * 10^344 steps. dfgih and Claude Sonnet 5.6 found 519 open
holdouts that never halt, with n-gram CPS deciders; they are proven with `CTL.v` (CTL stage I, shard `i000` of `certs/ctl/`).
calr3 found that `1RB1RA_1RC1LB_1LD0LF_1LG0LE_---1LF_1LD0RC_0RA0LC` halts, after about 10^957878 steps, and proved it first, in Lean 4
([calr3/busy-beaver-research](https://github.com/calr3/busy-beaver-research)); it has a separate Coq proof here (`coq/special/H7271031.v`).

**Bouncers.** The 12,422,945 machines left undecided by the GPU scan were run through `bouncer7` (stage 1 of the
bouncer run: an exact prefilter that drops machines without any bouncer candidate, then the decider with a budget of
10^8 steps and 2^18 cells); 351,200 machines got a certificate,
and every one of them was proven in Coq. Stage 2 ran `bouncer7` again on the 2,419,091 machines that stage 1 left
undecided with at least 5,000 tape records and at most 200 bouncer candidates, with a budget of 10^9 steps and 2^20
cells and at most 100 candidates per machine; it decided 83,381 more machines, and every one of them was proven
in Coq with the same checker. Stage 3 (run C2) ran `bouncer7` once more, with a budget of 10^10 steps and 2^22
cells, records up to 8 GiB and at most 1000 candidates per machine, on the 11,491,770 machines left after stages 1
and 2, the CTL stages A-D and the halters; it decided 76,412 machines (0.66%), and every one of
them was proven in Coq with the chunked-prefix variant of the checker (`coq/framework/BouncersPF.v`). The
certificates of all three stages are in `certs/bouncers/` (gzip-compressed, 119 MB; stage 2 in the
files `<slice>_s2.certs.gz`, stage 3 in `c2_NN.certs.gz`, with 32 children of halters in `c2_90` and `c2_91`); the 35,194 proof files are not committed
but rendered from the certificates by `scripts/gen_bouncers.py`, and the manifest `certs/bouncers/files.tsv` fixes
the sha256 of every rendered file (see certs/README.md). No machine has more than one bouncer certificate, and no
bouncer machine has a TC/CYCLER certificate or is listed as a halter (`scripts/check_sources.py` checks this).

<!-- STATUS:BEGIN -->
Run state: every `TC` and `CYCLER` machine of the final scan result has a bitpack proof here (**finished**); every
machine decided by stage 1 or stage 2 of the bouncer run has a bouncer proof here (both stages **finished**); every
machine decided by stage A or stage B of the CTL run has a CTL proof here (both stages **finished**); every
machine decided by stage C or stage D of the CTL run has a CTL proof here (both stages **finished**); every machine
decided by run C2 (stage 3 of the bouncer proofs) has a bouncer proof here (**finished**); every machine decided by
stage A of the RRBA run (4,016 of the 9,000 input chunks) has an RRBA proof here; every machine decided by stages B,
C or D of the RRBA run (`RL` on 9,000 of the 9,000 input chunks, the cascade `RA` -> `RB` -> `RC4` on
the leftovers) has an RRBA proof here, unless plan A had already proven it (**finished** on all 9,000 chunks); of the
168,005 machines decided by stage E of the RRBA run (larger limits, all 8,870,535 holdouts then open), 168,005 have an RRBA
proof here, i.e. all of them; every halter, translated cycler and cycler that the
block simulator found among the holdouts has a proof here (`certs/accel/`; **finished**); every `TC`/`CYCLER` machine and every
halter of the second gpulin pass (plan A) that no other family covers has a proof here (**finished**); every machine
of the four halter tables in `halters/` has a halting proof here (`certs/halt/`; every halting lemma compiled before
publication: **finished**); every machine decided by stage E of the CTL run (the children of halters, outside the
holdout list) and every machine decided by the stages F and G of the CTL run and the stages F and J of the RRBA run has a proof here, the 157 machines of the shards `k001` and `k002` have a bitpack proof, and the 7 translated cyclers among those children that `tools/linref3.c` detects
within 2^34 steps have a bitpack proof (shard `k000`), the other 100 a proof with the accelerated checker (shard
`n100` of `certs/accel/`; **finished**); every child of a halter that is counted as decided, halting or not, has a proof
here (docs/method.md 2h), and so has every one of the 1,211 halters of ctpoyo, the 519 machines of dfgih and Claude Sonnet 5.6 and the halter of calr3.

| | count |
|---|---|
| holdouts scanned | 12,662,080 |
| translated cyclers proven (`TC`) | 232,846 |
| cyclers proven (`CYCLER`) | 292 |
| translated cyclers and cyclers proven from the second gpulin pass (plan A, 2^34 steps over the run-C2 input; shards `g000` ... `g021`) | 21,214 (`TC` 21,163, `CYCLER` 51) |
| bouncers proven (stage 1 of the bouncer run, `certs/bouncers/sNNNN.certs.gz`) | 351,200 |
| bouncers proven (stage 2 of the bouncer run, `certs/bouncers/sNNNN_s2.certs.gz`) | 83,381 |
| bouncers proven (stage 3 = run C2, `certs/bouncers/c2_NN.certs.gz`) | 76,412 |
| CTL machines proven (stage A of the CTL run, `certs/ctl/aNNN.certs.gz`) | 44,422 |
| CTL machines proven (stage B of the CTL run, `certs/ctl/bNNN.certs.gz`) | 175,381 |
| CTL machines proven (stage C of the CTL run, `certs/ctl/cNNN.certs.gz`) | 173,004 |
| CTL machines proven (stage D of the CTL run, `certs/ctl/dNNN.certs.gz`) | 79,459 |
| CTL machines proven (stage E of the CTL run: children of halters with more than one `---`, not in the holdout list; `certs/ctl/eNNN.certs.gz`) | 59,453 |
| CTL machines proven (stage F of the CTL run: configurations of stages B-D on the open children of halters, not in the holdout list; `certs/ctl/f000.certs.gz`) | 1,504 |
| CTL machines proven (stage G of the CTL run: children of 12 later halters, not in the holdout list; `certs/ctl/g000.certs.gz`) | 176 |
| CTL machines proven (stage H of the CTL run: children of 228 halters of `halters_sweep`, not in the holdout list; `certs/ctl/hNNN.certs.gz`) | 6,134 |
| CTL machines proven (stage I: n-gram CPS results of dfgih and Claude Sonnet 5.6 on open holdouts, `certs/ctl/i000.certs.gz`) | 519 |
| CTL machines proven (stage J of the CTL run: children of 189 more halters, not in the holdout list; `certs/ctl/jNNN.certs.gz`) | 5,017 |
| bouncers proven among the children of halters (not in the holdout list; `certs/bouncers/c2_90.certs.gz`, `c2_91.certs.gz`) | 32 |
| translated cyclers and cyclers proven among the children of halters by the second gpulin pass (not in the holdout list; shard `k001`) | 10 |
| translated cyclers proven among the 26,217 children listed by Andrew Ducharme (gpulin, 2^34 steps; not in the holdout list; shard `k002`) | 147 |
| translated cyclers proven among the children of halters (not in the holdout list; shard `k000`) | 7 |
| RRBA machines proven (stage A of the RRBA run, `certs/rrba/aNNN.certs.gz`) | 770,762 |
| RRBA machines proven (stage B: cascade `RA` -> `RB` -> `RC4` on the stage-A leftovers, `certs/rrba/bNNN.certs.gz`) | 235,465 |
| RRBA machines proven (stage C: `RL` on 4,984 further input chunks, `certs/rrba/cNNN.certs.gz`) | 975,701 |
| RRBA machines proven (stage D: cascade `RA` -> `RB` -> `RC4` on the stage-C leftovers, `certs/rrba/dNNN.certs.gz`) | 296,214 |
| RRBA machines proven (stage E: cascade `V2` -> `V8` -> `V4` -> `V3` -> `V6` -> `V5` on all open holdouts, `certs/rrba/eNNN.certs.gz`) | 168,005 |
| RRBA machines proven (stage F: ten configurations on the open children of halters, not in the holdout list; `certs/rrba/f000.certs.gz`) | 30 |
| RRBA machines proven (stage G: the cascade `RL` -> `RA` -> `RB` -> `RC4` on 427 open children of halters, not in the holdout list; `certs/rrba/g000.certs.gz`) | 8 |
| RRBA machines proven (stage J: the ten configurations of stage F on the 26,217 children listed by Andrew Ducharme, not in the holdout list; `certs/rrba/j000.certs.gz`) | 124 |
| translated cyclers and cyclers proven with the accelerated checker (`certs/accel/n000.certs.gz`, `n001.certs.gz`) | 1,260 (1,244 translated cyclers, 16 cyclers) |
| translated cyclers proven with the accelerated checker among the children of halters (not in the holdout list; `certs/accel/n100.certs.gz`) | 100 |
| translated cyclers and cyclers proven later with the accelerated checker among the children of halters (not in the holdout list; `certs/accel/n9NN.certs.gz`) | 95 |
| non-halting lemmas in total (bitpack, bouncer, CTL, RRBA and accelerated checker) | 3,758,374 (holdouts: 3,685,537; children of halters: 72,837) |
| proof files (bitpack checker, `coq/proofs/`) | 15,362 (main scan and rerun: 11,098, plan A: 4,244, children of halters: 20) |
| proof files (bouncer checker, rendered from `certs/bouncers/`) | 35,194 (stage 1: 13,279, stage 2: 10,602, stage 3: 11,310, children of halters: 3) |
| proof files (CTL checker, rendered from `certs/ctl/`) | 69,653 (stage A: 624, stage B: 35,220, stage C: 14,863, stage D: 18,048, stage E: 623, stage F: 137, stage G: 2, stage H: 71, stage I: 6, stage J: 59) |
| proof files (RRBA, rendered from `certs/rrba/`) | 77,696 (stage A: 7,943, stage B: 20,496, stage C: 10,096, stage D: 25,883, stage E: 13,210, stage F: 3, stage G: 1, stage J: 64) |
| proof files (accelerated checker, rendered from `certs/accel/`) | 6,138 |
| shards | 154 (`b000` ... `b126` of the main scan, `r000`, `r001` of the `OUT` rerun, `g000` ... `g021` of plan A, `k000` ... `k002` of the children of halters) + 1000 bouncer shards (`s0000` ... `s0999`) + 1,000 stage-2 bouncer shards (`s0000_s2` ... `s0999_s2`) + 92 stage-3 bouncer shards (`c2_00` ... `c2_91`) + 988 CTL shards (`a000` ... `a239` of stage A, `b000` ... `b239` of stage B, `c000` ... `c239` of stage C, `d000` ... `d239` of stage D, `e000` ... `e019` of stage E, `f000` of stage F, `g000` of stage G, `h000` ... `h002` of stage H, `i000` of stage I, `j000`, `j001` of stage J, in `certs/ctl/`; the stage-B CTL shards are unrelated to the main-scan shards `b000` ... `b126` in `certs/`) + 2,856 RRBA shards (`a000` ... `a538` of stage A, `b000` ... `b538` of stage B, `c000` ... `c899` of stage C, `d000` ... `d899` of stage D, `e000` ... `e354` of stage E, `f000` of stage F, `g000` of stage G, `j000` of stage J, in `certs/rrba/`; unrelated to the CTL and main-scan shards of the same names) + 251 accelerated-checker shards (`h000` ... `h223`, `h900` ... `h911`, `h920`, `h930`, `h931`, `h935`, `h940`, `h950`, `h951` halting, `n000`, `n001`, `n100`, `n920`, `n930`, `n931`, `n935`, `n940` non-halting, in `certs/accel/`) |
| machines in `certs/legacy.txt` (proven with `TC.v` instead) | 0 |
| open holdouts, i.e. proven neither to halt nor to run forever: 12,662,080 holdouts - 233,138 `TC`/`CYCLER` - 434,581 bouncers of stages 1 and 2 - 472,266 CTL machines of stages A-D - 30,325 halters (`halters/`, proven to halt in `certs/halt/`) = 11,491,770 (the input of run C2) - 76,412 bouncers of stage 3 (run C2) = 11,415,358 - 770,762 RRBA machines of stage A (run only on C2 survivors, in 4,016 of the 9,000 chunks) = 10,644,596 - 21,214 `TC`/`CYCLER` and 21,151 halters of plan A = 10,602,231 - 1,507,380 RRBA machines of stages B-D (run only on what stage A, resp. C2 and stage C, left in the same chunks) = 9,094,851 - 223,072 halters and 1,260 non-halting machines of the accelerated simulator - 168,005 RRBA machines of stage E = 8,702,514 - 1,211 halters found by ctpoyo - 519 CTL machines of stage I - 1 halter found by calr3 | 8,700,783 |
| halting holdouts listed in [halters/halters.tsv](halters/halters.tsv) (main scan) | 6,009 |
| long halters (2^30 < steps <= 2^34) found among 1,746,757 sampled `UNKNOWN` machines ([halters/halters_ext.tsv](halters/halters_ext.tsv)) | 5,841 (estimated about 43,400 in the whole list, from the uniform part of the sample) |
| halters found by simulating all 11,982,511 remaining holdouts for 10^10 steps ([halters/halters_sweep.tsv](halters/halters_sweep.tsv), every step count confirmed by a second, naive simulation) | 18,475 |
| halters (10^10 < steps <= 2^34) found by the second gpulin pass over the 11,491,770 machines of the run-C2 input ([halters/halters_gpulin34.tsv](halters/halters_gpulin34.tsv), every step count confirmed by `tools/plainsim.c` and `tools/hcanon.c`) | 21,151 |
| halters found by the accelerated simulator (1.28 * 10^10 to 3.43 * 10^14 steps) and proven to halt in Coq (`certs/accel/h000.certs.gz` ... `h223.certs.gz`, `accel_halts` of `coq/framework/BlockSim72.v`, no axiom); not in the halter tables | 223,072 |
| halters found by ctpoyo and proven to halt in Coq, no axiom (`certs/accel/h950.certs.gz`, `h951.certs.gz`: 1,205; [halters/halters_ctpoyo.tsv](halters/halters_ctpoyo.tsv): 2; [coq/special/](coq/special/README.md): 4) | 1,211 |
| halters found by calr3 and proven to halt in Coq, no axiom ([coq/special/H7271031.v](coq/special/H7271031.v)) | 1 |
| halters among the children of halters (not in the holdout list) and proven to halt in Coq, no axiom ([halters/halters_children.tsv](halters/halters_children.tsv): 1,406, [halters/halters_children2.tsv](halters/halters_children2.tsv): 471; `certs/accel/h900.certs.gz` ... `h940.certs.gz`: 13,417) | 15,294 |
| halters proven to halt in Coq (`certs/halt/`, `bp_HALT_spec` of `coq/framework/BPHalt.v`, no axiom): all machines of the four tables of halting holdouts | 51,476 (full compile: 51,476 of 51,476 lemmas checked) |
| proof files (halting checker, rendered from `certs/halt/`) | 16,295 (halters: 202, halters_ext: 2,008, halters_sweep: 3,640, halters_gpulin34: 9,783, halters_children: 338, halters_ctpoyo: 2, halters_children2: 322) |
| dedicated proof files (`coq/special/`, committed) | 5 |

Every bitpack and stage-1 bouncer proof file was compiled with Coq 8.20.1 and busycoq `d7ff927` by `scripts/build.sh`
before the commit (source check, `coqc`, `scripts/check_log.py`): no failure, only the allowed axioms (none for the
bouncer files). Every stage-2 proof file was rendered from these certificates and compiled with `scripts/build.sh`
before publication; all logs passed `scripts/check_log.py`. The machine set of the bitpack lemmas equals the
`TC`/`CYCLER` rows of the final scan result exactly, and the machine set of the bouncer lemmas of each stage equals
the Coq-proven set of that stage of the bouncer run exactly. Every stage-A and stage-B CTL proof file was rendered
from `certs/ctl/` and compiled with `scripts/build.sh` (busycoq `d7ff927` plus the vendored `CTL.v` of `4075252`)
before the commit: no failure, only the allowed CTL axioms (primitive integers and arrays and their specifications).
Every stage-C and stage-D lemma was compiled in the Coq check of the CTL run, and every stage-C and stage-D proof
file again with `scripts/build.sh` before the commit (see the build cost below). Every stage-3 lemma was compiled
in the Coq pass of run C2 (files of 4 lemmas, the same checker and lemma text) on the compute hosts; a spread of 8 stage-3 proof files was compiled again from the repository layout with `scripts/build.sh` before the commit (no failure). Every stage-A RRBA lemma was
compiled (Coq 8.20.1, busycoq `d7ff927`) in the Coq check of the RRBA run, in files of at most 100 lemmas, with the
lemma text that `scripts/gen_rrba.py` renders; the files of the repository layout (other packing) are verified by
the `verify` workflow, and a sample of them was compiled with `scripts/build.sh` before the commit. The certificates
of stages B-D are the DECIDED machines whose lemma compiled in the Coq check of the run (Coq 8.20.1, busycoq
`d7ff927`, `tools/rrba/run_shard.sh`, files of at most 10 lemmas, 1,800 s per coqc run), plus
the 11 `RC4` machines whose lemma hit that time limit: they compiled on 2026-12-23 with one lemma per file and a longer
limit (253 to 1,095 s each).

Every published stage-E RRBA lemma was first compiled in the Coq check of the run, one or a few lemmas per file, with
`RRBA72.v`. The certificates here use the faster `RRBAFast72.v` and a smaller `maxT` (see
[RRBA machines](#rrba-machines)). The lemma lines of the 165,516 machines proven on the rented hosts were compiled once more with `RRBAFast72.v` and the smaller `maxT` before publication: 10,952 files,
no failure, 1,310 core-hours of coqc wall time, at most 3.0 GB of RAM per coqc process. The other 2,489 machines (checked later on a local host) were compiled only with `RRBAFast72.v`.

Every lemma of `certs/accel/` was compiled with `BlockSim72.v` before publication, with the same hints but another packing
(223,072 halting and 1,360 non-halting, no failure; about 790 core-hours of coqc time on rented hosts). In the packing of
the repository, 7 of these 5,086 files (345 lemmas, with all of shard `n100`) were compiled as well. The 1,052 files of the
shards `h9NN` and `n9NN` (14,717 lemmas) were all compiled in the packing of the repository, without a failure.

The halt files of `halters_children` and `halters_ctpoyo` (340 files, 1,408 lemmas), the CTL files of stages I and J
(65 files, 5,536 lemmas) and the five dedicated proofs were also compiled before publication, without a failure. The
lemmas of CTL stage H, RRBA stage G and the shard `c2_90` were compiled in the Coq check of their runs, in another packing.

The 1,274 lemmas for the 26,217 children listed by Andrew Ducharme (bitpack shard `k002`, bouncer shard `c2_91`, RRBA stage J, table
`halters_children2`, accelerated shards `h940` and `n940`) were compiled on local hosts before publication, without a failure: about
150 core-hours of coqc wall time. The RRBA lemmas were compiled in another packing (the slowest one took 9.4 hours and 7.2 GB of RAM),
all others in the packing of the repository.

Plan A (shards `g000` ... `g021`, table `halters_gpulin34`): every one of the 4,244 bitpack proof files and the
9,783 halt proof files of the repository layout was compiled with `scripts/build.sh` (Coq 8.20.1, busycoq `d7ff927`,
`--no-source-check`; the source check was run separately) before the commit: 21,214 non-halting and 21,151 halting
lemmas, no failure, only the allowed axioms (none for the halt files).

Halt certificates and proof files: added 2026-12-12. Every halting lemma was compiled before publication (Coq
8.20.1, busycoq `d7ff927`, the lemma text that `scripts/gen_halt.py` renders, packed into 2,921 files of about
300 s instead of the 5,850 files of the repository layout): 30,325 of 30,325 lemmas, no failure, every one
closed under the global context.

Last update: 2027-01-02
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

### Bouncers

For every machine `M` in `certs/bouncers/`, the bouncer proof file rendered by `scripts/gen_bouncers.py` contains

```coq
Definition sp_<i> : list (N * N) := [(w, r); ...]%N.
Definition sh_<i> : list (N * N) := [(k, n); ...]%N.
Lemma nh_<i>: ~halts (TM_from_str "<M>") c0.
Proof. apply (verify_bouncer_t72i_correct _ (L|R) n0%N n1%N sp_<i> sh_<i>). vm_cast_no_check (eq_refl true). Time Qed.
```

with the same statement as above: `TM_from_str`, `halts` and `c0` are those of `Individual72` (busycoq's `TM.v`
definitions instantiated for 7 states; the bitpack files state the same `TM.v` definitions through the `TC72`
instance, a second application of the same module functor to `BB72`). `verify_bouncer_t72i_correct : verify_bouncer_t72 tm d n0 n1 split shifts = true -> ~halts tm c0`
is proven in `coq/framework/BouncersT72I.v` from busycoq's `Bouncers.v` (coq/framework/README.md); the certificate
values (`d`, `n0`, `n1`, `split`, `shifts`) are hints, a wrong one makes `Qed` fail. The two `Definition`s only name
the certificate's lists. Each file ends with `Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.`, which
covers every lemma of the file.

A shard whose certificate lines also carry the parameters `m k nl nr` of the chunked n0 prefix (written by
`bouncer7 --certs ... --pf`; every stage-3 shard `c2_NN` has them, no stage-1 or stage-2 shard) is rendered with the checker of
`coq/framework/BouncersPF.v` instead: the file imports `BouncersPF` in place of `BouncersT72I` and each proof line is

```coq
Proof. apply (verify_bouncer_pf72i_correct _ (L|R) m%N k%N nl%N nr%N n1%N sp_<i> sh_<i>). vm_cast_no_check (eq_refl true). Time Qed.
```

with the same statement. `verify_bouncer_pf72i_correct` is proven in `coq/framework/BouncersPF.v` for all values of
`m`, `k`, `nl`, `nr` (they only say how the concrete prefix is computed: `m` chunk macro steps, a conversion to a tape
with `nl`/`nr` cells left/right of the head, `k` single steps), so they are hints as well.

### CTL machines

For every machine `M` in `certs/ctl/`, the CTL proof file rendered by `scripts/gen_ctl.py` contains

```coq
Lemma nh_<i>: ~halts (TM_from_str "<M>") c0.
Proof. rewrite halts_halts'. apply (decide_nonhalt_spec _ (<decider> <n> ...)). vm_cast_no_check (eq_refl true). Time Qed.
```

`decide_nonhalt_spec : decide_nonhalt tm arg = true -> ~halts' tm c0` is busycoq's (`CTL.v`, by ccz181078): one
checker for a family of closed-tape-language deciders (FAR with CPS/LRU, RWL_mod or RNGS_mod languages, and CTL after a
middle-in-the-middle simulation), instantiated for 7 states by `coq/framework/CTL72.v`; lemmas with a FAR certificate
and `maxT >= 2*10^7` apply `decide_nonhalt_cps_spec` of `coq/framework/CTLIter72.v` instead (the same FAR closure with a
memory-bounded fuel iterator, same arguments and allowlist); `halts_halts'` (busycoq)
rewrites the statement into the form of the decider. The statement is the same as above: `halts`, `c0` and
`TM_from_str` are those of `Individual72`. `<decider> <n> ...` is a constructor of busycoq's `DeciderParameter` with
its parameters, as ccz181078's decider (`main.cpp to_coq`, github.com/ccz181078/TM) prints it (stage I: written from the
settings of another decider, see below); the
values are hints, a wrong one makes `Qed` fail. Each file ends with `Definition ALL := (nh_1, ..., nh_k).
Print Assumptions ALL.`

The stage-A machines were found by a cascade of 19 decider configurations applied to the
11,982,511 holdouts left by the GPU scan, the bouncer run and the halter searches;
44,422 machines were decided, and the lemma of every one of them was compiled: 42,150 with the certificate as the
decider printed it, 2,272 after raising its step limits `maxT` and `maxS` tenfold (the Coq checker re-runs the
decider and can need more steps than the C++ run that found the certificate). No machine needed more.

Stage B applied 3 further configurations with a larger step limit (`maxT` 10^6, `docs/ctl_stageB_configs.txt`) to
the 11,938,089 machines that stage A left undecided and decided 175,381 more (1.47%); every lemma was compiled, 149
of them (0.08%) after raising `maxT` and `maxS` tenfold. Stage-B shards are named `b000` ... `b239` like the stage-A
shards `a000` ... `a239`; they live in `certs/ctl/` and have nothing to do with the main-scan shards `b000` ...
`b126` of `certs/` and `coq/proofs/`.

Stage C applied 8 further FAR configurations with n-gram tape languages (`RS_mod`/`RNGS_mod`, `maxT` 10^6,
`docs/ctl_stageC_configs.txt`) to the 11,744,233 machines left after stage B (its undecided machines minus the
halters of `halters/halters_sweep.tsv`) and decided 173,004 more (1.47%); every lemma was compiled:
169,494 with the printed certificate, 3,234 after raising `maxT` and `maxS` tenfold, 154 after raising them
100-fold, and 122 with a certificate of other parameters (118 of them found by a corrected search after the printed
certificate failed in Coq at every limit, see `docs/method.md`). Stage-C shards are `c000` ... `c239`.

Stage D applied 8 further `RS_mod`/`RNGS_mod` configurations (`maxT` 10^6, `docs/ctl_stageD_configs.txt`) to the
11,571,229 machines left after stage C and decided 79,459 more (0.69%); every lemma was compiled: 76,635 with the
printed certificate, 2,812 after raising `maxT` and `maxS` tenfold and 12 after raising them 100-fold. Stage-D
shards are `d000` ... `d239`.

Stage E applied the 19 configurations of stage A (`docs/ctl_stageE_configs.txt`, identical to
`docs/ctl_stageA_configs.txt`) to the children of halters with more than one undefined transition (see Status;
these machines are not in the holdout list): 79,016 children in two enumerations of two generations each, run in
chunks of 200 (first generation) or 50 machines (second generation). It decided 59,453 of them (55,927 children of the
accelerated-simulator halters, 3,526 children of halters of `halters/halters_gpulin34.tsv`); every lemma was
compiled: 58,981 with the printed certificate and 472 after raising `maxT` and `maxS` tenfold. Stage-E shards are
`e000` ... `e019`; the chunk numbers of `certs/ctl/provenance/e.tsv.gz` are `c0000` ... `c0120` and `c0130` ...
`c0157` (first and second generation of the 223,072 accelerated halters), `c0160` ... `c0183` and `c0190` ... `c0196`
(first and second generation of the 167 `halters_gpulin34` halters).

Stage F applied the 19 configurations of stages B, C and D (`docs/ctl_stageF_configs.txt`) to the children that were open
after stage E and the block simulator. Andrew Ducharme ran the decider and found 1,504 machines (82 children of the
`halters_gpulin34` halters, 1,422 of the accelerated halters). All of them are proven here: 1,486 with the printed
certificate, 17 after raising `maxT` and `maxS` tenfold and 1 with another configuration.

Stage G applied all 38 configurations of stages A-D (`docs/ctl_stageG_configs.txt`) to the 336 children of 12 halters
that the second gpulin pass found among the children (docs/method.md 2h). It decided 176, all proven here.

Stage H applied the same 38 configurations (`docs/ctl_stageH_configs.txt`) to the 7,728 children of 228 halters of
`halters/halters_sweep.tsv` and decided 6,134: 6,014 with the configurations of stage A (chunk `c0000`), 84 with those of stage B
(`c0010`) and 36 with those of stages C and D (`c0020`; these 36 were found by Andrew Ducharme). All of them are proven here.

Stage I holds 519 holdouts that dfgih and Claude Sonnet 5.6 decided with n-gram CPS deciders (n-grams with a history of 2 or 3
symbols, `docs/ctl_stageI_configs.txt`). The certificates were written here from their settings, with the constructor `NG` of `CTL.v`
(its last argument is a bool); every lemma compiled with the first limits tried.

Stage J applied the 38 configurations to the children of 189 more halters (docs/method.md 2h). It decided 5,017: 4,478 of the
5,964 children of the 173 halters of `halters.tsv` and `halters_ext.tsv` (shard `j000`) and 539 of the 672 children of 16 halters of
ctpoyo (shard `j001`). All of them are proven here, 29 after raising `maxT` and `maxS` tenfold.

### RRBA machines

For every machine `M` in `certs/rrba/`, the RRBA proof file rendered by `scripts/gen_rrba.py` contains

```coq
Lemma nh_<i>: ~halts (TM_from_str "<M>") c0.
Proof. apply (rrba72_loop1_correct _ (8%nat, 16%nat) 1 0 1000%N). vm_cast_no_check (eq_refl true). Time Qed.
```

(the arguments are those of the certificate line; `rrba72_loop2_correct` for a configuration with `loop1` = 0).
`rrba72_loop1_correct` / `rrba72_loop2_correct` (`coq/framework/RRBA72.v`) restate busycoq's `decide_loop1_spec'` /
`decide_loop2_spec'` (`RRBA.v`, by ccz181078) for 7 states with `Individual72`'s `halts` and `c0`; they hold for all
arguments, so the values are hints. Each file ends with `Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.`

Stage A of the RRBA run applied the first configuration `RL` of the cascade (`docs/rrba_stageA_configs.tsv`) to the
5,094,485 machines of 4,016 of the 9,000 input chunks of run C2 of the bouncer decider (stage 3 of the bouncer
proofs: the 11,491,770 machines left after the bouncer stages 1 and 2, the CTL stages A-D and the halters, minus those
C2 decided in these chunks) and decided 770,762 (15.1%); the lemma of every
one of them was compiled in the run. Stage-A shards are `a000` ... `a538` in `certs/rrba/` (see certs/README.md).

Stages B, C and D used `rrba-rs`, a Rust port of the same function `RRBA72.decide_loop2` (a drop-in replacement of
the runner `rrba72`, about 50 to 480 times faster; on 55,749 machines it gave the same verdict as `rrba72` wherever
`rrba72` finished within its CPU limit, see docs/method.md; source and reproducible build in `tools/rrba-rs/`). The runner is not trusted: every published lemma was compiled in Coq.

- Stage B applied the rest of the cascade, `RA` -> `RB` -> `RC4` (`docs/rrba_stageB_configs.tsv`), to the
  4,323,723 machines that stage A left undecided in its 4,016 chunks and decided 235,465
  (24,830 `RA`, 51,952 `RB`, 158,683 `RC4`); all 235,465 lemmas
  compiled.
- Stage C applied `RL` (`docs/rrba_stageC_configs.tsv`, the configuration of stage A) to 4,984 further
  chunks of run C2 whose C2 run had finished (6,363,338 machines, minus the 42,465 that C2
  decided in them: 6,320,873 machines) and decided 975,701; 975,701 lemmas compiled.
- Stage D applied the cascade `RA` -> `RB` -> `RC4` (`docs/rrba_stageD_configs.tsv`) to the 5,345,172
  machines that stage C left undecided and decided 296,270 (30,649 `RA`,
  66,005 `RB`, 199,616 `RC4`); 296,214 lemmas compiled (the other 56 machines have a plan-A certificate).

- Stage E applied six further configurations with larger limits, `V2` -> `V8` -> `V4` -> `V3` -> `V6` -> `V5`
  (`docs/rrba_stageE_configs.tsv`), to the 8,870,535 holdouts that were open on 2026-12-23 (the 9,094,851 of the previous
  count minus the 223,072 halters and 1,244 translated cyclers of the accelerated simulator) and decided 168,005;
  168,005 of them are proven here (28,653 `V2`, 3,589 `V4`, 3,880 `V3`, 124,822 `V6`, 7,061 `V5`).

The stage-E certificates have a ninth field `fast`. Their lemmas use `rrba72_fast1_correct` / `rrba72_fast2_correct`
(`coq/framework/RRBAFast72.v`), the same statements with the same arguments for a decider that finds the loop faster, and
`maxT` is lowered to a value close to the smallest one that still decides the machine. Imports of such a file include
`RRBAFast72`.

Stage F applied the configurations of stages A, B and E (`docs/rrba_stageF_configs.tsv`) to the 6,754 machines that were then open
among the children of halters (docs/method.md 2h) and decided 30, all proven here with `fast` certificates.

Stage G is an earlier run of the four configurations of stages A and B on the 427 children of the 228 `halters_sweep` halters
that were then open. It decided 8, all proven here.

Stage J applied the ten configurations of stage F (`docs/rrba_stageJ_configs.tsv`) to the 26,217 children listed by Andrew Ducharme
(docs/method.md 2h) and decided 124 (121 `V6`, 2 `V5`, 1 `V2`), all proven here with `fast` certificates. The letters H and I are not used.

`RA` and `RB` use `rrba72_loop2_correct` with `min_b` (0, 16), `n_skip` 0, `k` 5 and 6 and `maxT` 1,000 and 3,000;
`RC4` with `n_skip` 1, `k` 6 and `maxT` 10^4. `certs/rrba/stages.tsv` states the input rule and the runner of every
stage; `scripts/gen_rrba.py check` checks the rules on the chunk tables.

### Halting machines

For every machine `M` of the halter tables in `halters/` (`halters.tsv`, `halters_ext.tsv`, `halters_sweep.tsv`,
`halters_gpulin34.tsv`; 51,476 machines; and `halters_children.tsv`, `halters_children2.tsv`, `halters_ctpoyo.tsv`; 1,879 machines), `certs/halt/<table>.tsv` has a row `tm steps rounds` and the halt proof file rendered by
`scripts/gen_halt.py` contains the **positive** claim

```coq
Lemma h_<i>: halts (TM_from_str "<M>") c0.
Proof. apply (bp_HALT_spec _ <rounds>%positive). vm_cast_no_check (eq_refl true). Time Qed.
```

`bp_HALT_spec tm p : bp_HALT tm p = true -> halts tm c0` is proven in `coq/framework/BPHalt.v`: `bp_HALT` runs the
chunked macro-step simulator of the bitpack checker (`BP.v`, without its integer counters) from the blank tape for at
most `p * 1024` macro steps, and is `true` only if the machine then reaches an undefined transition. `halts`, `c0` and
`TM_from_str` are the same as in the non-halting lemmas (imported as in the bitpack files). `rounds` is a hint
(`steps / 1024 + 2`, from the table's step count); a wrong value or a machine that does not halt makes `Qed` fail.
Each file ends with `Definition ALL := (h_1, ..., h_k). Print Assumptions ALL.`, which must print `Closed under the
global context`. `scripts/check_sources.py` requires the machines of `certs/halt/<table>.tsv` to be exactly those
of `halters/<table>.tsv`, with the same step counts. A halting lemma proves only that the machine halts; the step
count, `sigma` and the other columns of the tables are not part of the Coq claim.

### Machines decided by accelerated simulation

For every machine `M` in `certs/accel/`, the proof file rendered by `scripts/gen_accel.py` contains one of

```coq
Lemma h_<i>: halts (TM_from_str "<M>") c0.
Proof. apply (accel_halts _ <p> (Pos.to_nat <K>) <N>). vm_cast_no_check (eq_refl (Some true)). Time Qed.

Lemma nh_<i>: ~halts (TM_from_str "<M>") c0.
Proof. apply (accel_nonhalts _ <p> (Pos.to_nat <K>) <N>). vm_cast_no_check (eq_refl (Some false)). Time Qed.
```

`accel tm p K N` (`coq/framework/BlockSim72.v`) runs the machine on a run-length encoded tape with blocks of `p` cells for at
most `N` operations; one operation can cross a whole run of equal blocks, so it can stand for any number of machine steps.
The result is `Some true` if the machine halts and `Some false` if it is caught in a cycle or a translated cycle. `p`, `K`
and `N` are hints: a bad value can only make `Qed` fail, never prove a false claim. A file contains only one of the two claims and ends
with `Print Assumptions ALL`, which must print `Closed under the global context`. As for the other halters, the lemma says
that the machine halts, not when; the step counts in `certs/accel/` are simulation results.

### Dedicated proofs

Five halters, four found by ctpoyo and one by calr3, run far too long for either simulator. Each has a hand-written Coq proof in `coq/special/`, based on rules
for its own tape patterns ([coq/special/README.md](coq/special/README.md)). The claim itself is not taken from that file:
`scripts/gen_special.py` renders a claim file per machine from `certs/special/index.tsv`, with the statement
`halts (TM_from_str "<M>") c0` of the framework, and `scripts/check_log.py` accepts only this form and no axiom.

The proof of calr3's machine needs a long computation: whether a number of about 1.6 million bits, the 3,833,386th iterate of a simple
map, is 2 modulo 3. `H7271031.v` proves that the machine halts if a boolean computation in base 3 gives `true`; the claim file runs this
computation (column `proof` = `compute` in `index.tsv`). It takes about 50 minutes and 1.2 GB of RAM. The `ci` workflow therefore
leaves this claim to the `verify` workflow.

## Allowed axioms

Each lemma is followed by `Print Assumptions`. The only accepted assumptions are the primitive 63-bit integer
operations (used by `TC.v` for record times and hashes, and by the bitpack checker for counters and positions):

- `PrimInt63.*` (in practice `int`, `add`, `sub`, `mul`, `lsr`, `land`, `eqb`, `ltb`)
- `Uint63.eqb_refl`, `Uint63.eqb_correct`

These are the assumptions of the upstream busycoq TC proofs plus `PrimInt63.ltb` (the primitive comparison).

The CTL files (`certs/ctl/`) use busycoq's `CTL.v`, which keeps its hash tables in primitive arrays and reasons
about primitive integers through the axioms that specify them in Coq's standard library. Their allowlist is
therefore wider, but contains only primitive operations and their specifications:

- `PrimInt63.*`; `PArray.array`, `make`, `get`, `set`, `length` and `PArray.get_make`, `get_set_same`,
  `get_set_other`, `length_make`, `length_set`;
- `Uint63.eqb_refl`, `eqb_correct`, `ltb_spec`, `add_spec`, `mod_spec`, `of_to_Z`.

The RRBA files (busycoq's `RRBA.v` deciders, `coq/framework/RRBA72.v`, rendered by `tools/rrba/rbatch.py` during the
run and by `scripts/gen_rrba.py` from `certs/rrba/` for publication, with the same lemma lines) use the same primitive
arrays and integers and are checked against the same allowlist as the CTL files; CI also checks that `Print
Assumptions` of `rrba72_loop1_correct`, `rrba72_loop2_correct` and their fast versions of `RRBAFast72.v` lists only axioms of this allowlist
(`scripts/ci/check_assumptions.sh`).

No classical or extensionality axiom is used. (`CTL.v` at the pinned commit `d7ff927` also needed `inj_pair2`,
i.e. `Eqdep.Eq_rect_eq.eq_rect_eq`; the repository therefore uses `CTL.v` of the later upstream commit `4075252`,
which proves the same lemmas without it, see coq/framework/README.md.)
No other axiom (in particular no `Admitted`, no classical axioms) appears. The bouncer files, the halt files, the
accelerated-checker files and the dedicated proofs allow **no** assumption at all: their `Print Assumptions ALL` must print `Closed under the global context`. `scripts/build.sh` enforces this
on every block (`scripts/check_log.py`), for both bouncer checkers; CI also checks that `Print Assumptions` of
`verify_bouncer_t72i_correct`, `verify_bouncer_pf72i_correct`, `bp_HALT_spec` and the theorems of `BlockSim72.v` is closed
(`scripts/ci/check_assumptions.sh`).

## Layout

```
coq/framework/   BB72.v, Individual72.v, TC72.v: 7-state instantiation of busycoq;
                 Chunk.v, BP.v, BPTC.v: the bitpack checker; BPHalt.v: halting proofs on the same simulator;
                 BouncersVM.v, BouncersVM72.v, BouncersVMT72.v, BouncersT72I.v: the bouncer checker;
                 ChunkRun.v, BouncersPF.v: the bouncer checker with the chunked n0 prefix;
                 CTL.v (busycoq 4075252, unchanged), CTL72.v: busycoq's CTL deciders for 7 states;
                 CTLIter72.v: the same FAR deciders with a memory-bounded fuel iterator
                 RRBA72.v: busycoq's RRBA deciders (RRBA.v, unmodified submodule file) for 7 states, with
                 Individual72 statements; RRBAFast72.v: the same with a faster loop search;
                 BlockSim72.v: the accelerated checker on a run-length encoded tape (halting, cycling, translated
                 cycling); BlockBouncer72.v: the same for bouncers (no proof file uses it yet);
                 SubstHalt72.v: finite windows and word substitution rules for the dedicated proofs
                 (see coq/framework/README.md)
coq/proofs/      <shard>/<shard>_B<nnnn>.v, proof files rendered from certs/ (see coq/proofs/README.md)
coq/special/     dedicated proofs of single machines, one file each (see coq/special/README.md)
certs/           <shard>.tsv, one row per proven machine: gpulin certificate + Coq budget (see certs/README.md)
certs/bouncers/  <shard>.certs.gz (stage 1), <shard>_s2.certs.gz (stage 2) and c2_NN.certs.gz (stage 3 = run C2,
                 chunked-prefix checker), one bouncer certificate per proven machine; files.tsv, the manifest of the
                 bouncer proof files (rendered into _build/bouncers/<shard>/<shard>_X<nnnn>.v, not committed)
certs/ctl/       <shard>.certs.gz, one CTL certificate per proven machine (shard aNNN = stage A chunks
                 c(10*NNN) ... c(10*NNN+9), bNNN ... jNNN = the chunks of stages B to J likewise); files.tsv, the manifest of the CTL proof files (rendered into
                 _build/ctl/<shard>/<shard>_C<nnnn>.v, not committed); provenance/<stage>.tsv.gz, the decider
                 configuration, input chunk and Coq pass of every certificate
certs/rrba/      <shard>.certs.gz, one RRBA certificate per proven machine (shard aNNN = chunks
                 10*NNN ... 10*NNN+9 of stage A of the RRBA run, bNNN ... gNNN = stages B to G likewise, j000 = stage J);
                 files.tsv, the manifest of the RRBA proof files (rendered into _build/rrba/<shard>/<shard>_R<nnnn>.v,
                 not committed); chunks/<stage>.tsv, the input and decided/proven counts of every run chunk;
                 stages.tsv, the input rule and the runner of every stage; the cascade of a stage is
                 docs/rrba_stage<STAGE>_configs.tsv
certs/halt/      halters.tsv, halters_ext.tsv, halters_sweep.tsv, halters_gpulin34.tsv, halters_children.tsv,
                 halters_children2.tsv, halters_ctpoyo.tsv: one row (tm steps rounds) per machine of the halter table of the same name; files.tsv, the manifest of the halt proof files (rendered into
                 _build/halt/<table>/<table>_H<nnnn>.v, not committed)
certs/accel/     <shard>.certs.gz, one line per machine proven with the accelerated checker (hNNN: halts, nNNN: runs
                 forever); files.tsv, the manifest of the proof files (rendered into
                 _build/accel/<shard>/<shard>_A<nnnn>.v, not committed)
certs/special/   index.tsv, one row per dedicated proof (machine, claim, module, theorem, form of the proof, steps, source); files.tsv, the
                 manifest of the claim files (rendered into _build/special/, not committed)
halters/         halting holdouts: halters.tsv (main scan), halters_ext.tsv (2^34-step search on sampled machines),
                 halters_sweep.tsv (10^10-step simulation of all remaining holdouts), halters_gpulin34.tsv (the
                 2^34-step gpulin pass over the run-C2 input), halters_ctpoyo.tsv; halters_children.tsv and
                 halters_children2.tsv (halting children of halters, not holdouts), see halters/README.md
tools/           the decider, independent checkers and the generators that produced this repository;
                 tools/bouncers/: the bouncer decider bouncer7, its prefilter bpf and the scripts of the bouncer run
                 tools/rrba/: the RRBA runner rrba72 (Coq extraction of RRBA72.v) and the scripts of the RRBA run
                 tools/blocksim/: the accelerated block simulator (halting search beyond 10^10 steps)
                 tools/accelcoq/: hints for the accelerated checkers, and their tests
scripts/         make_certs.py (builds certs/ from the gpulin rows and the tcplan budgets), gen_bitpack.py (renders
                 coq/proofs/ from certs/), make_bouncer_certs.py (builds certs/bouncers/ from the bouncer run),
                 gen_bouncers.py (renders the bouncer proof files, manifest, locate), build.sh (compile + axiom
                 check), check_log.py, check_sources.py, make_halters_sweep.py (builds halters/halters_sweep.tsv from
                 the halting sweep and its naive re-run), make_ctl_certs.py / gen_ctl.py and make_rrba_certs.py /
                 gen_rrba.py (the same for certs/ctl/ and certs/rrba/), gen_halt.py (certs/halt/ from the halter
                 tables, renders the halt proof files, manifest, locate), gen_accel.py (the same for certs/accel/), gen_special.py
                 (claim files of the dedicated proofs), ci/ (helpers of the GitHub Actions workflows)
docs/method.md   decider specification, verification chain, review findings
dev/             working sources as used (experiments, run orchestration, ops scripts); unmaintained archive, see dev/README.md
LICENSE          MIT; LICENSES/busycoq-MIT.txt is busycoq's license (framework files are derived from it);
                 LICENSES/David-BB7-GPU-Deciders-MIT.txt covers two ports in dev/;
                 LICENSES/calr3-busy-beaver-research-MIT.txt is the license of the Lean proof whose rules
                 coq/special/H7271031.v follows
busycoq/         git submodule, ccz181078/busycoq pinned at d7ff927 (branch BB6)
```

## Checking the proofs

Requirements: Coq 8.20.x (the proofs were checked with 8.20.1; the native compiler is not needed),
GNU make, bash, python3. Each proof file needs about 0.7 GB of RAM while compiling (bouncer files up to 0.9 GB,
CTL files about 1.0 GB).

```sh
git clone --recursive <this repository>    # or: git submodule update --init
scripts/build.sh -j 4                      # everything (about 12,000 core-hours for 4,049,427 lemmas, see below)
scripts/build.sh --framework-only          # busycoq deps + framework only (< 1 minute)
scripts/build.sh coq/proofs/b000/b000_B0001.v   # selected files
scripts/build.sh _build/bouncers/s0000/s0000_X0001.v   # selected bouncer files (rendered first)
python3 scripts/gen_bitpack.py --check     # coq/proofs/ is exactly the rendering of certs/ (no Coq needed)
python3 scripts/check_sources.py           # the same, plus the bouncer manifest vs. the rendering of certs/bouncers/
scripts/build.sh _build/ctl/a000/a000_C0001.v       # selected CTL files (rendered first)
python3 scripts/gen_ctl.py locate <TM>      # file + lemma of a CTL machine
python3 scripts/gen_bouncers.py locate 1RB0RD_1LC0LE_1RA0LB_1RE0LG_0RG1RF_0RC---_0LB1RC   # file + lemma of a bouncer
scripts/build.sh _build/halt/halters/halters_H0001.v   # selected halt files (rendered first)
python3 scripts/gen_halt.py locate <TM>    # file + lemma of a halter
scripts/build.sh _build/accel/h000/h000_A0001.v       # selected accelerated-checker files (rendered first)
python3 scripts/gen_accel.py locate <TM>   # file + lemma of a machine of certs/accel/
scripts/build.sh _build/special/h/H72839.v             # selected dedicated proofs (claim file rendered first)
```

Cost: on the reference machine (one core of a desktop CPU, Coq 8.20.1) the proof files take about 2.0 s per lemma
on average including `Print Assumptions` (measured on the complete shards b008, b016 and b126: 4,743 lemmas in
206 files, 9,723 s, at most 0.72 GB of RAM per coqc process); `scripts/gen_bitpack.py` estimates every file
within a few percent (`0.29 s + T/1.15e8 + P/6.8e7` per lemma, `0.7 s` per file) and packs files of about 45 s.
The 11,098 files of the main scan are estimated at 148 core-hours on that machine (about 1.4 times more on
GitHub-hosted runners). The full local check before the commit took 205 core-hours on two hosts with 38 parallel
coqc processes (1.30 and 1.59 times the estimate per file under full load), 5.6 hours of wall time.
With busycoq's `decide_TC` the same lemmas took about 33 times longer.
The 4,244 files of plan A (`g000` ... `g021`) are estimated at 426 core-hours on the reference machine (their
translated cyclers have much longer periods and budgets); the check before the commit took 1,265 core-hours of coqc
wall time on four rented 64-vCPU hosts with one coqc per vCPU (median 944 s, at most 4,732 s per file).

The bouncer files are estimated at 211 core-hours on the reference machine (`scripts/gen_bouncers.py`:
`0.06 s + n0 * 1.25e-7 s + n1 * 2.8e-7 s` per lemma, 1 s per file, files of about 60 s; a sample of 12 files took
591 s against 623 s estimated). Rendering all of them writes about 2.2 GB to `_build/bouncers/`.
The full local check of the bouncer files before the commit (`scripts/build.sh` in the repository layout, every one
of the 13,279 files, 351,200 lemmas, no failure) took 403 core-hours on three hosts with 53 parallel coqc processes
(1.0, 1.85 and 2.4 times the estimate per file depending on the host's load), 8.1 hours of wall time; 3,607 of the
files were compiled inside the `coqorg/coq:8.20.1` image that the workflows use. Peak RSS was 0.90 GB per coqc
process.

The CTL files of stages A-D are estimated at 2,623 core-hours on the reference machine (stage A: 16, stage B: 1,256, stage C: 549,
stage D: 802; `scripts/gen_ctl.py`: 1.1 s per FAR lemma plus `maxT * 1e-6` s, or `maxT * 1.2e-5` s in stage B,
`maxT * 4e-6` s in stage C and `maxT * 1.3e-5` s in stage D, whose lemmas need much more work per step limit; 0.05 s per CTL lemma, 2.5 s per file; files of about
120 s and at most 100 lemmas).
Measured in the Coq check of the CTL run: stage A 1.96 s per lemma on average (at most 6.8 s), stage B 28.7 s (at
most 276 s, 450 s with raised limits), stage C 9.8 s (at most 264 s; 134 s on average with tenfold limits, 690 s
with 100-fold limits, at most 1,440 s), stage D 27.8 s (at most 215 s; 97 s on average with tenfold limits, 811 s
with 100-fold limits, at most 1,293 s). The full local check of the stage-B files before the commit (`scripts/build.sh` in the repository layout, every one
of the 35,220 files, 175,381 lemmas, no failure) took 1,271 core-hours on two 64-vCPU hosts with 62 parallel coqc
processes each (median 122 s, at most 555 s per file), 8.9 and 11.7 hours of wall time.
Stage C (14,863 files of at most 13 lemmas): the full local check (`scripts/build.sh` in the repository layout, every one
of the 14,863 files, 173,004 lemmas, no failure) took 285 core-hours of compile time on three local machines with 16,
16 and 8 parallel coqc processes (median 42 s, at most 1,290 s per file), 7.4 hours of wall time.
Stage D (18,048 files of at most 5 lemmas): the full check (`scripts/build.sh` in the repository layout, every one of
the 18,048 files, 79,459 lemmas, no failure) took 410 core-hours of compile time on two local machines with 16 parallel
coqc processes each and one 64-vCPU host with 60 (median 65 s, at most 2,277 s per file), 8.5 hours of wall time.

The RRBA files of stage A are estimated at 259 core-hours on the reference machine (`scripts/gen_rrba.py`: 1.2 s per
`RL` lemma plus 1 s per file; 7,943 files of at most 100 lemmas, about 120 s each). A sample of 5 files (365 lemmas)
took 373 s on one core of the reference machine (0.85 times the estimate), at most 0.7 GB of RAM per coqc process.
In the Coq check of the RRBA run (8,970 files of the run's packing, the same lemma lines) the lemmas took 485 core-hours
of coqc wall time on the compute hosts (2.27 s per lemma under full load; median Qed time 2.0 s, at most 12.7 s).

The RRBA files of stages B-D are estimated at 1,930 core-hours on the reference machine (stage B:
709, stage C: 328, stage D: 893; the same estimate:
0.5 s per `RA`, 10 s per `RB` and 12.6 s per `RC4` lemma; 56,472 files). In the Coq check of the run (files
of at most 10 lemmas on rented hosts) their lemmas took 3,805 core-hours of coqc wall time
(median Qed time 2.5 s, 22.9 s for `RC4`, at most 1787.9 s).

The halt files are estimated at 226 core-hours on the reference machine (`scripts/gen_halt.py`: `0.4 s + steps / 2e8`
per lemma, 1 s per file, files of about 120 s and at most 100 lemmas; halters_sweep 137, halters_ext 82, halters 7
core-hours); a proof file needs about 0.45 to 0.6 GB of RAM. All 30,325 lemmas were compiled locally
before publication (2,921 files of about 300 s, another packing): 392 core-hours of coqc wall time, at most 2.34 GB of
RAM per coqc process, no failure. The 9,783 files of `halters_gpulin34` are estimated at 408 core-hours more; all of
them were compiled in the repository layout before the commit (1,136 core-hours of coqc wall time on the same four
rented hosts, median 383 s, at most 2,032 s per file, no failure).

The RRBA files of stage E are estimated at 2,014 core-hours on the reference machine (`0.3 s + 4e-7 s * maxT^2` per lemma
with `loop1` = 1, `0.3 s + 7e-8 s * maxT^2` with `loop1` = 0, and the measured time for the 2,999 lemmas of
`certs/rrba/slow.tsv` that are far slower than this; 13,210 files, most of about 300 s, the longest 14 hours). The 64 files of stage J are estimated at 43 core-hours (52 more lemmas in `slow.tsv`);
the longest takes 9.4 hours and 7.2 GB of RAM.

The accelerated-checker files are estimated at 520 core-hours on the reference machine, 7.8 s per lemma on average
(6,138 files; the formula is in `scripts/gen_accel.py`). Four sampled files took 0.82 to 1.16 times their estimate.

The stage-2 files (`<slice>_s2/`) are estimated at 940 core-hours on the reference machine with the same
formula; their certificates are much longer (about 20 times the checking time per lemma), so they are packed into
files of about 300 s. Rendering them writes about 2.8 GB more. All 10,602 stage-2 files were compiled with
`scripts/build.sh` on 12 machines in about 8.7 hours of wall-clock time, with no failure; the actual cost was 1.5 to
2.2 times the estimate above on those machines.

The stage-3 files (`c2_NN/`, run C2) are estimated at 2,268 core-hours on the reference machine
(`scripts/gen_bouncers.py` with the chunked prefix: `0.16 s + n0 * 5e-9 s + n1 * 2.8e-7 s` per lemma, files of about
600 s); rendering them writes about 4.73 GB more. Measured in the Coq pass of run C2 (one coqc per core,
local and rented hosts): 225.6 s per lemma on average, at most 2,036 s, 4,836
core-hours in total.

`build.sh`:

1. checks that `busycoq/` is at the pinned commit `d7ff927b8c5d89e46ddaf947b25c2d404c56eccb`
   (override with `ALLOW_UNPINNED=1`, not acceptable for the claims);
2. copies the dependency closure of `TC.v`, `Individual.v`, `Bouncers.v` and `DHTM.v` from `busycoq/verify/` together
   with the twenty-one files of `coq/framework/` (including the vendored `CTL.v`, which must not be in that closure) into `_build/lib/` and compiles it under the logical prefix `BusyCoq` (it first
   regenerates `Chunk.v` with `tools/gen_chunk.py` and requires byte equality);
3. runs `scripts/check_sources.py`: `coq/proofs/` must be byte-identical to `scripts/gen_bitpack.py`'s rendering
   of `certs/` (no missing, extra or edited file), and, re-derived from the files themselves, the machines in
   `certs/` and the lemmas must match one to one (TC to `bp_TC2_spec`, CYCLER to `bp_CY2_spec`), no machine claimed
   twice; every bouncer file rendered from `certs/bouncers/` must have the sha256 and lemma count of the manifest
   `certs/bouncers/files.tsv`, the bouncer machines must be distinct, match the manifest's count and set hash, and be
   disjoint from the `TC`/`CYCLER` certificates and the halters tables; the same holds for the CTL, RRBA, halt,
   accelerated-checker and claim files, and no machine may have certificates of two families;
4. renders the files to be compiled that are not committed into `_build/<family>/` (`scripts/gen_<family>.py render`,
   which again refuses a text that differs from the manifest) and raises the stack limit (see coq/framework/README.md);
5. compiles every proof file with `coqc -Q _build/lib BusyCoq` and checks each log with
   `scripts/check_log.py`: every source line is one of the generated forms (claim, proof line, `Print Assumptions`,
   imports; for bouncer files the four-line lemma form of `gen_bouncers.py`), exit code 0, one successful `Time Qed`
   per lemma, one assumptions block per `Print Assumptions`, every assumption in the allowlist (none for bouncer,
   halt, accelerated-checker and claim files).

The result is `_build/summary.tsv` (file, OK/FAIL, seconds, message, peak memory of coqc in MB); the script exits non-zero on any failure.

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
  `TC72`, `Chunk`, `BP`, `BPTC`, `BouncersVM`, `BouncersVM72`, `BouncersVMT72`, `BouncersT72I`, `RRBAFast72`,
  `BlockSim72`, `BlockBouncer72`, ...), the test of the accelerated checkers (`tools/accelcoq/test/run_test.sh`), and a sample of 3
  bitpack lemmas and 2 bouncer lemmas drawn pseudo-randomly from the repository (seeded by the commit SHA,
  `scripts/ci/sample.py`, rendered from `certs/` and `certs/bouncers/`; also CTL, RRBA and halt lemmas from
  `certs/ctl/`, `certs/rrba/` and `certs/halt/`: two short RRBA lemmas and one `RB`/`RC4` lemma of 10 to 13 s, two
  short halters and one of up to about 30 s; two halting and two non-halting lemmas from `certs/accel/`) compiled and checked
  with `scripts/check_log.py`. It is a smoke test of the toolchain, not a proof check of the whole repository.
- **verify** ([.github/workflows/verify.yml](.github/workflows/verify.yml)), daily, after every successful `ci` run
  on `main`, and on demand: the incremental full verification. Every proof file whose verification key is not yet
  in the ledger is compiled with `scripts/build.sh` (4 files in parallel per job, up to 200 jobs of 2 to 5 hours
  each, planned from the estimated compile time of each file, computed from the `T`/`p` columns of `certs/` resp. the
  `est_ms` column of `certs/bouncers/files.tsv`; the bouncer files of a job are rendered in the job) and its log is checked with `scripts/check_log.py`
  (exit code 0, one successful `Time Qed` per lemma, only the allowed axioms). A file that fails is listed in the
  run summary, fails the run and is not recorded; a file that runs out of time is retried in the next run.

The **verification key** of a proof file is the sha256 over its `.v`, the six framework files of the bitpack checker
(for bouncer files: the sha256 of the rendered `.v` from the manifest and the six framework files they depend on,
`BB72`, `Individual72` and the four bouncer files; for CTL files: the rendered `.v` from the manifest and `BB72`,
`Individual72`, `CTL`, `CTL72`, plus `CTLIter72` for the files that use it; for halt files: the rendered `.v` from
`certs/halt/files.tsv` and `BB72`, `Individual72`, `TC72`, `Chunk`, `BP`, `BPHalt`; for accelerated-checker files: the
rendered `.v` from `certs/accel/files.tsv` and `BB72`, `Individual72`, `BlockSim72`; for dedicated proofs: the claim file, the
dedicated file and the framework files it uses), the pinned busycoq commit and the Coq version string (exact
definition in `scripts/ci/ledger.py`; the keys of the earlier `TC.v` proof files, format v1, also covered their
`.idx` files). Any change of any
of these gives a new key, so the file is verified again. The **ledger** is
[`verified/ledger.tsv` on the branch `ci-verified`](https://github.com/visvirial/busy-beaver-7/blob/ci-verified/verified/ledger.tsv), one row per
verified key (`key file lemmas seconds date run`, where `seconds` is the coqc wall time on one runner core and
`run` the Actions run ID with the logs); [`verified/summary.md`](https://github.com/visvirial/busy-beaver-7/blob/ci-verified/verified/summary.md)
shows verified vs. total files and lemmas, the failures of the last run and the peak memory of its coqc processes. The branch is written only by the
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

The last command prints the file's key, which can be looked up in the ledger. Bouncer files have the file id
`bouncers/<shard>/<file>` in the ledger; compile one with `scripts/build.sh -j 1 _build/bouncers/<shard>/<file>.v`.
Halt files likewise have the file id `halt/<table>/<file>` (`scripts/build.sh -j 1 _build/halt/<table>/<file>.v`), and
accelerated-checker files `accel/<shard>/<file>`; dedicated proofs `special/<h|n>/<module>`.

Expected cost of the first full verification of the halt files on GitHub-hosted runners: about 450 runner
core-hours (226 reference core-hours times the planner factor 2.0), planned as about 58 jobs of about 2 hours; with
10 jobs in parallel about 12 hours of wall time;
the ledger records every verified file, so later runs compile only files whose key changed.

Expected cost of the first full verification of the RRBA files of stages B-D on GitHub-hosted runners: about
3,860 runner core-hours (1,930 reference core-hours times the planner
factor 2.0), i.e. about 960 hours of 4-core jobs; a run plans at most 200 jobs of at most
5 hours, so this needs one run, and with 10 jobs in parallel about 96 hours of
wall time. The `ci` sample grows by one `RB`/`RC4` lemma (about 20 to 30 s on a runner).

Expected cost of the first full verification of the RRBA files of stage E and the accelerated-checker files on
GitHub-hosted runners: about 4,230 runner core-hours (2,014 + 458 reference core-hours times the factor 1.71 measured in
December 2026), i.e. about 1,057 hours of 4-core jobs and, with 10 jobs in parallel, about 106 hours of wall time.
47 RRBA files (one or two lemmas each; 44 of stage E, 3 of stage J) are too long for a job of the `verify` workflow (more than 5 hours at the planner factor
2.0): the planner lists them as deferred, and they have to be compiled elsewhere with `scripts/build.sh`. All of them were compiled on a local host.
The other files of the 1,274 children added on 2027-01-02 (789 files) need about 190 runner core-hours.

Expected cost of the first full verification of the bouncer files on GitHub-hosted runners: about 380 runner
core-hours (211 reference core-hours times the measured runner factor 1.81), planned as about 48 jobs of about
2 hours; with 10 jobs in parallel about 10 hours of wall time.

## Reproducing the search (optional)

See [tools/README.md](tools/README.md): `gpulin.cu` (CUDA) and `linref3.c` (CPU reference, same output bit
for bit), `certcheck.c`, `hsim.c`, `tcplan.c` (Coq budget planner), `gen_coq.py` (the `TC.v` proof file generator of
the compute hosts) and `gen_chunk.py`.

## Reproducing the bouncer certificates (optional)

The sources of the bouncer run are in [tools/bouncers/](tools/bouncers/README.md): `bouncer7` (Rust, the decider),
`bpf` (C, exact prefilter), `certsim` (C, independent certificate simulator), `bbatch.py` (Coq batches) and the
per-shard job `run_shard.sh`. Build (GCC; rustup with the nightly pinned in
`tools/bouncers/bouncer7/rust-toolchain.toml`) and test:

```sh
rustup toolchain install nightly-2026-11-26 --profile minimal
tools/bouncers/build.sh             # gcc -O3 -march=x86-64-v3 -pthread bpf.c; gcc -O2 certsim.c; cargo build --release --locked
tools/bouncers/test/run_test.sh     # 14 machines of shard s0000, both stages, against the rows of the run
```

With GCC 15.3.0 `bpf` and `certsim` are bit-identical to the binaries of the run (sha256 `0a7f9767...` and
`143faa6b...`); `bouncer7` (sha256 `c2ecaa87...` in the run, rustc 1.102.0-nightly 2026-11-25) embeds its build
path, so a rebuild elsewhere is checked by its output (the CI job `bouncer-tools` does this on every push). Then,
from the list of the 12,422,945 machines left undecided by the GPU scan:

```sh
scripts/build.sh --framework-only
tools/bouncers/make_shards.py residual.txt shards                                   # s0000 ... s0999
tools/bouncers/run_shard.sh s3 shards/s0000.txt results/s0000/s3                    # stage 1, every shard
tools/bouncers/run_shard.sh s4 results/s0000/s3/s4in.txt results/s0000/s4          # stage 2, every shard
scripts/make_bouncer_certs.py results --mode s3 && scripts/gen_bouncers.py manifest
# stage 3 (run C2), on the machines left after the CTL stages (c0000 ... c8999)
tools/bouncers/make_shards.py residual_after_D.txt.gz c2shards --nshard 9000 --prefix c
tools/bouncers/run_shard.sh s5 c2shards/c0000.txt c2results/c0000/s5               # every shard
scripts/make_bouncer_certs.py c2results --mode s5 && scripts/gen_bouncers.py manifest
```

Stage 1: `bpf --first` and `bouncer7` with `--time-limit 100000000 --space-limit 262144 --max-record-mb 512`, Coq
files of 30 lemmas. Stage 2 (stage-1 `UNDECIDED` machines with at least 5,000 records and at most 200 candidates):
`--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048`, `bouncer7 --max-candidates 100`, Coq files
of 10 lemmas. Stage 3 (run C2): `--time-limit 10000000000 --space-limit 4194304 --max-record-mb 8192`,
`bouncer7 --max-candidates 1000 --pf`, Coq files of 4 lemmas with the chunked-prefix checker (`BouncersPF`); its
certificates go to `certs/bouncers/c2_NN.certs.gz` (slices `cNN00` ... `cNN99`). Details, expected sha256 values and
the provenance of each file: tools/bouncers/README.md.

## Credits and license

The Coq development builds on busycoq (originally by @meithecatte, BB6 branch and `TC.v` maintained by
@ccz181078). The bitpack checker (`Chunk.v`, `BP.v`, `BPTC.v`) was written for this repository. The bouncer checker
(`BouncersVM.v`, `BouncersVM72.v`, `BouncersVMT72.v`, `BouncersT72I.v`) was written for this repository on top of
busycoq's `Bouncers.v` (by @meithecatte), whose certificate format it checks; the certificates were produced by a
7-state port of @meithecatte's bouncer decider (`beaver/src/decider/bouncers.rs` in busycoq).

Results contributed by others (bbchallenge Discord, #bb7), each proven in Coq here:

- Andrew Ducharme: 1,504 machines of CTL stage F and 36 of stage H, and the 173 halters whose children had been missed;
- ctpoyo: 1,211 halters with their step counts, and the rules behind the four dedicated proofs;
- dfgih and Claude Sonnet 5.6: the 519 machines of CTL stage I;
- calr3: the halter of `coq/special/H7271031.v`, its rules and the first proof, in Lean 4 (MIT License,
  [LICENSES/calr3-busy-beaver-research-MIT.txt](LICENSES/calr3-busy-beaver-research-MIT.txt)).

This repository is released under the MIT License, see [LICENSE](LICENSE).
`coq/framework/BB72.v` and `coq/framework/Individual72.v` are modified copies of busycoq's `verify/BB62.v` and
`verify/Individual62.v`, `TC72.v` instantiates busycoq's `TC.v`, and `BP.v` / `BPTC.v` build on busycoq's `TM.v`
and `TC.v` (the mirror lemmas follow `Flip.v`), and the four bouncer files build on busycoq's `Bouncers.v` and
`TM.v` (busycoq's `Bouncers.v` and its dependencies are used unmodified from the submodule); busycoq is
MIT-licensed, and its license
text is included verbatim in [LICENSES/busycoq-MIT.txt](LICENSES/busycoq-MIT.txt), which applies to those derived
parts and to `tools/bouncers/bouncer7/src/bouncers.rs` and `turing.rs` (ported from busycoq's `beaver`). busycoq itself is used as a git submodule and is not redistributed here.

The three files of the 7-state instance (`BB72.v`, `Individual72.v`, `TC72.v`) have been proposed for inclusion in
busycoq as [ccz181078/busycoq#126](https://github.com/ccz181078/busycoq/pull/126) (same content, without the license
header). If it is merged, they will be replaced by the upstream files and the busycoq submodule pin will be moved to
the merge commit. The bitpack and bouncer checkers are not part of that proposal and stay in this repository.
