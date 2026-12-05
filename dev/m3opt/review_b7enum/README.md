# review_b7enum: adversarial review of m3opt/b7enum (2026-12-04)

Target: `../b7enum/b7enum.patch` (bouncer7: closed-form find_progressions, lazy bits, faster lcp, LcpIndex hints,
sym_run / contiguous Tape in the symbolic cycle check).

## What was done
- `crate/`: fresh copy of `../base/src/bouncer7` + `patch -p1` (sources identical to `../b7enum/bouncer7`).
  `b7cand` = `cargo +nightly build --release`; after `objcopy --strip-all --remove-section=.note.gnu.build-id`
  it is byte-identical to `../b7enum/bin/bouncer7` (sha256 71888c76...).
- Line-by-line read of the patch against the original semantics (progression scan / jump rule, residue order,
  32-bit prefilter vs u64 verify, hint soundness, sym_run step/limit/halt/edge/Check equivalence, Tape push_front,
  align_segment rotate equivalence, pack_bits multiply, get64 bounds). No semantic difference found.
- Extra unit tests (`crate/src/bouncers.rs`, module `review_tests`):
  - 40,000 adversarial record lists (n 0..700, 5 generators incl. 2^32-aliased third differences, random keys)
    + pure quadratic n=0..199: `find_progressions == find_progressions_ref`.
  - 60,000 hinted vs unhinted greedy splits on bouncer-like record tapes (lengths L0+r), panics compared: equal.
- Base vs candidate runtime fuzz (`cmp1.sh`, `fuzz.sh`, `run2.sh`, log `fuzz.log`): random 3/4/5/7-state machines +
  shard machines (s0500+), grids of time/space limits (1..1e8, 1..262144), --max-candidates, --cycle-limit,
  --triples/--split variants, --cycle-factor, --max-record-mb 1..3, BOUNCER7_CHECKENUM=1 runs.
- `s3x.sh`: 3,000 production S3 bouncer7 inputs from shards s0500-s0999 (900 DECIDED, 400 split_ok>1, 200 highest
  candidate counts, 100 RecordMemory, rest uniform) at S3 settings vs the production rows/certs.
- `in/s4x.in`: 40 S4 inputs (shards s0600-s0619 s4in) at S4 settings, base vs candidate.
- `ab/`, `ab.log`: `../base/abbench.sh` 5 repeats pair mode.

Results: see the final report in the workflow output (all PASS; ratios in `ab.log`).
Note: running without `--max-record-mb` at 250000/262144 OOMs the 8G scope for both binaries (O(span^2) records).
Stopped: cl_m7_1 (cycle-limit 1, 1000 m7 machines) killed after ~55 min CPU each, both binaries equally slow; remaining run2 variants not run.
