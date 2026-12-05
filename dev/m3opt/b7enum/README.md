# m3opt/b7enum: faster bouncer7 candidate enumeration, split and cycle check (2026-12-04)

Track "b7enum" of the bpf/bouncer7 optimization work. Only bouncer7 is changed, and only in `src/bouncers.rs`.
The output must stay byte-identical: every non-timing column and every certificate is the same as the baseline (`../base`).

## Files
- `b7enum.patch`: `diff -ruN` against the baseline sources `../base/src/bouncer7` (which already include the split patch). Apply it with `patch -p1` inside a copy of that crate.
- `bin/bouncer7`: the final build (same code as `bin/b7_v9`). Build it with `cargo +nightly build --release` (nightly-2026-11-26 = rustc 1.102.0-nightly 6c709eb42).
- `bouncer7/`: the patched crate. `orig/` holds the baseline sources.
- `bin/b7_v1..v10`: intermediate builds (see "History").
- `abcyc.sh` and `bench/b7s3cyc.*`: an extra A/B set of 4 production S3 machines with many cycle checks (split_ok > 1). The base bench barely samples these machines (see "Cycle-heavy machines").
- `runs/`: check and A/B outputs. `prof/`: callgrind profiles.

## Changes (all in `bouncers.rs`)
1. **`find_progressions` closed form, lazy, same order.** A (k, residue) pair yields a candidate if and only if the last 4 records of its class (e-3k..e) have the same (state, dir) and equal second differences. This is necessary because a yielded progression ends at e and has at least 4 records; the gpu/proto README proves it is also sufficient. The yielded start is the start s of the maximal progression ending at e, because the forward scan's visited points never jump over s. So s is found by extending backward from e, and count = (e-s)/k+1.
   For each k, the e's in [max(n-k,3k), n) are screened with a vectorised (runtime-dispatched AVX2) 32-bit wrapping third-difference + key filter. Each hit is then checked exactly in u64. Hits are emitted with residues in ascending order (e from e0 = residue 0 up to n-1, then n-k..e0-1), and k is advanced lazily. As a result, `--max-candidates`, early DECIDED and `candidates` behave exactly as before. The original scan is kept as `find_progressions_ref`.
2. **Lazy bit-packing.** `Record.bits` becomes a `OnceCell`, packed only when a record reaches the split. `pack_bits` now packs 8 cells with one multiply (0x0102040810204080).
3. **Faster `lcp2`/`lcp3`.** These use branchless `get64`, an aligned word path (the first lcp3 of every split runs at offset 0,0,0) and 4-word unrolling. Their results are the same capped LCP values.
4. **`LcpIndex` prefix hints.** This applies only after more than 256 greedy splits on one machine. L[x] = lcp(record x, record x+1) from cell 0. Records x<y agree on [0, min L[x..y)) (a chain of equalities), and a sparse table answers the minimum in O(1). The greedy split skips cells that are already known to be equal in the offset-equal lcp3 and lcp2 calls. The result is the same, because only comparisons known to match are skipped.
5. **Symbolic cycle check.**
   - `SymbolicTM::sym_run` runs plain `Sym` steps in a tight loop with a flat 256-entry transition table. It stops before any step that needs `step()` (a Repeat segment or a tape extension). It also stops after any step that ends in (state, dir) on the dir edge, so the `is_special_case_of` checks happen at the same steps.
   - The `VecDeque` tape is replaced by `Tape`, a Vec with room in front for push_front, so it is always one slice.
   - `align_segment_left/right` use direct slice scans and `rotate_*`.
6. **Self-check mode.** With `BOUNCER7_CHECKENUM=1`, bouncer7 asserts, for every machine, that the new enumerator equals the original scan, that the hinted split equals the plain split, and that the fast cycle check equals the slow cycle check. The overhead is zero when the variable is unset.

Unit tests (`cargo +nightly test --release`, also passing in debug with overflow checks) compare:
- `lcp2`/`lcp3`/`pack_bits` with naive versions (20,000 random cases, correlated tapes, all offsets);
- `find_progressions` with the original scan (3,000 random piecewise-quadratic record lists).

## Verification
- `../base/check.sh - bin/bouncer7 full`: see `runs/full-v9.log` (ALL PASS, zero diffs).
- `BOUNCER7_CHECKENUM=1` cross-check runs on e_up_b7, e_mid_b7, q3_b7, q4_b7, e_halt_b7 and the 11 slowest S3 DECIDED corpus machines: no assertion fired.

## Speed (final binary vs baseline; pair mode, 1 thread each, nice 19, on the loaded host_c)
| set | median B/A (user+sys) | per-repeat | callgrind Ir B/A |
|---|---:|---|---:|
| b7s3 bench (30, production-uniform) | 0.367 | 0.30-0.48 (5 reps) | 0.530 (ic_b7s3) |
| b7s4 bench (8, --max-candidates 100) | 0.508 | 0.49-0.52 (5 reps) | 0.870 (ic_b7s4) |
| production-weighted (b7s3 10511 / b7s4 12840) | 0.444 | | |
| b7s3cyc (4 cycle-heavy S3 machines) | 0.76 | 0.71-0.82 (3 reps) | - |
| full check corpus user time | s3_b7 0.421, s4_b7 0.588, e_halt 0.456, e_mid 0.743, e_up 0.662 | | |
The Ir ratio is weaker than the time ratio because the original enumeration was cache-miss bound (strided 64-byte `Record`s), not instruction bound.
S4 maxrss over the corpus went from 4690 to 4173 MB (bits are only packed for records that reach the split). Logs: `runs/ab-final.log`, `runs/abcyc-final.log`, `runs/full-v9.log`.
- The remaining bouncer7 cost is mostly the concrete simulation plus `make_record`'s tape copy, which belong to other tracks. For machines with thousands of cycle checks, the symbolic simulation still dominates (about 26 instructions per Sym step, plus `Configuration::step` inside shift rules).

## Cycle-heavy machines
In production S3 (shards s0004-s0011), machines with split_ok > 1 are 2% of machines but 19% of bouncer7 time, and the time is extremely heavy-tailed: the top 10 machines of shards s0014-s0020 account for 79% of it. b7s3 contains none of these machines, so `bench/b7s3cyc.in` has 4 of them (ranks 14/22/36/60 by time).

## History (kept only if exact and faster)
- v1: closed-form enumeration.
- v2: lazy bits.
- v3: fast pack_bits and lcp.
- v4: LcpIndex hints.
- v5: sym_run.
- v6: flat table and slice align.
- v7: Tape instead of VecDeque.
- v8, v9: head-index sym_run and 256-entry table (final).
- v10: flat-table `Configuration::step` inside shift rules. Reverted: +1.5% instructions.
