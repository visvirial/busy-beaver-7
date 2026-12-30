# Hints and proof files for the accelerated Coq checkers

`coq/framework/BlockSim72.v` and `coq/framework/BlockBouncer72.v` check halting, cycling, translated cycling and bouncing
on a run-length encoded tape, so a proof costs as many operations as the accelerated simulation instead of one per
machine step (see [coq/framework/README.md](../../coq/framework/README.md)). The programs here make their hints and proof
files. Nothing here is trusted: wrong hints make Coq reject the proof.

| file | role |
|---|---|
| `bounce_hints.cpp` | turns the certificates of `certs/bouncers/` (or new ones in that format) into hints for `BlockBouncer72.bounce` |
| `render.py` | writes the proof files, from those hints or from the output of `tools/blocksim/` |
| `test/run_test.sh` | regression tests, run by the `ci` workflow: hints of 12 machines, Coq proofs of 19 machines, 72 broken hints that Coq must reject |

```sh
g++ -O2 -o bounce_hints tools/accelcoq/bounce_hints.cpp               # GCC or Clang
zcat certs/bouncers/SHARD.certs.gz | ./bounce_hints > hints.txt       # one core; --log says why a block size failed
tools/accelcoq/render.py bounce hints.txt out.v                       # bouncers
tools/accelcoq/render.py sim results.tsv out.v                        # HALT, TC and CYC rows of tools/blocksim
scripts/build.sh -j 4 --framework-only && coqc -Q _build/lib BusyCoq out.v
```

## What to expect

On 410 machines drawn at random from the three stages of `certs/bouncers/`, `bounce_hints` found hints for 308, and Coq
accepted all 308. Their proofs took 544 s in total; the estimate for the checker used by `certs/bouncers/` is 13,146 s.
Weighted by that estimate, the share of the work covered is 94% in stage 1, 85% in stage 2 and 67% in stage 3. The other
machines mostly have walls whose pattern does not compress into runs of equal blocks (`CAP` in the log). No proof counted
in this repository uses `BlockBouncer72.v` so far. The proofs of `certs/accel/` use `BlockSim72.v`; their files are
rendered by `scripts/gen_accel.py`, not by `render.py`.
