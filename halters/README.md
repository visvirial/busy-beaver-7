# Halting holdouts

Machines of the BB(7) holdout list that halt: `halters.tsv`, 547 machines (the `HALT` rows of the verified main-scan
batches `b000`..`b010` plus 20 halters from a random sample of the list, one machine in both; table generated on 2026-11-30).
The table will be regenerated from all `HALT` rows once the scan has finished.

These are **not** Coq-checked. The evidence is that independent simulators agree on the exact step count:
the decider (`gpulin`, cross-checked bit for bit by `linref3`) reports the step, and `tools/hcanon.c` (which also
computes the canonical form) re-simulates every machine; the column `step_check` is `ok` when they agree.
`tools/hsim.c` is a further independent simulator anyone can use to re-check a row. Halting holdouts do not change
BB(7) bounds by themselves; they remove machines from the holdout list.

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
