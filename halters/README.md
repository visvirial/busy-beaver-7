# Halting holdouts

Machines of the BB(7) holdout list that halt. The table (`halters.tsv`) is **not included yet** (TBD after
the scan has finished); it will cover every `HALT` row of the scan.

These are **not** Coq-checked. The evidence is that two independent simulators agree on the exact step count:
the decider (`gpulin`, cross-checked by `linref3`) and `tools/hsim.c` (and a third simulator used to compute
the canonical form, TBD: publish it). Anyone can re-check a row with `hsim`. Halting holdouts do not change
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
| `source` | which part of the scan found it (batch label) |
| `canon` | tree-normal form: mirrored if `A0` moves left, states renamed in order of first use, halting transitions written `---` |
| `usedkey` | `canon` with never-executed transitions replaced by `...` |
| `claimed_steps` | step count reported by the decider |
| `step_check` | `ok` if the independent simulation gives exactly `claimed_steps` |
| `in_halter_lists` | public halter lists that contain the machine (exact or canonical match), `-` if none |
| `in_holdout_lists` | public holdout lists that contain it |
| `wiki` | bbchallenge wiki hits, `-` if none |
| `known` | `no` if it appears in none of the public halter lists, the wiki or the checked repositories |

TBD before publishing: name the compared public lists with their dates and sizes; decide whether to keep the
`source` column; the novelty check is "as far as public data shows" (Discord was not checked systematically).
