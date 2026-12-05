# m3opt/final: integration of the accepted tracks (bpf, b7sim, b7enum)

All three tracks were ACCEPTED by their reviewers and are integrated here. See ../REPORT.md for the full report.

## Contents
- `src/bpf.c` = bpf track source unchanged (`../bpf/src/bpf.c`); `bin/bpf` (gcc -O3 -march=x86-64-v3 -pthread), sha256 624689bc...
- `merge/b7/` = bouncer7 crate: base + b7sim (bit-packed record detection with macro steps, records stored only bit-packed,
  lazy `Sym` tape, `.cargo/config.toml` loop alignment) + b7enum (closed-form lazy find_progressions, lcp2/lcp3, LcpIndex hints,
  symbolic cycle-check fast path, self-check env BOUNCER7_CHECKENUM). Conflict resolution: the `Record` type of b7sim
  (`len`, `bits: Box<[u64]>` filled directly from the bit tape, lazy `tape()`) replaces b7enum's lazy `OnceCell` packing;
  b7enum's `pack_bits` is kept only for unit tests; split code reads `records[i].len` / `.sym(i)` / `.tape()`.
  `bin/bouncer7` = `cargo +nightly build --release` (nightly-2026-11-26), sha256 3a8290d0...
- `bpf_final.patch`, `bouncer7_final.patch`: patches against `$WORK/pubrepo-bouncers/tools/bouncers/` (apply with `patch -p1`
  in that directory). Verified (scratch dir `vfy/`, since removed): applied to a fresh copy, `build.sh`-equivalent build gives the same bpf sha256 and a
  bouncer7 identical to `bin/bouncer7` after `objcopy --strip-all --remove-section=.note.gnu.build-id`.
- `runs/check-full.log`: `base/check.sh bin/bpf bin/bouncer7 full` = ALL PASS (outputs removed after the check).
- `rt/`: reviewers' reproducers re-run on the final binaries (logs `*.log`; `cmp1.sh` = base vs final, normalized tsv + certs).
- `runs/ab-*`: abbench (pair mode) final vs baseline; `runs/abcyc-*`: cycle-heavy S3 set.

Resources: <= 2 threads, nice 19, systemd scopes with MemoryMax=8G MemorySwapMax=0; no other machines; production untouched.
A reboot at ~22:26 interrupted the test chain in `rt/t5_misc.sh`; it was resumed with `rt/all2.sh` (`t5b_rest.sh`, `t34_s3prod.sh`).
Scratch outputs (rt/o, check outputs, cargo target/, vfy/) were deleted after the runs; logs are kept.
