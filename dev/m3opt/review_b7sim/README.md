# review_b7sim: adversarial review of m3opt/b7sim (2026-12-04)

Verdict: ACCEPT. No differences were found.

- Build: applied `b7sim/b7sim.patch` to a fresh copy of `base/src/bouncer7` (`crate/`). The sources are identical to `b7sim/bouncer7`. Built it with
  `cargo +nightly build --release`; the result is `b7cand`. After strip and removal of build-id it is byte-identical to `b7sim/bin/bouncer7` (cee970ab...).
- Code review: read the RecordDetect/Record changes line by line against `Configuration::step` and `next_record`. Checked: the guard
  (8b > left, 8b+8 <= right, r < space_limit), the time-limit fit (fast_end = limit-500, slow path steps+n <= limit), that halting or more than 500 steps inside a window falls back to
  single steps, the wrap below cell 0 giving an R record and then OOS, the head at space_limit, the SAFETY bounds (TOFF and +24 byte padding),
  record bit copy and mask, record_bytes accounting, sim_steps/records stats, and the lazy `tape()`. Found no semantic difference.
- tA: 3000 random S3 survivors from 150 random shards in s0100-s0999 (not in the corpus or bench). Ran the candidate only and compared it with the production
  rows (dec.tsv.gz) and certificates (dec.certs): every non-timing column and all 173 certificates are identical. Row order equals the input order.
- fuzz.sh: 400 machines (200 random 7-state + 200 shard machines) x 195 (time, space) combos, time in {1,2,499,500,501,502,999,1000,1001,5003,
  77777,250000,1e6} and space in {1,2,3,8,9,16,17,24,25,64,65,100,513,1024,4097}. Also 4 RecordMemory combos (1-3 MB) and 30 random limits.
  229/229 PASS (base vs candidate, tsv+certs). That is about 91,600 rows: DECIDED 18,452, Halted 8,866, OOS 32,300, OOT 30,813, RecordMemory 1,169.
- edge.sh: for every Halted or OOS row, reran with time limit T-1, T, T+1 (space 4097/1024/17): 1476 runs, 0 fails.
  BB5 champion (padded to 7 states) at time 47176869/70/71 and space 8191..24577: all PASS.
- tS4: 40 S4 inputs from shards s0300-s0998 at S4 settings: PASS (37 OOT, 3 RecordMemory).
- abbench (pair, 5 repeats, b7 parts, `ab/`): b7s3 median B/A 0.558, b7s4 0.431, weighted 0.488. icount ic_b7s3 0.372, ic_b7s4 0.125.
  A and B outputs agreed.
