# m3opt/b7sim: faster concrete simulation for bouncer7 (2026-12-04)

Track "b7sim": speed up bouncer7's record-detection run and record copying. Decisions and outputs are unchanged.

## Files
- `b7sim.patch`: patch against `../base/src/bouncer7` (= production sources, split patch applied). Apply it with `patch -p1` inside a copy of the crate. It touches
  `src/bouncers.rs` and adds `.cargo/config.toml`.
- `bouncer7/`: the patched crate. `orig/` is the unmodified copy the patch is made from. Build it with `cargo +nightly build --release` (nightly-2026-11-26 only).
- `bin/bouncer7.v6`: the final binary. v1-v5 are intermediate builds; `v5al` is the same as v5 but built with loop alignment.
- `newsim.rs`: the new RecordDetect/Record code that is spliced into bouncers.rs. `ic.sh`: callgrind Ir on `bench/ic_b7s{3,4}`. `prof/`: callgrind outputs. `runs/`: check and abbench outputs.

## Changes (all in `bouncers.rs`; `find_progressions`, split logic and the cycle check are unchanged)
1. **Bit-packed tape + bpf-style macro steps** (`RecordDetect`). Cell i is bit i&7 of byte `TOFF + i/8`. An aligned 8-cell window is crossed with one
   table lookup only when 8b > left and 8b+8 <= right. Then both exit cells are inside [left, right], so no record event can happen inside the step. The guard is one
   wrapping compare on the byte index, and it is recomputed only at record events. The step must also fit in the time limit: the fast loop runs only while
   steps + 500 <= limit, and the slow path checks steps + n <= limit exactly. Entries that halt inside the window or stay more than 500 steps (`MACRO_CAP`) are invalid
   and fall back to single steps. Everything else single-steps with exactly the upstream code. That includes `steps += 1` before the OOS check, Halted,
   the `wrapping_sub` move below cell 0 that gives a final fake R record followed by OutOfSpace, and a head at space_limit.
2. **Lazy macro table**: 0 = not computed, 1 = invalid. The packed entry is `h' | st'<<11 | w'<<14 | exitR<<22 | n<<23`, so the next index is `(e & 0x3807) | w<<3`.
   Because the table is built lazily, small limits (e_up/e_mid) cost little.
3. **Latency-shortened fast loop**: the bytes b-1, b and b+1 are kept in registers. The next window byte is a register move on the (predicted) exit direction, and
   only the far neighbour is loaded. This takes the tape load off the dependency chain: the loop runs about 1.5x faster than the plain bpf-style loop.
4. **Loop alignment**: `.cargo/config.toml` sets `-C llvm-args=-align-loops=64`. The same loop code was measured about 15% slower when it was misaligned (v5 vs v5al).
   This only changes code layout. A `RUSTFLAGS` environment variable would override the setting.
5. **Records keep only the bit-packed tape** (`bits: Box<[u64]>`, `len`). The `Sym` tape is built lazily (`Record::tape()`, `OnceCell`), only for
   records used by a split that succeeds, or by dp/slow split. `pack_bits` is gone: a record is a shifted word copy from the bit tape, masked
   past `len`. `record_bytes` still adds `len` (1 byte/cell, as before), so RecordMemory triggers at the same record. Peak RSS on s4_b7 fell from 4690 MB to 839 MB.

## Results
- `check.sh - bin/bouncer7.v6 full`: **ALL PASS** (s3_b7, s4_b7, e_up_b7, e_mid_b7, e_halt_b7; `runs/check-v6-full`).
  user time vs baseline: s3_b7 0.673, s4_b7 0.513, e_up 0.40, e_mid 0.32, e_halt 0.59.
- abbench and icount: see `runs/ab-base-v6` (summary in the final report).
- After this change, find_progressions is 84-88% of the remaining bouncer7 instructions (callgrind on the full b7s3/b7s4 bench, `prof/v4.*`). The
  simulation is now a few percent. Further gains come from the closed-form find_progressions track, and this patch stacks with it: no shared code
  apart from the `Record` field accesses (`.len`, `.tape()`).

## Risks / notes
- `unsafe` is used only in the fast loop (unchecked tape and table indexing). The bounds are argued in the SAFETY comment: guard range plus `TOFF` padding.
- The Record field changes (`tape` becomes `tape()`/`len`, `bits` becomes a boxed slice) will conflict textually with other patches that touch `split_tapes*`. Merge by hand.

## A/B (abbench, 5 paired repeats, `runs/ab-base-v6`) and instruction counts
| part | median B/A time | spread | callgrind Ir B/A |
|---|---:|---|---:|
| b7s3 (30 machines) | 0.595 | 0.550-0.655 | 0.372 (ic_b7s3) |
| b7s4 (8 machines) | 0.441 | 0.402-0.492 | 0.125 (ic_b7s4) |
Production-weighted B/A = 0.510. Final binary: `bin/bouncer7` (= v6).
