# m3opt2/cycalgo: memoization in the symbolic cycle check of bouncer7

The patch is `cycalgo.patch`, made against `tools/bouncers` at a742cf7c. It only changes `bouncer7/src/bouncers.rs`, and
`git apply --check` passes on a742cf7c. The crate is `b7ca/`, the unchanged copy is `orig/`, and the binary is
`bin/bouncer7.ca4` (host_a). `build.sh CRATE NAME` builds on host_a with 1 job. It uses the base toolchain copy and the
vendored crates.

## Idea
On cycle-heavy machines, almost all checks fail, and every candidate of a machine re-simulates the same local pieces of
the computation, within one check and across checks. Measurement (`meas/`, icS3):
- 85-99% of shift rules repeat an earlier shift rule exactly (same state and repeater, same visited wall cells). Only
  75-148 distinct rules occur per machine, against about 106k-133k applications.
- 90-98% of the plain-run steps (`sym_run`) repeat an earlier run exactly, most of them from earlier checks.

So `decide_bouncer` keeps one memo per machine (one TM), shared by all candidates. The memo has two parts.

1. **Shift-rule memo** (`ShiftMemo`, `MemoEntry`). A shift rule's in-slice run depends only on these inputs: the
   state; the direction, which fixes the start cell; the repeater cells; and the wall cells the run visits. If the run
   leaves through the far end of the wall, it also depends on the wall length. The run reads no other cell. The run
   determines everything the rule produces: the step count, the end state and exit, `tail_len`, the tail comparison
   (which only reads visited wall cells), and the written tail plus the new repeater.
   - An entry is reused only if the state, direction and repeater are equal, and the first `e` wall cells are plain and
     equal. If the stored run left through the far end, the wall must also be exactly `e` cells long.
   - On reuse, the budget is applied the same way as in the loop: it fails if and only if
     steps_taken + S > cycle_limit.
   - Then the same tape update runs as before (`apply_shift`, upstream code moved into a function, including the
     `align_segment_*` call), and the same `ShiftRule {tail_len, steps_taken}` is pushed.
   - Only runs that finish without hitting the budget are stored. Failing rules are stored as failures.
2. **Plain-run memo** (`PlainEntry`). A `sym_run` call that starts on a plain cell depends only on these inputs: the
   start state (the facing direction does not matter); the original cells of the contiguous range [lo, hi] it reads;
   and the kind of the stop cell, lo-1 or hi+1 (left tape end, right tape end, or a repeater).
   - The result (`Check` or `Slow`) is recomputed from the stored exit and the end state, using the same test as the
     loop. This test is why entries can be shared between candidates with a different (state, dir) target.
   - Runs that halt or hit the budget are not stored. The budget on reuse is the same as for shift rules. Cells, state,
     direction, position, `steps_taken` and `cycle_steps` are set to exactly what the loop leaves.
   - Lookup index: a hash of the state plus up to 8 plain cells on each side of the start cell. This hash only selects
     a bucket; an entry is used only after a full comparison of all its cells.

Limits: 2^25 stored cells per memo part per machine. Buckets hold 64 entries (shift rules) and 1024 entries (plain
runs); when a plain-run bucket is full, the least recently used entry is replaced. These limits only affect speed.

Decisions, candidate order and limits accounting are unchanged. The outputs are the same by construction, and the
checks below confirm it.

Diagnostic environment variables (off by default):
- `BOUNCER7_MEMOCHECK=1`: simulates every rule and run anyway and asserts that every memo hit gives the identical
  result.
- `BOUNCER7_NOMEMO=1`: turns the memo off.
- `BOUNCER7_MEMOSTAT=1`: prints memo statistics per machine.
- `BOUNCER7_PWIN` and `BOUNCER7_PBUCKET`: tuning knobs.
- `BOUNCER7_CHECKENUM=1`: as before, compares every candidate's check against the slow path, which has no memo.

## Equivalence evidence (bin/bouncer7.ca4, host_a, 1 thread)
- **`base/check2.sh full`: ALL PASS** (`runs/check2-full-bouncer7.ca4/`).
  - c3_cyc: 50.2 s, against 142.8 s for a742cf7c and 432.2 s for the production binary.
  - c4_cyc: 38.7 s, against 54.4 s and 522.8 s.
- **Round-1 `r1harness/check.sh - ca4 full`: ALL PASS.** It covers s3_b7 (1200), s4_b7 (424), e_up_b7 (4202),
  e_mid_b7 (400) and e_halt_b7 (107); see `runs/check-full-bouncer7.ca4/`. bpf is unchanged and was skipped.
- **`BOUNCER7_MEMOCHECK=1`**, which re-simulates and asserts on every hit: no mismatch on any machine.
  - Sets: c3_cyc, c4_cyc, all five round-1 b7 sets, and bench2 cycS3, cycS4, uniS3 and uniS4.
  - Hits verified: 14.9M shift-rule hits and 18.6M plain-run hits in total.
  - Outputs are byte-identical to expected (`runs/memocheck-bouncer7.ca4/`).
- **`BOUNCER7_CHECKENUM=1`** (memo path compared with the no-memo slow path for every candidate) on q3_cyc and c4_cyc:
  no mismatch, and outputs are identical (`runs/checkenum-bouncer7.ca4/`).

## Speed
`base/abbench2.sh bin/bouncer7.cur(a742cf7c) bin/bouncer7.ca4 5 --alt --icount` was run on host_a with 1 thread while
production S4 and other agents shared the machine (`runs/ab2-cur-ca4.log`, `runs/ab2-cur-ca4/`). A and B outputs were
identical in every repeat.

| part | A min s | B min s | median B/A | repeats |
|---|---:|---:|---:|---|
| cycS3 | 161.6 | 33.5 | **0.207** | 0.207 0.207 0.214 0.207 0.215 |
| cycS4 | 21.1 | 12.3 | **0.583** | 0.586 0.583 0.583 0.593 0.581 |
| uniS3 | 22.9 | 21.6 | 0.950 | 0.941 0.940 0.960 0.950 0.964 |
| uniS4 | 34.3 | 34.0 | 0.993 | 0.993 0.994 0.992 0.984 1.002 |
| **production-weighted** | | | **0.568** | |

Instruction counts (callgrind): icS3 0.339 (126.6 G -> 42.9 G Ir) and icS4 0.812.

Other evidence:
- check2 full: c3_cyc 0.35x and c4_cyc 0.71x the time of a742cf7c.
- Round-1 full sets: s3_b7 66.4 s, s4_b7 228.2 s.
- Peak RSS is about the same: c3_cyc 103 MB, c4_cyc 299 MB.
- Estimated S3 total: about 0.170 -> about 0.08 of the old production time. This is from the weights: cycle-heavy
  strata x0.21, rest x0.95.

Overflow-checks and debug-assertions build of the same source (`bin/bouncer7.ca4ovf`, `queue2.sh`): check2 full and
round-1 check full are both ALL PASS, with no panic (`runs/check2-full-ca4ovf/`, `runs/check-full-ca4ovf/`).

## Remaining profile (callgrind, icS3, ca2 ≈ ca4 minus the bucket tuning)
The largest remaining part is `apply_shift`, at about 25% of instructions. Almost all of it is `align_segment_*`:
after each shift rule the repeater is scanned and rotated across long runs of copies of its own pattern (memmove of
16-byte segments). These cells lie outside the visited range, so the memo cannot skip this work. The compact tape
representation (idea 1) or writing the known pattern instead of `rotate` would address it.

## Files
- `cycalgo.patch`: the patch.
- `b7ca/`: the crate.
- `bin/` (host_a): the binaries.
- `queue1.sh`: the verification queue.
- `runs/`: check, memocheck, checkenum and A/B outputs.
- `prof/` (host_a): callgrind outputs.
- `meas/`: the measurement build (hash-based repeat statistics).
