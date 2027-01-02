# Halting holdouts

Machines of the BB(7) holdout list that halt: `halters.tsv`, 6,009 machines: every `HALT` row of the finished
main scan (all 127 batches, at most 2^30 steps) plus 20 halters from a random sample of the list simulated before
the scan (table generated on 2026-12-02).

**Not in these tables.** The 223,072 halters found by accelerated simulation (1.28 * 10^10 to 3.43 * 10^14 steps) are in
[certs/accel/](../certs/README.md#accelerated-checker-certificates-certsaccel) (shards `hNNN`), together with their step
counts. They are proven to halt with another checker, `coq/framework/BlockSim72.v`.

Nor are 1,209 of the 1,211 halters found by ctpoyo (shards `h950`, `h951` and [coq/special/](../coq/special/README.md)); the other two are in
`halters_ctpoyo.tsv` (`tm steps`). The halter found by calr3 is not in the tables either (`coq/special/H7271031.v`).

`halters_children.tsv` (`tm steps`, 1,406 machines) is different: its machines are **not holdouts** but children of halters (docs/method.md
2h) that halt within 2^34 steps. `halters_children2.tsv` (`tm steps`, 471 machines) has more of them, from the list of 26,217 children by Andrew
Ducharme; they halt after 1.00 * 10^10 to 2.10 * 10^11 steps. The other halting children are in `certs/accel/`.

**Coq proofs.** Every machine of the four tables (`halters.tsv`, `halters_ext.tsv`, `halters_sweep.tsv`,
`halters_gpulin34.tsv`; 51,476 machines) has a Coq proof that it halts: a lemma `halts (TM_from_str "<tm>") c0` proven with `bp_HALT_spec` of
`coq/framework/BPHalt.v` (no axiom at all), from the certificates in `certs/halt/` (see the top-level README and
certs/README.md). Full compile of all halting lemmas before publication: **finished** (30,325 of 30,325 lemmas of the
first three tables checked, no failure, in 2,921 files of another packing, the 5,850 files of their repository layout
are compiled by the `verify` workflow; the 21,151 lemmas of `halters_gpulin34.tsv` in the 9,783 files of the
repository layout, no failure).
The Coq claim is only that the machine halts; the step count and the other columns below come from the simulators,
and `scripts/check_sources.py` checks that `certs/halt/` lists exactly the machines of these tables with the same
step counts. The same holds for `halters_children.tsv`, `halters_children2.tsv` and `halters_ctpoyo.tsv`.

Before the Coq proofs, these tables were checked by simulation only. The evidence is that independent simulators
agree on the exact step count:
the decider (`gpulin`, cross-checked bit for bit by `linref3`) reports the step, and `tools/hcanon.c` (which also
computes the canonical form) re-simulates every machine; the column `step_check` is `ok` when they agree.
`tools/hsim.c` is a further independent simulator anyone can use to re-check a row. Halting holdouts do not change
BB(7) bounds by themselves; they remove machines from the holdout list.

## Long halters: `halters_ext.tsv` (2^30 < steps <= 2^34, sampled machines)

`halters_ext.tsv` lists 5,841 more halting holdouts, found by a separate search that ran the same decider (`gpulin`)
up to 2^34 = 1.72e10 steps on samples of the machines the main scan left `UNKNOWN`
(table generated on 2026-12-05). Same columns as `halters.tsv`; `source` is `ext:U`, `ext:U2`, `ext:N` or several (see below).

- Searched: 1,746,757 distinct machines of the 12,367,591 `UNKNOWN` machines of the main scan, in three parts.
  Result: 5,841 halt, 1,713,355 stay undecided at 2^34 steps (or are proven non-halting, see part U2),
  27,561 exceed the tape span limit (`OUT`).
  - Part U (`ext:U`): 163,840 machines drawn uniformly at random. 574 of them halt.
  - Part U2 (`ext:U2`, 2026-12-05): 655,360 machines drawn uniformly at random without replacement from the
    `UNKNOWN` machines not in part U (Python `random.Random('bb7-m2ext2-20261204').sample(sorted(UNKNOWN - U), 655360)`).
    Chi-square of the 10-character prefix counts: 198.7 on 187 degrees of freedom against `UNKNOWN - U`
    (p = 0.27), 197.7 on 187 for parts U and U2 together against `UNKNOWN` (p = 0.28).
    585,483 were run on the GPU; 52,482 were already in part N and keep their part-N result;
    17,395 are proven non-halting by stage 1 of the bouncer run (`certs/bouncers/`) and count as non-halting without simulation.
    2,301 of them halt (10,019 `OUT`); 2,129 of these halters are new (not in part N).
  - Part N (`ext:N`): 983,040 machines that are **not** a uniform sample (921,600 in the table of 2026-12-04; the
    last part of N finished on 2026-12-04 and added 61,440). Their shuffle used a degenerate random
    source, so they cluster in a few prefix ranges of the sorted list (chi-square of the prefix counts about 2.2e6 on
    187 degrees of freedom). 3,145 of them halt. These halters are valid, but part N is not used for the estimate below.
- Every halter was re-simulated by `tools/hcanon.c`: `step_check` is `ok` for 5,841 of 5,841.
  0 appear in the public halter lists or on the wiki (`known = yes`), checked as for `halters.tsv` below.
- They halt at 1.07e+09 to 1.72e+10 steps, with sigma up to 478,605. By step range (1.07e9, 2e9], (2e9, 4e9],
  (4e9, 8e9], (8e9, 1.72e10]: 557, 479, 896, 3,909. In parts U and U2 alone: 304, 258, 443, 1,870.
- Halter rate in parts U and U2 together (819,200 machines, a uniform sample of `UNKNOWN`): 0.351%
  (95% Wilson interval 0.338% to 0.364%). Extrapolated to all 12,367,591 `UNKNOWN` machines, about
  **43,400 (41,800 to 45,000) machines of the holdout list halt between 2^30 and 2^34 steps**.
  This is an estimate; only the 5,841 machines in the table were actually found.
  (Part U was drawn from the main-scan `UNKNOWN` set before 20,715 re-run machines were added to it; a stratified
  estimate that accounts for this gives 43,390 (41,860 to 44,920), well within the interval.)
- The counts grow with the step range, so many more halters probably remain beyond 2^34 steps.
- History: 2026-12-02: 831 halters, first 245,376 machines called uniform (wrong); 2026-12-04: 3,302 halters,
  estimate from part U only (about 43,300, 39,900 to 47,000); 2026-12-05: part U2 added, estimate from parts U and U2.
  Rows of the earlier tables are unchanged except `source`.

## All remaining holdouts to 10^10 steps: `halters_sweep.tsv`

`halters_sweep.tsv` lists 18,475 more halting holdouts, found by simulating **every** machine of the
holdout list that is neither proven non-halting here (bitpack and bouncer proofs) nor listed in `halters.tsv` or
`halters_ext.tsv` (11,982,511 machines, the input of stage A of the CTL run) for at most 10^10 steps
(table generated on 2026-12-06). Machines that halt later than 10^10 steps are not covered.

- Simulator: `tools/haltsim.c`, an exact simulator with an unbounded tape. Its default (macro) mode crosses aligned
  8- and 16-cell windows of a bit-packed tape with per-machine lookup tables and longer windows (64 to 256 cells)
  with memoised crossings built from their two halves; a machine that halts inside a window, or whose next crossing
  would pass the limit, is single-stepped, so the step count of a `HALT` row is exact. It stops a machine early
  only with one of two simple non-halting proofs: the head is trapped forever in an 8-cell window (`cycle`), or the
  head runs forever into blank tape in a cycle of states (`escape`). Tape limit 2 GiB (1.7e10 cells) per machine;
  a machine needing more is reported as `ERROR` and stays undecided.
- Validation before the sweep (no difference in any case): macro mode against `--naive` mode on 3,000 uniformly
  sampled input machines (10^8 steps) and 20,000 random 7-state machines (10^6 steps, 6,551 halting); all 5,841
  machines of `halters_ext.tsv` halt in macro mode at exactly the step count listed there (limit 2e10).
- Result for the 11,982,511 machines: 18,475 halt, 11,962,817 run to the limit,
  1,178 are proven non-halting by `escape` and 41 by `cycle`, 0 `ERROR`.
  About 5,260 core-hours on rented CPUs.
- Check: every `HALT` machine was simulated again with `haltsim --naive` (a plain byte tape and one transition per
  loop iteration; the same program, but no simulation code is shared with the macro engine; limit 1.2e10, tape
  4 GiB, about 179 core-hours). A machine is listed only if the naive run halts at exactly the same
  step (18,475 of 18,475; 0 excluded). `tools/hcanon.c` (a third simulator) confirms
  that every listed machine is in the canonical form `canon` (the form of the holdout list).
  `scripts/make_halters_sweep.py` builds the table from the sweep rows and the naive rows and does all these checks;
  it also checks that the sweep rows cover the input exactly and that every machine is in the input.
- 0 of them are in `halters.tsv` or `halters_ext.tsv` (none can be: the input excludes those tables).
  The search of public halter lists and the wiki described below was not repeated for this table.
- They halt at 298,702,281 to 9,999,752,064 steps. By step range [1, 2^30], (2^30, 2e9], (2e9, 4e9],
  (4e9, 8e9], (8e9, 1e10]: 62, 3,895, 3,675, 6,094, 4,749. The 62 machines that halt within 2^30 steps (the step limit of the
  main scan) visit more than 2^20 cells, so the main scan stopped them as `OUT`. Some of them leave millions of
  1s on the tape (8,388,736 for the machine that halts after 973,082,722 steps); `tools/hcanon.c` gives sigma and
  span for any row.
- Of the 11,982,511 input machines, 44,422 are proven non-halting by stage A of the CTL run (disjoint from this
  table; `scripts/check_sources.py` checks it) and 18,475 halt; 11,919,614 remain undecided.

### Format of `halters_sweep.tsv` (tab-separated, header line, sorted by `steps`)

| column | meaning |
|---|---|
| `tm` | the machine as it appears in the holdout list |
| `steps` | number of steps until the undefined transition is reached, counting that transition (bbchallenge convention), from the naive re-run |
| `canon` | tree-normal form, computed by `tools/hcanon.c` (equal to `tm` for every row) |
| `claimed_steps` | step count of the sweep (macro mode) |
| `step_check` | `ok`: the naive re-run halts at exactly `claimed_steps` (only such rows are listed) |
| `sigma` | number of 1s on the tape when the undefined transition is reached |
| `sigma_1RZ` | score if that transition is completed as `1RZ` (writes a 1): `sigma` + 1 if the symbol read is 0, else `sigma` |

`sigma` and `sigma_1RZ` were added on 2026-12-26 for this table and `halters_gpulin34.tsv`, computed with an accelerated
simulator (run-length encoded tape); its step count equals `steps` for all 39,626 machines. A plain step-by-step simulation gave the same steps and
`sigma` for 30 random machines and the four largest scores of each table. The largest is 174,807,640 (`sigma_1RZ`), for
`1RB0RF_1LC0LE_1RD1LB_1RA1RD_1LG0RD_1LC1RA_---0LB`, which halts after 9,818,060,423 steps. The columns `span`, `halt_tr` and
`usedkey` of the other tables are not given (`tools/hcanon.c MAXSTEPS < tms` prints them).

## Second gpulin pass to 2^34 steps: `halters_gpulin34.tsv`

`halters_gpulin34.tsv` lists 21,151 more halting holdouts, found by running the decider `gpulin` (the same program as
for `halters.tsv`) with `MAXSTEPS = LINBUDGET = 2^34` (`SPANMAX = 2^20`) over **every** machine of the run-C2 input
(11,491,770 machines: the holdouts left after the main scan, the bouncer stages 1 and 2, the CTL stages A-D and the
first three halter tables; see docs/method.md 2g). Table generated on 2026-12-17.

- Check: every `HALT` claim was simulated again with `tools/plainsim.c` (a plain step-by-step simulator with a byte
  tape, no code shared with `gpulin`), which halts at exactly the claimed step for all 21,151; `tools/hcanon.c` (a
  third simulator, run until every state has been entered) confirms that every machine is in the canonical form.
  A machine is listed only if all of this holds and it is in no other table and has no non-halting certificate.
- They halt at 10,000,196,543 to 17,179,789,881 steps (all above 10^10, the limit of `halters_sweep.tsv`, which
  covered every machine of this input; at most 2^34 = 17,179,869,184). By step range (1e10, 1.2e10], (1.2e10,
  1.4e10], (1.4e10, 1.6e10], (1.6e10, 2^34]: 5,388, 5,817, 6,488, 3,458.
- Same columns as `halters_sweep.tsv` (below), except that `steps` is the step count of the `plainsim` re-run and
  `claimed_steps` that of `gpulin`; `step_check` is `ok` for every row.

## Format of `halters.tsv` (tab-separated, header line)

| column | meaning |
|---|---|
| `tm` | the machine as it appears in the holdout list |
| `steps` | number of steps until the undefined transition is reached, counting that transition (bbchallenge convention) |
| `sigma` | number of 1s on the tape when the undefined transition is reached |
| `sigma_1RZ` | score if that transition is completed as `1RZ` (writes a 1) |
| `span` | number of visited cells |
| `halt_tr` | the undefined transition that was reached, e.g. `G0` |
| `source` | which part of the scan found it: `M2:<shard>` (batch label of the main scan) or `sample` (a random sample of the holdout list simulated before the main scan); several sources are joined with `,` |
| `canon` | tree-normal form: mirrored if `A0` moves left, states renamed in order of first use, halting transitions written `---` |
| `usedkey` | `canon` with never-executed transitions replaced by `...` |
| `claimed_steps` | step count reported by the decider |
| `step_check` | `ok` if the independent simulation gives exactly `claimed_steps` |
| `in_halter_lists` | public halter lists that contain the machine (exact or canonical match), `-` if none |
| `in_holdout_lists` | public holdout lists that contain it (names below) |
| `wiki` | bbchallenge wiki hits, `-` if none |
| `known` | `no` if it appears in none of the public halter lists and not on the wiki |

## Novelty check: what was compared (all fetched on 2026-11-30, without login)

`known = no` means "new as far as the public data below shows"; it is not a proof that nobody has seen the machine.

- bbchallenge BB(7) Google Drive folders (Phase 3 folder with its `gpu_enumeration` and
  `decider_maxT_100k_enumeration` subfolders, `undecided_06.06` folder, holdouts root folder).
  - Halter lists: `gpu_simmed_halters_873703` (= `halters_06.06.2026`, 873,703 machines),
    `gpu_simulated_TNF_complete_solved_halt_861325` (861,325), `solved_halting_37807` (37,807),
    `inductive_solved_halting_1599` (1,599), `gpu_halting_base_for_enumeration` (12,378),
    `inductive_decider_ready_for_enumeration` (301). Exact and canonical (tree-normal form) matching.
  - Children lists: `gpu_children_346584`, `gpu_children_holdouts_66136`, `novel_holdouts_6758`.
  - Holdout lists (column `in_holdout_lists`): `h17823260` = the 17,823,260 list of May 25, 2026,
    `u16949557` = `undecided_06.06.2026` (16,949,557), `h15743264` = the 15,743,264 list of Oct 18, 2026.
- wiki.bbchallenge.org (MediaWiki API): pages BB(7), Holdouts lists, the Nov/Oct 2026 TMBR pages and Champions,
  and a full-text phrase search for every machine.
- GitHub repositories (shallow clones; checked only for the first 107 machines, i.e. `sample`, `b000`, `b001`):
  sligocki/busy-beaver, jeff87654/busy-beaver, ccz181078/TM,
  David5768/David-BB7-GPU-Deciders, jhuang97/bb7x2, Iijil1/MITMWFAR.
- Positive controls: the BB(7) champion and a BB(6) machine are found by the wiki and repository searches.

## Caveats (independent check, 2026-11-30)

- Halting and novelty of the first 107 machines (`sample`, `b000`, `b001`) were re-checked independently: 35 machines were re-simulated with an exact match, and a
  normalized comparison (all 1,440 state relabelings and mirrors) against the halter and children lists found 0 hits,
  while 10 of 10 positive controls (random list entries with states permuted, mirrored and halts written as `1RZ`)
  were detected.
- The wiki full-text search only matches exact strings. A search in the `---` notation says nothing (control: the
  BB(6) champion gives 0 hits that way); only the searches in the `1RZ` notation are meaningful.
- Discord was not checked systematically.
- Why the public GPU direct simulation of the 17.8M list (June 2026, up to "1e12" steps) did not report these
  machines (analysis, not confirmed by its author; details in `dev/m2/gpumiss/README.txt`): a CPU port of the public
  `gpu_quick_sim.cu` kernel finds every tested halter at the correct step count, so the kernel logic is not the
  cause. Whether a machine was missed depends on its number of kernel loop iterations (wall time), not on its step
  count: no halter below about 1.8e8 iterations is missing, and above that the miss rate is roughly flat at 4-6%.
  This fits a first pass with a per-machine time limit followed by a second pass whose results were only partly
  merged. The counts behind these numbers are small.
