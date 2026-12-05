# m3opt2/cycstep: cheap plain steps in the symbolic cycle check (bouncer7)

Result: `cycstep.patch` (against pubrepo `tools/bouncers` at a742cf7c; touches `bouncer7/src/bouncers.rs`, `turing.rs`).
Final binary: `host_a:$TMPWORK/m3opt2/cycstep/bin/bouncer7.cycstep` (built from `final/` = a742cf7c + patch,
toolchain nightly-2026-11-26, `tools/build.sh`). All compute ran on host_a (nice 19, MemoryMax=16G scopes, <= 4 threads).

## What the patch does
- New `check_cycle_bytes` + `ByteSymTM`: the same symbolic simulation as `SymbolicTM`/`check_cycle` (the old code is
  unchanged and stays as the reference: `BOUNCER7_CHECKENUM` compares the two per check; it is also the fallback for
  splits with > 254 repeaters or an empty repeater).
- Tape = one byte per segment (0/1 = plain symbol, k+2 = k-th repeater). Repeaters keep their order, so slot k is
  updated in place (no bump allocations); `initial` is a separate copy.
- Plain steps (`sym_run`): 8-cell macro steps over windows of 8 plain cells inside the tape (lazy per-machine table,
  same scheme as `RecordDetect`, plus min/max head offsets). Taken only while steps + 500 <= cycle_limit; halts,
  > 500-step stays, windows with repeaters or at the tape ends single-step exactly like before. The exit step of a
  macro step is its only step that can end on a tape edge, so edge checks happen at the same steps.
- Shift rules: same macro table on the slice buffer (budget countdown instead of `take_step` per step; error exactly
  when the old code exceeds the limit), memcpy/memcmp for slice copy, tail compare and tail write.
- Alignment scans and plain-run scans 8 bytes at a time; `is_special_case_*` on bytes (word compare of plain runs).
- `Sym` gets `#[repr(u8)]` (discriminants were already 0/1) so byte slices can be viewed as `&[Sym]`.

## Equivalence evidence (`runs/`)
- `check2.sh full` (corpus2 c3_cyc 398 + c4_cyc 100, every column but time_s + every certificate vs production
  binary): ALL PASS (`runs/check2-full-final.log`).
- round-1 `check.sh - BIN full` (s3_b7 1200, s4_b7 424, e_up 4202, e_mid 400, e_halt 107): ALL PASS
  (`runs/check-full-final.log`).
- `BOUNCER7_CHECKENUM=1` (asserts byte-tape result == reference `check_cycle` result for every check, and byte vs
  Segment `is_special_case`): q3_cyc, q4_cyc, q3_b7, e_mid_b7 - no panic, outputs identical (`runs/checkenum/`).
- Overflow-checks + debug-assertions build (`bin/bouncer7.v4ovf`, same sources): check2 full + round-1 quick ALL PASS,
  no panic.
- `tools/stress.sh NEW REF`: differential test vs a742cf7c (`base/bin/bouncer7.cur`), every column but time_s +
  certificates. Part A (`runs/stress-v4.log`, binary v4 = same sources): 37 runs PASS = cycle limits
  4, 10, 100, 499, 500, 501, 502, 999, 1000, 1001, 5003, 20011, 77777, 250000, 1000003, 10000019 on q3_cyc and q3_b7,
  q4_cyc at 1000 / 77777 / 1000003, cycle factor 0.01 on q3_cyc and q4_cyc. The rest of the factor grid (0.1-2) was
  stopped: the reference needs > 20 min per run there. Part B (`tools/stress_b.sh`, `runs/stress-v4b.log`, final
  binary): 28 runs ALL PASS = triples {first,last,both} x split {greedy,dp,both}, max-candidates 5, e_mid at time
  limits 499..10^6 x space limits 64/513/4097.

## Speed (a742cf7c `base/bin/bouncer7.cur` -> `bin/bouncer7.cycstep`)
abbench2, 5 repeats, pair mode (`runs/ab-final.log`), median of B/A user+sys:
| part | a742cf7c min s | cycstep min s | median ratio |
|---|---:|---:|---:|
| cycS3 | 167.0 | 28.2 | 0.168 |
| cycS4 | 21.5 | 8.2 | 0.382 |
| uniS3 | 23.2 | 22.1 | 0.954 |
| uniS4 | 35.6 | 33.3 | 0.940 |
| weighted | | | 0.530 |
Instruction counts (callgrind, `tools/cg.sh`, `prof/final.*.cg`): icS3 126.61 G -> 21.55 G (0.170), icS4 21.47 G ->
14.17 G (0.660). check2 full user time: c3_cyc 44.8 s (a742cf7c 142.8 s), c4_cyc 31.2 s (54.4 s).
Remaining icS3 profile (v4ni): sym_run macro loop ~25 Ir per macro step (~16 base steps), shift-rule slice run ~17%,
alignment scans ~10%, outside the cycle check ~19% (split, record tapes).

## Files
- `b7/` working crate (= final sources), `b7ni/` (`tools/mkni.py`, inline(never) for profiles), `b7ovf/` (ovf build).
- `tools/build.sh` (copy of base's, own CARGO_HOME), `tools/cg.sh` (callgrind), `tools/stress.sh`.
- `bin/` (host_a only): `bouncer7.v1..v4` development builds, `bouncer7.cycstep` final, `bouncer7.v4ovf`.
