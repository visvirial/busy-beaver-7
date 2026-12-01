# Certificates

Built by `scripts/make_certs.py` from the gpulin result rows (`TC` and `CYCLER`) of every shard of the final scan
and the `tools/tcplan.c` budgets: one row per machine, all 233,138 `TC`/`CYCLER` machines of the scan. The proof
files in `coq/proofs/` are rendered from these rows by `scripts/gen_bitpack.py`, which also writes the `file` and
`lemma` columns. Rows are sorted by file and lemma. (Until December 2026 a row was added only after the machine's
`TC.v` lemma had been accepted on the compute hosts; see the git history up to commit `163e2d5`.)

One file per shard, `certs/<shard>.tsv`, tab-separated, with a header line `tm kind t0 p d L R T n0 file lemma`:

| column | meaning |
|---|---|
| `tm` | the machine, standard text format (7 groups, `---` = undefined transition) |
| `kind` | `TC` (translated cycler, `d != 0`) or `CYCLER` (`d = 0`) |
| `t0` | gpulin certificate: a step count at which the recurring configuration is taken |
| `p` | period in steps (`p > 0`) |
| `d` | head shift per period (`0` for cyclers) |
| `L`, `R` | leftmost / rightmost visited cell at detection (head starts at 0); span = `R - L + 1` |
| `T` | Coq iteration budget: the number of busycoq `TC_state` iterations before the period check (TC: `T_min` of `tools/tcplan.c`, or the fallback `T_m1 = t0 + 3p + span + 1000`; cyclers: `t0 + p + span + 1000`); the bitpack checker reaches exactly the same configuration |
| `n0` | cyclers: `p + 1`, the length of the `find_cycle` search after `T` iterations (used when `p <= 4096`); `0` for TC |
| `file` | proof file, `<shard>/<file>` under `coq/proofs/` (without `.v`), written by `scripts/gen_bitpack.py` |
| `lemma` | lemma name in that file (`nh_<i>`), written by `scripts/gen_bitpack.py` |

In the proof, a TC row becomes `bp_TC2_spec _ T p |d| (R if d > 0, L if d < 0)` and a cycler row
`bp_CY2_spec _ T p n0` (see coq/framework/README.md). All values are hints: a wrong one makes `Qed` fail. For
`p > 4096` the bitpack checker finds the translation itself and does not use `d`; `d` matters only for the fallback
to busycoq's `check_TC`.

Optional `certs/legacy.txt` (one machine string per line): machines to be proven with busycoq's `TC.v`
(`decide_TC_spec`, files `<shard>_T<nnnn>.v`) instead of the bitpack checker. It does not exist as long as the
bitpack checker accepts every row.

Meaning of `(t0, p, d)` (checked independently by `tools/certcheck.c`): let `X` be the configuration after `t0`
steps from the blank tape and `Y` the configuration `p` steps later. Then `X` and `Y` have the same state,
the head of `Y` is `d` cells right of the head of `X`, and `tape_X[x] = tape_Y[x + d]` for every cell `x`
the machine can read during the next periods: `x >= lo` if `d > 0`, `x <= hi` if `d < 0`, `x` in `[lo, hi]`
if `d = 0`, where `[lo, hi]` is the head range during the `p` steps. This implies the machine repeats the
same `p`-step segment forever, shifted by `d` each time.

The Coq proof does not trust the certificate: `p`, `d` and `T` are only hints for the checker, and every
non-halting claim follows from the checker's soundness theorem. The certificate documents how the machine was found
and lets anyone re-check the GPU result without Coq.

Not included on purpose: the internal columns of the gpulin output that only describe which detector slot
fired (`q a b hash src`), and the compute-host column of the internal result files.
