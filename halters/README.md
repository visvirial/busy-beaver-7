# Halting holdouts

Machines of the BB(7) holdout list that halt: `halters.tsv`, 6,009 machines: every `HALT` row of the finished
main scan (all 127 batches, at most 2^30 steps) plus 20 halters from a random sample of the list simulated before
the scan (table generated on 2026-12-02).

These are **not** Coq-checked. The evidence is that independent simulators agree on the exact step count:
the decider (`gpulin`, cross-checked bit for bit by `linref3`) reports the step, and `tools/hcanon.c` (which also
computes the canonical form) re-simulates every machine; the column `step_check` is `ok` when they agree.
`tools/hsim.c` is a further independent simulator anyone can use to re-check a row. Halting holdouts do not change
BB(7) bounds by themselves; they remove machines from the holdout list.

## Long halters: `halters_ext.tsv` (2^30 < steps <= 2^34, sampled machines)

`halters_ext.tsv` lists 3,302 more halting holdouts, found by a separate search that ran the same decider (`gpulin`)
up to 2^34 = 1.72e10 steps on samples of the machines the main scan left `UNKNOWN`
(table generated on 2026-12-04). Same columns as `halters.tsv`; `source` is `ext:U`, `ext:N` or both (see below).

- Searched: 1,082,763 distinct machines of the 12,367,591 `UNKNOWN` machines of the main scan, in two parts.
  Result: 3,302 halt, 1,062,001 stay undecided at 2^34 steps, 17,460 exceed the tape span limit (`OUT`).
  - Part U (`ext:U`): 163,840 machines drawn uniformly at random. 574 of them halt (2,480 `OUT`).
  - Part N (`ext:N`): 921,600 machines that are **not** a uniform sample. Their shuffle used a degenerate random
    source, so they cluster in a few prefix ranges of the sorted list (for the first 81,536 of them, the chi-square
    of the 10-character prefix counts against the `UNKNOWN` list is about 1.0e6 on 185 degrees of freedom, against
    172 and 198 for the two halves of part U). 2,731 of them halt (2,677 machines are in both parts; 3 of them
    halt). These halters are valid, but part N is not used for the estimate below.
- Every halter was re-simulated by `tools/hcanon.c`: `step_check` is `ok` for all 3,302. None appears in the public
  halter lists or on the wiki (`known = no`), checked as for `halters.tsv` below.
- They halt at 1.07e9 to 1.72e10 steps, with sigma up to 478,605. By step range: (1.07e9, 2e9] 251,
  (2e9, 4e9] 224, (4e9, 8e9] 456, (8e9, 1.72e10] 2,371. In part U alone: 66, 60, 83, 365.
- Halter rate in part U: 0.350% (95% Wilson interval 0.323% to 0.380%). Extrapolated to all 12,367,591
  `UNKNOWN` machines, about **43,300 (39,900 to 47,000) machines of the holdout list halt between 2^30 and 2^34
  steps**. This is an estimate; only the 3,302 machines in the table were actually found.
- The counts grow with the step range, so many more halters probably remain beyond 2^34 steps.
- History: the version of 2026-12-02 listed the 831 halters of the first 245,376 machines (part U and the first
  81,536 machines of part N) and called that whole sample uniform, with an estimate of about 41,900
  (39,100 to 44,800); the correction to part U only was made on 2026-12-04. All 831 rows are unchanged in this
  table except `source`.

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
  machines is unknown: it found halters up to 1.88e11 steps, and the miss rate is flat at about 2-5% of the halters
  above 3e8 steps rather than rising with the step count, so a uniform per-machine timeout does not explain it.
  Statements about where the misses start rest on small counts.
