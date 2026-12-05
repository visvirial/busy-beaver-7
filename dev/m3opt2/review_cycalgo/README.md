# m3opt2/review_cycalgo: adversarial review of the cycalgo memo patch

Subject: `../cycalgo/cycalgo.patch` (sha256 ec1251b6...), applied with `patch -p4` to a copy of `../base/b7cur`
(= pubrepo a742cf7c `tools/bouncers/bouncer7`, checked byte-identical) -> `b7rv/` (host_a). `b7rv/src` is identical to
`../cycalgo/b7ca/src`. Built by `../base/tools/build.sh` -> `bin/bouncer7.rv` (host_a, sha256 2a6d84a8...; differs from
`bouncer7.ca4` only by build paths, outputs identical on cyc3).

All compute ran on host_a, 1 thread, nice 19, memory-capped scopes (production S4 still RUNNING the whole time).

## Code review (diff read in full)
- Shift-rule memo: key = (state, dir, repeater, visited wall cells, + wall length when the run left through the far
  end). Checked against `shift_range`/`slice_config`/`Configuration::step`: the in-slice run reads only those cells;
  halt (Ok(false)) and far exit (pos = len / usize::MAX, counted in rightmost/leftmost) are covered; budget-hit runs are
  never stored; hit-path budget test `steps_taken + S > cycle_limit` is exactly when `take_step` would fail; failures
  are Err either way and `steps_taken` after Err is never observed. `apply_shift` is the upstream tape update with the
  same slices (`out_lo` = 0 for L, `tail_pos - seg_len` for R). ShiftRule {tail_len, steps} identical.
- Plain-run memo: run stops only at lo-1 / hi+1 (repeater or tape end), independent of the (st, d) target, so the
  Check/Slow recomputation is exact; halting/budget runs not stored; cycle_steps, pos, dir, state restored exactly.
- No semantic change found. Hash/bucket/size limits only drop entries.

## Tests (production binary = `../base/bin/bouncer7.prod`, production rows = results/*/s{3,4}/dec.tsv.gz)
Sets from `tools/prep.py` (seed 20261205; machines of corpus2/bench2/round-1 corpus excluded). `tools/runset.sh`
compares every column except time_s and every certificate line (sorted by machine).
| test | n | result |
|---|---:|---|
| uni3: random S3 bouncer7 inputs, 50 shards, vs production rows | 6000 (342 certs) | PASS |
| cyc3: S3 rows with prod time 4-40 s and >= 30 split_ok | 189 (101 certs) | PASS (rv and ca4) |
| dec3: S3 DECIDED with >= 10 split_ok | 250 (250 certs) | PASS |
| uni4: random S4 rows (120 shards) | 300 (12 certs) | PASS |
| cyc4: S4 DECIDED split_ok >= 5 or split_ok >= 60 | 150 (65 certs) | PASS |
| bnd: `--cycle-limit` cbs-1, cbs, cbs+1 + 2 random lower, cheap decided S3, rv vs prod | 143 runs (stopped early) | all SAME |
| bnd2: `--cycle-limit` cbs-1, cbs, cbs+1 on dec3 machines (many failing checks first), rv vs prod | 240 runs | all SAME |
| raw3: random raw shard lines, S3, rv vs prod | 500 | SAME |
| grid on q3_cyc (S3) and q4_cyc (S4), rv vs prod: triples both+split both, last+dp, cycle-factor 1.5, cycle-limit 2e4 / 3e5, max-candidates 7, both+both+cycle-limit 1e6 | 7 x 58 + 7 x 14 | all SAME |

## Speed
See `runs/ab2-cur-rv/summary.txt` (`../base/abbench2.sh bouncer7.cur bouncer7.rv 5 --alt --icount`).
(host_a heavily oversubscribed during the timing, load 17-28 on 16 cores from production Coq/S4 jobs: wall/CPU noise
is large; instruction counts are deterministic.)

| part | median B/A (5 alt repeats) | repeats |
|---|---:|---|
| cycS3 | 0.285 | 0.334 0.207 0.253 0.285 0.377 |
| cycS4 | 0.627 | 0.626 0.652 0.627 0.614 0.686 |
| uniS3 | 0.949 | 0.890 0.980 0.956 0.893 0.949 |
| uniS4 | 0.963 | 1.062 0.796 0.969 0.881 0.963 |
| production-weighted | 0.603 | |

Callgrind Ir: icS3 126.61G -> 42.90G (0.3389), icS4 21.47G -> 17.43G (0.8120): identical to cycalgo's report.
A/B outputs identical in every repeat. Peak RSS (rv): cyc3 160 MB, cyc4 478 MB, uni4 298 MB.

## Verdict: ACCEPT (no output difference found in any test).
