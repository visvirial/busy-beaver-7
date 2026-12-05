# Speeding up the M3 bouncer pipeline: consolidated report (2026-12-04)

The targets are `bpf` (C pre-filter) and `bouncer7` (7-state Rust port of busycoq's bouncers.rs + the split patch). All 3 tracks (bpf / b7sim / b7enum) were ACCEPTed in review, so all were merged. The working directory is `$WORK/m3opt/final/`. Nothing was written to the production state/results or to pubrepo.

## Deliverables
| File | Content |
|---|---|
| `final/bpf_final.patch` | Patch to pubrepo `tools/bouncers/bpf.c` (`patch -p1`) |
| `final/bouncer7_final.patch` | Patch to `bouncer7/` in the same place (changes to `src/bouncers.rs`, adds `.cargo/config.toml`) |
| `final/bin/bpf` | sha256 `624689bc5d7332c155344cd077a8e2a64d0f1cb28e649be24ab8fb6d5d7a5257` |
| `final/bin/bouncer7` | sha256 `3a8290d05bc08065020f7d10e72ce274ac63cbe87dea146c38eef13fb2050aaa` |

Applying the patches to a copy of pubrepo gave sources byte-identical to the merged sources. Building from there:
- bpf has the same sha256.
- bouncer7 matches `bin/bouncer7` after `objcopy --strip-all --remove-section=.note.gnu.build-id`.

## Changes

### bpf
Only `simulate_macro` and `count_fast` were changed. Options, I/O and output format are unchanged.
- **Edge windows**: the entries of the 8-cell table now hold the minimum and maximum of the cells visited. Even when the window touches the edge, if the visited cells stay within [left, right], it advances with one lookup. The share of single steps dropped from 1.7% to 0.04%.
- **Lazy table construction and next index**: the table is built only where needed. e_up became 11x faster.
- **Tight loop over a 16-cell direct table**: direction is handled with a branch.
- **Hierarchical memo**: caches crossings of 16–256 cells. Turned OFF automatically for machines with many misses.
- **count_fast**: vectorized with AVX2. Computed exactly in 32 bits in the range TL < 2^31.
- **Why it is correct**: each lookup is a pure function of (machine, window content, state, entry side). It is used only when no record happens inside the window and steps+n ≤ TL. Otherwise it advances with the original single steps.

### bouncer7 = b7sim + b7enum
Only `src/bouncers.rs` was changed. main.rs, the decision logic and the output are unchanged.

**b7sim**
- Uses 8-cell macro steps on a bit-packed tape, the same scheme as bpf. The conditions are that the window is strictly inside the visited range and that it fits within the time limit. Otherwise it advances with single steps, the same as upstream.
- The macro table is built lazily.
- Records hold only a bit string (`bits`, `len`). The `Sym` tape is built only when needed, by `tape()`.
- `len` is added to `record_bytes` as before, so the point where RecordMemory is hit does not change.
- `.cargo/config.toml` sets `-C llvm-args=-align-loops=64`.

**b7enum**
- `find_progressions` uses the closed form and produces candidates in the same order with lazy evaluation. After narrowing down with AVX2, they are re-verified exactly in u64.
- Sped up `lcp2`/`lcp3`.
- Added LcpIndex hints.
- Added a fast path to the symbolic cycle check and made the tape a contiguous Vec.
- With `BOUNCER7_CHECKENUM=1`, it can assert that the old and new results agree.

**Conflict resolution**
- `Record` takes the b7sim shape (`bits` built directly from the bit tape and a lazy `tape()`).
- b7enum's lazy packing is no longer needed, so `pack_bits` is now test-only.
- split uses `records[i].len` / `.sym(i)` / `.tape()`.

## Evidence of equivalence
All are comparisons with the baseline. All columns except timing columns, and all certificate lines, were compared byte for byte.

1. **check.sh full**: `base/check.sh bin/bpf bin/bouncer7 full` was ALL PASS on 12 sets.
2. **Reproduction tests from the b7sim review**: all PASS.
   - grid fuzz: 229/229
   - Boundary T±1 of Halted/OOS lines: 0 differences in 1476 runs
   - long run of the BB5 champion
   - 40 S4 inputs
3. **Reproduction tests from the b7enum review**: all 136 PASS. Targets were 3000 machines with 3/4/5 states and 1000 machines with 7 states.
   - Options: grid 90, `--max-candidates`, `--cycle-limit` 10/1000, all combinations of `--triples`×`--split`, `--cycle-factor`, `--max-record-mb`
   - Also run with `BOUNCER7_CHECKENUM=1` at 2e7 steps and with the S3 setting
   - quick check run in each of the CHECKENUM and SLOWSPLIT modes, ALL PASS
4. **Production S3 inputs, 2 × 3000 machines**: machines outside the corpus. Compared with production lines and certificates.
   - 0 line differences
   - certificates 173/173 and 1073/1073 match
   - includes 400 cycle-heavy machines
5. **bpf**: the binary is identical to the bpf track's, so the 244 comparisons of that review remain valid.
6. **Not done**: `--cycle-limit 1/2/3` are options not used in production, and were cut off because they took too long.

## Speed
abbench pair mode, 5 iterations (`final/runs/ab-final/`).

| part | median B/A (time) | ratio per iteration | callgrind instructions B/A |
|---|---:|---|---:|
| b7s3 | **0.083** | 0.079–0.084 | 0.086 |
| b7s4 | **0.058** | 0.053–0.066 | 0.124 |
| bpfs3 | 0.260 | 0.249–0.277 | 0.160 |
| bpfs4 | 0.253 | 0.244–0.282 | 0.187 |
| production-weighted | **0.083** | | |

- The speedup is much larger than the product of the individual tracks' effects, because each track removed the other's bottleneck (simulation, enumeration).
- The user-time ratios in check.sh full were s3_b7 0.117, s4_b7 0.101.
- Peak memory for S4 dropped from 4690 MB to 722 MB.
- **Cycle-heavy S3 machines** (the 4 machines of b7s3cyc, 3 iterations): B/A is 0.75–0.77, only about 1.3x faster.

## Estimated effect on production

**S4**
- The weighted ratio is (1253×0.253 + 12840×0.058)/14093 ≈ 0.075. With the corpus ratio it is ≈ 0.11.
- 9.6 host_a-core-h per job becomes about 0.7–1.0 core-h.
- 1000 jobs at 9,600 core-h become about 700–1,000 core-h.
- Note that the bench is small, 8 machines.

**S3**
- From the bench values alone, ≈ 0.093.
- In production, cycle-heavy machines take about 19% of the bouncer7 time, and there the ratio stays at 0.76. A conservative estimate taking this into account is ≈ 0.2.
- On the 3000-machine production samples the ratio of the time_s sums was 0.091 / 0.106 (under different load conditions).
- In conclusion, S3 is 0.1–0.2x.

## How to build
```
cd tools/bouncers   # a copy of pubrepo
patch -p1 < bpf_final.patch; patch -p1 < bouncer7_final.patch
rustup toolchain install nightly-2026-11-26 --profile minimal   # stable 1.100 gives SIGSEGV
./build.sh   # bpf: gcc -O3 -march=x86-64-v3 -pthread / bouncer7: cargo build --release --locked
```
- Setting `RUSTFLAGS` overrides the loop alignment setting. The output is the same, but S4 becomes up to about 15% slower.
- bouncer7 detects AVX2 at run time and otherwise runs a scalar version with the same results.
- bpf uses about 7 MB more memory per thread.

## Remaining work
- **Symbolic cycle check for cycle-heavy machines**: after the merge it is expected to be the main cost of S3 time, and is the next biggest target. A plain step costs about 26 instructions, and steps inside shift rules are also heavy.
- A bench reflecting the production weights, including cycle-heavy machines, needs to be rebuilt.
- No up-to-date profile of the merged version has been taken yet.
- The merged version has not been checked with a debug build (overflow checks).
- `--cycle-limit 1/2/3` is unverified.
- When to switch production over is undecided. The running S4 run was not touched.
