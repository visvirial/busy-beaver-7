# m3opt2/base: round-2 baseline for bouncer7 (cycle-heavy machines)

Baseline = pubrepo `tools/bouncers` at a742cf7c (round-1 result). Production binary = 60f8fd4d sources
(`bin/bouncer7.prod` = copy of the production binary, sha256 c2ecaa87...; 60f8fd4d `bouncer7/src` is byte-identical to
`$WORK/m3opt/base/src/bouncer7/src`). Compute ran on host_a (1 thread, nice 19, scope MemoryMax=16G
MemorySwapMax=0) while production S4 used 15 cores. Mirror: `host_a:$TMPWORK/m3opt2/base` (complete);
host_c keeps the scripts, sets and results (not the binaries/target dirs).

## Build (host_a)
- `toolchain/` (in `$TMPWORK/m3opt2/`) = host_c's `nightly-2026-11-26` copied to host_a (rustup download was too slow);
  `vendor/` = `cargo vendor` of Cargo.lock, `cargohome/config.toml` redirects crates-io to it (offline builds).
- `tools/build.sh CRATE OUT [JOBS] [PROFILE]` builds a crate copy. Crate copies: `b7cur` (a742cf7c), `b7prod` (60f8fd4d),
  `b7prof` (timers + step counters per machine on stderr, `PROF` lines), `b7prof2` (+ failure reason of every cycle
  check, duplicate detection, steps/dt; `PROF2` lines), `b7noinl` (`#[inline(never)]` on the SymbolicTM methods, for
  callgrind function splits), `b7dbg` (= b7cur, built with `CARGO_PROFILE_RELEASE_OVERFLOW_CHECKS=true`
  `CARGO_PROFILE_RELEASE_DEBUG_ASSERTIONS=true` -> `bin/bouncer7.ovf`).
- `bin/bouncer7.cur` (host_a build of a742cf7c) is not byte-identical to round-1 `bin/bouncer7` (`bouncer7.r1final`) even
  after strip (different build paths / vendored sources); outputs are identical (all checks below).
- `bin/bpf.cur` = gcc 15.2 `-O3 -march=x86-64-v3 -pthread` of a742cf7c bpf.c (unchanged in this round).

## Equivalence harness
- `r1harness/` = copy of round-1 `check.sh`/`runset.sh`/`norm.sh`/`corpus` (threads via env `TH`, MemoryMax 16G).
  `TH=1 r1harness/check.sh bin/bpf.cur bin/bouncer7.cur quick`: ALL PASS (`runs/check-quick-cur/`).
- `corpus2/` (new, `tools/make_corpus2.py`, seed fixed): cycle-heavy production machines, cheap (production time <= 3 s
  S3 / 10 s S4), stratified by result x split_ok decade:
  `c3_cyc` 398 (S3 settings, >= 30 cycle checks each; 186 DECIDED, 212 UNDECIDED incl. 23 RecordMemory),
  `c4_cyc` 100 (S4 settings incl. --max-candidates 100, >= 5 cycle checks; 27 DECIDED), quick subsets `q3_cyc` 58,
  `q4_cyc` 14. Expected outputs `corpus2/expected/` from `bin/bouncer7.prod` (`tools/mkexpected2.sh`); cross-checked:
  every non-timing column equal to the production rows (`corpus2/*.prod`) and every certificate equal to the production
  `dec.certs` lines (`corpus2/prodcerts/`, 186 + 27).
- `check2.sh CANDIDATE_BOUNCER7 [quick|full]` (env TH, default 1): all columns except time_s + every certificate line.
  quick ~10 s, full ~3.5 min CPU (a742cf7c). a742cf7c: full ALL PASS (c3_cyc 142.8 s vs production binary 432.2 s =
  0.330; c4_cyc 54.4 s vs 522.8 s = 0.104).

## Production composition (round-1 version) - `tools/sample_id.py`, `tools/estimate_prod.py`
Identification runs of `bouncer7.prof` (a742cf7c + timers) on `sets/id3.in` (650 S3: 400 uniform + 250 heavy strata)
and `sets/id4.in` (150 S4); rows equal production. Estimated round-1 cost of the full run (production old core-h per
stratum x measured new/old):
- S3: 2043 old core-h -> ~348 core-h (0.170). **66% of it is the symbolic cycle check.** Strata D5 (665 machines,
  24.7%), D6 (85, 20.7%), U4 (3156, 13.0%), U5 (202, 4.1%) dominate; there new/old = 0.56-0.72, elsewhere ~0.07.
- S4 (1000 jobs): ~110 core-h (0.026 vs production hosts); cycle check 13%.
- Cycle-heavy machines: 98-100% of their time in `check_cycle`; almost every check FAILS (cycS3: 79,767 of 79,773
  checks fail, all with "shift rule ends in another state"; cycS4: 785 that, 226 tail mismatch); no cycle limit hits;
  no duplicate (state, dir, symbolic tape) inputs (dup = 0). Per S3 check: 425k symbolic steps (244k plain, ~90
  successful shift rules of ~2,000 steps, then the failing one), 5,400 segments in the initial tape, 2.3 repeaters,
  ~300k cells copied by `slice_config`; 4.6 ns per symbolic step, ~2 ms per check. Failing checks stop after ~3% of dt.

## Bench sets (`bench2/`, `tools/make_bench2.py`, info in `bench2/bench_info.tsv`, weights `bench2/weights.tsv`)
| set | n | content | a742cf7c user+sys (host_a, min of 3) |
|---|---:|---|---:|
| cycS3 | 10 | S3 cycle-dominated: D5 x3, D4 x3, U4 x3, U3 x1 (span of plain/shift step mixes) | 156.4 s |
| cycS4 | 20 | all S4 machines of id4 with >= 50% cycle time | 20.4 s |
| uniS3 | 400 | uniform S3 sample (production mix outside the heavy tail) | 21.8 s |
| uniS4 | 100 | uniform S4 sample | 33.3 s |
| icS3 / icS4 | 3 / 3 | callgrind subsets (cycle-heavy) | 12 s / 1.7 s |

Weighted mix = estimated core-h of the full run: cycS3 231.8, uniS3 116.3, cycS4 18.1, uniS4 91.4.
`abbench2.sh A B [REPEATS] [--alt] [--icount]` (pair mode = 2 threads; `--alt` = 1 thread) prints per-part medians and the
weighted ratio, and checks A/B outputs. Self-test r1final vs cur (`runs/ab2-base/`, 3 reps --alt): all parts 0.9995-1.005,
weighted 1.0012; single repeats vary 0.70-1.12 under load, so use >= 5 repeats + icount.

## Profile of the symbolic cycle check (callgrind, `prof/`)
icS3, a742cf7c (`prof/cg.icS3.*`, 126.6 G Ir; check_cycle 96.8%) and the no-inline build (`prof/cgni.icS3.*`, 136.0 G Ir):
| part | share of Ir (noinl) |
|---|---:|
| `sym_run` plain steps (16 Ir/step; hottest: edge check, table lookup, 16-byte Segment load/store) | 33.9% |
| shift rules, total (`step` on a Repeat) | 59.5% |
|   inner `Configuration::step` + `take_step` + loop (enum_map lookup, limit check every step) | ~24% |
|   `slice_config` (copies wall + repeater into a Vec<Sym>, per-cell `i == pos` test) | 14.6% |
|   `align_segment_left/right` (scan + `rotate` of 16-byte Segments, memmove 4%) | 12.9% |
|   `shift_range` (take_while scan for the Sym run) | 4.2% |
|   tail compare / write / bump alloc | ~3% |
| tape clones, `align`, `is_special_case_of`, `head_segment` push_front | ~4% |
| outside check_cycle (simulation, enum, split) | 3% |
icS4 (21.5 G Ir): record simulation 31%, `sym_run` 24%, shift-rule parts ~3%.

## Overflow-check build
`bin/bouncer7.ovf` (100 overflow-panic call sites, debug assertions on; ~2x slower): round-1 quick + full b7 sets
(s3_b7 1200, s4_b7 424, e_up 4202, e_mid 400, e_halt 107) and corpus2 quick + full: ALL PASS, no panic, outputs identical
(`runs/check-{quick,full}-ovf/`, `runs/check2-{quick,full}-ovf/`).

## Cost
~2.0 host_a core-h in total (identification 0.72, expected outputs 0.29, checks 0.07, prof2 0.05, callgrind 0.27, A/B 0.39,
overflow-check runs 0.25). host_a also keeps `toolchain/` (583 MB) and callgrind outputs `prof/cg*.out`.
