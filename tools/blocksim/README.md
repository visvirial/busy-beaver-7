# Accelerated block simulator

`blocksim.cpp` searches for halters far beyond the 10^10 steps of the plain sweep. It produced the 223,072 halters
(1.28 \* 10^10 to 3.43 \* 10^14 steps) and the 1,244 translated cyclers of `certs/accel/`; the version here also found the 16 cyclers
there. **Its results are simulation results, not proofs.** The proofs of these machines are checked by Coq
(`coq/framework/BlockSim72.v`) and do not depend on this program. New `HALT`, `TC` and `CYC` rows can be turned into Coq
proofs with [tools/accelcoq/](../accelcoq/README.md).

## Build and run

```sh
g++ -O2 -march=native -o blocksim blocksim.cpp      # GCC or Clang, 64-bit target (uses __int128)
./blocksim 2e7 < machines.txt > results.tsv         # one machine per line; up to 2*10^7 chain operations each
./blocksim --verify < results.tsv > verified.tsv    # decide every HALT / TC / CYC row again on other block grids
test/run_test.sh ./blocksim                         # regression test, a few seconds
```

It is single-threaded; split the input for several cores, for example
`split -n l/800 -a 4 -d machines.txt part_; ls part_???? | xargs -P 8 -I{} sh -c './blocksim 2e7 < {} > {}.out'`.

## How it works

The tape is a run-length list of blocks of `p` cells (`p` = 1..12). The head enters a window of two blocks, the window is
simulated cell by cell until the head leaves it, and the outcome is memoized. If a window leaves the state, the
direction and the carried block unchanged, the whole run of equal blocks is crossed at once. One such lookup is a *chain
operation*; it can cover any number of steps, and steps are added up exactly in 128-bit integers.

For each machine every `p` is tried for `OPS1` = 2 \* 10^5 operations, the three that covered most steps for `OPS2` =
2 \* 10^6, and the best one for `OPS`. The search stops at the first run that decides the machine.

## Output

`tm verdict steps ops p halt_at period heavy` (tab-separated)

| verdict | meaning |
|---|---|
| `HALT` | halts after exactly `steps` steps, including the halting transition; `halt_at` = state and symbol read |
| `TC` | translated cycler: the same window situation repeats with only blank tape ahead |
| `CYC` | cycler: state, position and tape repeat inside one window, with period `period`; the head never leaves it |
| `RUN` | undecided after `OPS` chain operations; `steps` = steps simulated |
| `HEAVY` | undecided: more than 3 \* 10^9 cell-by-cell steps inside windows |

`heavy` = 1 if some block size was given up for that reason. For `TC` and `CYC`, `steps` is where the simulator stopped,
not the start of the period. Malformed lines give `BADTM`.

`--verify` starts the machine at cell `j` = 1..p-1 of a block, which changes every memoized window, until two runs agree;
if that is not enough it goes on with larger block sizes. It prints `jN:same` (shift) or `pN:same` (block size) per
agreeing run and ends with `agree=` and `differ=`. A run that disagrees is printed with its verdict and step
count; undecided runs do not count either way. This guards against errors that depend on the grid, but it is the
same code: for an independent check use `tools/plainsim.c`, which is practical up to about 10^12 steps.

## History

The run of 2026-12-20 used an earlier version of this program with a separate verification program. That version stopped
a window after 400,000 steps and reported it as a loop, which proves nothing; the 28,588 machines concerned were put back
on the holdout list and are not among the 1,244 translated cyclers. The version here found that 16 of them are cyclers
(proven in `certs/accel/`). Halters were not affected, because the cut-off never
reports `HALT`. The version here detects cycles inside a window exactly instead (Brent's algorithm).
