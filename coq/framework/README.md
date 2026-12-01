# 7-state framework

busycoq (pinned commit `d7ff927`, branch BB6) instantiates its generic development for 6-state machines
(`BB62.v`, `Individual62.v`) but has no 7-state instance. These three files add one with the smallest
possible change:

| file | derived from | change |
|---|---|---|
| `BB72.v` | `verify/BB62.v` | state `G` added: `Inductive state`, `q_eqb`, `q_hash G = hv7`, `all_qs` |
| `Individual72.v` | `verify/Individual62.v` | `G` added to the state notations, `Q_from_char`, `Q_to_str`, the 7th group in `TM_from_str` / `TM_to_str` |
| `TC72.v` | (new, 9 lines) | `Module TC72 := TC BB72.` instantiates the generic translated-cycler decider of `verify/TC.v` |

`diff` against the upstream files shows nothing else (checked with `sed 's/G//g'`-style comparison and by
review). Nothing in these files is an axiom or an admitted lemma; `decide_TC_spec` and all lemmas it uses
come from upstream `TC.v`, `TM.v` and their dependencies, which are used unmodified from the submodule.

Each file starts with a 3-line comment naming its busycoq origin and license (MIT, see `LICENSES/busycoq-MIT.txt`).
Apart from that comment, the files are byte-identical to the ones the proofs were compiled with on the compute
hosts: `tail -n +4 <file> | md5sum` gives `2da55aedc93aa6d495217c07135f504d` (BB72.v),
`e7eff3551fdd4dfa4acb60fb33aa8a6f` (Individual72.v) and `aac817b087eb31ed2a8eadc902116777` (TC72.v).

`scripts/build.sh` copies these files next to the upstream dependencies so that all of them live under the
logical prefix `BusyCoq` (the framework files use `From BusyCoq Require ...`).

During the review, `TM_to_str (TM_from_str s) = s` was proven by `vm_compute` for every machine of the
first two batches (3,678 machines), confirming that each lemma statement denotes exactly the intended machine.
TBD: add that round-trip check for all machines (tool not yet in this repository).

The three framework files have been proposed for inclusion in busycoq as
[ccz181078/busycoq#126](https://github.com/ccz181078/busycoq/pull/126) (same content, without the license header).
If it is merged, `coq/framework/` will be replaced by the upstream files and the busycoq submodule pin will be moved
to the merge commit; the proof files themselves will not change.
