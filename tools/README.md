# Tools

Exact copies of the programs used for the search and the certification (no edits; the comments inside are
the original working notes), plus `gen_chunk.py`. None of them is trusted by the Coq claim, which depends only on
busycoq, `coq/framework/` and the proof files. The proof files themselves are rendered by `scripts/gen_bitpack.py`
and `scripts/gen_bouncers.py`. The bouncer decider (`bouncer7`, the source of `certs/bouncers/`), its prefilter and
the scripts of the bouncer run are in [bouncers/](bouncers/README.md); the Coq claim does not depend on them either.
The accelerated block simulator (halting search beyond 10^10 steps) is in [blocksim/](blocksim/README.md); its results
are not proofs (those are in `certs/accel/`), and unlike the files below it is a cleaned-up version of the program that was run.
Hints and proof files for the accelerated Coq checkers `BlockSim72.v` and `BlockBouncer72.v` are made by
[accelcoq/](accelcoq/README.md).

| file | role | build / usage |
|---|---|---|
| `gpulin.cu` | GPU decider (cyclers, translated cyclers, halters, `OUT` = span limit) over a batch of TMs | `nvcc -O3 -arch=sm_86 -o gpulin gpulin.cu`; `gpulin [-o OUTDIR] [-c CHUNK] [-E LINEND] [-M MEM_MB] TMFILE MAXSTEPS LINBUDGET SPANMAX K KC` |
| `linref3.c` | CPU reference of the same detector; output identical to `gpulin` bit for bit (regression) | `gcc -O2 -o linref3 linref3.c`; `linref3 MAXSTEPS LINBUDGET SPANMAX K KC [LINEND] < tms` |
| `certcheck.c` | independent checker of `(t0, p, d)` certificates by plain simulation (no shared code) | `gcc -O2 -o certcheck certcheck.c`; stdin `tm t0 p d`, prints `OK`/`BAD` + summary |
| `hsim.c` | independent plain simulator for halting claims | `gcc -O2 -o hsim hsim.c`; `hsim MAXSTEPS < tms` prints `tm HALT steps` or `tm RUN maxsteps` |
| `plainsim.c` | plain step-by-step simulator (byte tape of 2^28 cells, no code shared with the others); re-checked every `HALT` row of the second gpulin pass (`halters/halters_gpulin34.tsv`) | `gcc -O2 -o plainsim plainsim.c`; `plainsim TM MAXSTEPS` prints `tm status steps halt_at ones` |
| `hcanon.c` | third, independent simulator for the halters table: exact step count, sigma, span and the canonical (tree-normal) form | `gcc -O2 -o hcanon hcanon.c`; `hcanon MAXSTEPS [EARLY] < tms`, columns in the header comment |
| `haltsim.c` | exact halting simulator of the 10^10-step sweep (`halters/halters_sweep.tsv`): macro mode (window tables and memoised crossings, the engine of `tools/bouncers/bpf.c` without the record logic, unbounded tape) and `--naive` (plain byte tape, one transition per iteration) used to re-check every `HALT` row | `gcc -O3 -march=x86-64-v2 -o haltsim haltsim.c -lpthread` (the sweep used a static build); `haltsim [--limit N] [--naive] [--threads N] [--max-tape-mb M] [INPUT\|-] [OUTPUT]`, columns in the header comment |
| `tcplan.c` | chooses the smallest Coq budget `T` for `TC.v` by emulating `TC_state` / `check_TC` exactly | `gcc -O2 -o tcplan tcplan.c`; stdin `TM t0 p d L R`, stdout `TM t0 p d span T_m1 T_min n p status sim_s` |
| `gen_coq.py` | writes busycoq `TC.v` proof files + `.idx` from a plan (`kind TM T P n0`); used on the compute hosts. Its `render()` is still used by `scripts/gen_bitpack.py` for machines in `certs/legacy.txt` | `gen_coq.py PLAN OUTDIR PREFIX [--target-s 1800] [--max-per-file 500] [--long-s 900]` |
| `gen_chunk.py` | generates `coq/framework/Chunk.v` (`scripts/build.sh` checks byte equality) | `gen_chunk.py 10 coq/framework/Chunk.v` |
| `audit.py` | end-to-end audit of the internal result directories against the gpulin output | `audit.py M2ROWS DIR [DIR ...]`, see docstring |

Output columns of `gpulin` / `linref3` (tab-separated):
`tm status steps t0 p d q a b L R hash src` with `status` in `TC CYCLER HALT OUT UNKNOWN BADTM`.
`steps` is the detection step (for `HALT`: the number of steps including the halting transition).

Parameters of the BB(7) run: `MAXSTEPS = LINBUDGET = 2^30`, `K = 4096`, `SPANMAX = 2^19` for the main scan,
then the `OUT` rows again at `SPANMAX = 2^20` (see docs/method.md). Second pass (plan A) over the run-C2 input:
`MAXSTEPS = LINBUDGET = 2^34`, `K = 4096`, `SPANMAX = 2^20`.

Notes
- `gen_coq.py` always creates `OUTDIR/long/`, possibly empty.
- `certcheck` and `hsim` allocate 4 GiB of (lazily zeroed) memory each; `certcheck` handles heads within
  +-2^30 cells, `hsim` within +-2^31.
- md5: `gpulin.cu` 755907c0a54e288c06a8b714b1214f3d, `linref3.c` 8148a080af7ba5ea9eccd42cc0017311.
- sha256 of `haltsim.c`: 409eb6f586ec853e8a91adfa1bda8f8534a63a6405f8a281c81ec5b2e1605956 (the sweep and the naive
  re-run used the same static build of this file). Its header names the internal source of the engine; the
  published copy of that engine is `tools/bouncers/bpf.c`.
