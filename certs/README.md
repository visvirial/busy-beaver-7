# Certificates

Filled while the verification run progresses (`scripts/export_results.sh`); a row is added only together with its
proof file, i.e. after every lemma of that file was accepted by Coq. Rows are sorted by file and lemma.

One file per shard, `certs/<shard>.tsv`, tab-separated, with a header line `tm kind t0 p d L R T n0 file lemma`:

| column | meaning |
|---|---|
| `tm` | the machine, standard text format (7 groups, `---` = undefined transition) |
| `kind` | `TC` (translated cycler, `d != 0`) or `CYCLER` (`d = 0`) |
| `t0` | gpulin certificate: a step count at which the recurring configuration is taken |
| `p` | period in steps (`p > 0`) |
| `d` | head shift per period (`0` for cyclers) |
| `L`, `R` | leftmost / rightmost visited cell at detection (head starts at 0); span = `R - L + 1` |
| `T` | Coq iteration budget used in the proof (`tools/tcplan.c` or the fallback `t0 + 3p + span + 1000` for TC; `t0 + p + span + 1000` for cyclers) |
| `n0` | cyclers: `p + 1`, the length of the `find_cycle` search after `T` iterations; `0` for TC |
| `file` | proof file, `<shard>/<file>` under `coq/proofs/` (without `.v`) |
| `lemma` | lemma name in that file (`nh_<i>`) |

Meaning of `(t0, p, d)` (checked independently by `tools/certcheck.c`): let `X` be the configuration after `t0`
steps from the blank tape and `Y` the configuration `p` steps later. Then `X` and `Y` have the same state,
the head of `Y` is `d` cells right of the head of `X`, and `tape_X[x] = tape_Y[x + d]` for every cell `x`
the machine can read during the next periods: `x >= lo` if `d > 0`, `x <= hi` if `d < 0`, `x` in `[lo, hi]`
if `d = 0`, where `[lo, hi]` is the head range during the `p` steps. This implies the machine repeats the
same `p`-step segment forever, shifted by `d` each time.

The certificate is not part of the Coq proof (the Coq decider rediscovers the period by itself); it documents
how the machine was found and lets anyone re-check the GPU result without Coq.

Not included on purpose: the internal columns of the gpulin output that only describe which detector slot
fired (`q a b hash src`), and the compute-host column of the internal result files.
