# m3opt2/cycshift: faster shift rules in the symbolic cycle check (bouncer7)

Patch `cycshift.patch` against pubrepo `tools/bouncers` at a742cf7c (`bouncer7/src/bouncers.rs` only; apply with
`patch -p1` at the repo root). Crate copy: `cs/` (incl. `.cargo/config.toml` with the loop alignment). Binary (host_a):
`bin/bouncer7.cycshift` (= `bin/bouncer7.cs5b`, sha256 d055535d...). Built with `tools/build.sh` (same toolchain and
vendored crates as `../base`, but with `CARGO_BUILD_RUSTC_WRAPPER=` because the global sccache wrapper hung on host_a).

## What changed
`SymbolicTM::step` on a `Segment::Repeat` now calls `shift_rule`; the upstream code is kept as `step_ref`
(used for `fast=false`, i.e. the reference run of `BOUNCER7_CHECKENUM`, and for empty repeaters).
- No `shift_range` scan and no `slice_config` copy of the whole plain run: the repeater is copied into a byte buffer
  (mirrored when facing R, using a direction-flipped transition table), and plain cells behind it are loaded lazily
  (64 at a time) only when the head gets there.
- Run: flat table + countdown budget (`left`), plus 8-cell macro steps (lazily built per-machine table, the record
  table's encoding and MACRO_CAP) used only when the window lies in the visited part of the buffer and
  `left >= MACRO_CAP`; so exactly the same steps succeed / fail as with `take_step` (limit+1 -> Err, halt -> Err,
  leaving on the wrong side -> Err).
- Tail check, then alignment scan directly on the tape (first n cells vs the new repeater, then cell vs cell n
  earlier), one `copy_within` for tail + aligned-over cells, one bump allocation of the rotated repeater
  (upstream: write tail, `align_segment_*` scan + rotate + second allocation).
- `BOUNCER7_CHECKENUM=1` additionally runs `step_ref` on a copy at every shift rule and asserts equal result and,
  on success, equal tape / pos / dir / state / steps_taken / shift_rules.

## Evidence
(host_a, 1 thread per run, nice 19, scopes; `runs/`)
- `../base/check2.sh bin/bouncer7.cycshift full`: ALL PASS (c3_cyc 105.4 s, c4_cyc 46.9 s; a742cf7c 142.8 / 54.4 s).
- same with `BOUNCER7_CHECKENUM=1` (per-shift-rule cross-check vs `step_ref` + full reference check): ALL PASS, no panic.
- `TH=1 ../base/r1harness/check.sh - bin/bouncer7.cycshift full` (b7 sets; bpf unchanged, skipped): ALL PASS.
- `abbench2.sh bouncer7.cur bouncer7.cycshift 5 --alt --icount` (`runs/ab2-final/`), median B/A:
  cycS3 0.5675, cycS4 0.6874, uniS3 0.9869, uniS4 1.0125, weighted 0.7677; icount icS3 0.6025, icS4 0.9435;
  outputs of A and B identical in every repeat. Timer build (`csstat/`, rdtsc) on 3 cycS3 machines after the patch:
sym_run 80% of check_cycle time, shift rules 17.5% (run 7%, scan 6%, memmove 2%, rest 2.5%).

## Tried and dropped
- fused scan + move (cell by cell): 5% slower than scan + memmove (`cs6`).
