# m3opt/bpf: faster bpf (exactly equivalent) — 2026-12-04

Files
- `bpf.orig.c`: baseline source (`../base/src/bpf.c`, production sha256 `0a7f9767…`)
- `src/bpf.c`: optimized source. `bpf.patch`: unified diff against the baseline (`patch -p1` in a dir with `bpf.c`)
- `bin/bpf`: `gcc -O3 -march=x86-64-v3 -pthread -o bin/bpf src/bpf.c` (same flags as production)
- `dev/`: dev scripts (`run.sh`, `ab.sh`, `abf.sh`), intermediate versions `dev/bpf_v*.c`, prototypes. `runs/`: check / bench results

## What changed (simulate_macro, count_fast; I/O, options and output format are unchanged)
1. **Edge windows** (8-cell table): every entry also stores the lowest and highest cell its run visits, exit cell included.
   A window that touches an edge of [left, right] is still crossed with one lookup if all those cells are inside
   [left, right], so no record can happen. Single steps went from about 1.7% to 0.04% of steps.
2. **Table layout / lazy build**: index `h<<11 | st<<8 | w`, so the edge entries h=0/7 are two contiguous 7 KB blocks. The entry
   holds the next index without the window (`e & 0x3f00`), and 0 means invalid. Entries are filled on demand
   (the table is cleared per machine). This removed the per-machine build cost: e_up 7.8 s became 0.7 s.
3. **Tight 8/16-cell run loop** (`run()`, noinline, so variables stay in registers). The direction is a real branch,
   not a cmov, so the next tape load is off the dependency chain.
   **16-cell windows**: a direct table `t16[side,st,w16]` (4 MB per thread), filled lazily from the 8-cell table. Only the used entries are
   listed and cleared per machine.
4. **Hierarchical memo** of windows of 16/32/64 cells (one u64 word) and 128/256 cells (2/4 words), entered at an edge.
   Each level has a direct-mapped cache keyed by (contents, state, side) with a per-machine generation tag. A level is
   filled from the two halves of the level below. It is used only for interior windows, and only when the crossing fits
   in the time limit; otherwise the run falls back to the paths above. Adaptive: if an epoch of 1024 top-level lookups
   averages fewer than 64 steps per memo miss (e.g. counters with ever-new tape contents), the memo is switched off for
   2^20..2^26 steps, with exponential backoff. The memo pays off on sweeping bouncers (130–250 steps per lookup).
5. **count_fast**: a branch-free, auto-vectorized (AVX2) inner loop with the identical test
   `(c-b)-(b-a) == (d-c)-(c-b)`, i.e. `d-3c+3b-a == 0`.
   When TIME_LIMIT < 2^31, |v| < 2·TL < 2^32, so the test is done exactly in 32-bit lanes on a u32 copy of t.
   `--first` only needs count > 0 (the count does not depend on the order). Enum time at S4 dropped from 3.75 s to 0.62 s on the bench.

Why it is exact: every lookup at every level is a pure function of (machine, window contents, state, entry side). It is
used only when no record can occur inside the window and `steps + n <= TIME_LIMIT`. Halting or looping (≥1000 steps in
8 cells, or more than the step cap) makes an entry invalid, and then the run single-steps exactly as before.
Caches, eviction, and the adaptive on/off only change speed.

Tried and dropped (no gain or slower): 512/1024-cell memo levels; timing-based (rdtsc) memo/run choice;
a clustered t16 index; a cmov direction in the 16-loop; unaligned/centered windows (prototype: fewer lookups on
zig-zag machines, but partial store-forwarding stalls).
Thread scheduling: production runs `--threads 1`, so it was not changed. All new state is thread-local.

## Results
See `runs/check-full.log` (check.sh full, bpf sets) and `runs/abbench-*` (A/B and callgrind).
Memory: about 7 MB more per thread (t16 4 MB, memo caches about 3 MB). maxrss is about 15 MB.
Risk: x86-only (`__asm__` barrier, needs gcc/clang). Memo/t16 correctness rests on the pure-function argument above.
It was validated on all corpus sets, plus `--check`, `--nomacro` and `--check --first` vs the baseline.

### Measured (host_c, loaded, nice 19, 2 threads max)
- check.sh full (bpf sets): **ALL PASS**. User-time ratio vs baseline: s3_bpf 0.314, s3_bpfall 0.245, s4_bpf 0.278,
  e_up 0.09, e_mid 0.43, e_halt 0.25. Also identical to the baseline in `--check` (q3, e_up), `--check --first` (e_mid), `--nomacro` (e_up): runs/modes/.
- abbench (pair mode, 7 repeats): bpfs3 median B/A 0.274 (0.262–0.283), bpfs4 0.238 (0.230–0.250), production-weighted 0.249.
  callgrind Ir B/A: ic_bpfs3 0.160, ic_bpfs4 0.187.
- bin/bpf sha256 624689bc5d7332c155344cd077a8e2a64d0f1cb28e649be24ab8fb6d5d7a5257
