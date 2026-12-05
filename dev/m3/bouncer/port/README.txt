bouncer7: 7-state port of meithecatte's beaver bouncers decider (busycoq/beaver/src/decider/bouncers.rs) (2026-12-01)

Layout
  bouncer7/          the port (Rust crate). src/bouncers.rs = upstream bouncers.rs, src/turing.rs = 7-state TM + string parser,
                     src/main.rs = batch CLI.
  upstream_ref/      copy of upstream beaver for comparison (busycoq 608ee6cb). Only `beaver bstr < tms.txt` added to main.rs.
  tests/             data and results of the known-answer tests. tests/coq/ = certificates checked in Coq (Bouncers72.verify_bouncer from Basic72, lazy).
  run_tests.sh       the set of fast known-answer tests (host_c 4 threads, about 10 seconds).

Build (host_c; always inside a memory-capped scope)
  cd bouncer7
  systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0 env CARGO_BUILD_JOBS=4 cargo build --release -j 4
  Binary: bouncer7/target/release/bouncer7  (also runs as is on host_b with glibc 2.43)
  Unit tests: cargo test --release -j 2 -- --test-threads 2  (6 tests)

Usage
  bouncer7 [options] INPUT [OUTPUT.tsv]     (INPUT is one TM per line, standard format, 1 to 7 groups, '---' = undefined, Z/H also halt)
    --time-limit N     number of concrete simulation steps (default 250000 = upstream TIME_LIMIT)
    --space-limit N    tape buffer (default 1024 = upstream SPACE_LIMIT)
    --cycle-limit N    budget for one symbolic cycle (default = time-limit; upstream uses the same constant)
    --max-record-mb N  cap on the total size of record tapes (records use O(span^2) memory; beyond the cap, stops with RecordMemory).
                       Always set it with large time-limits (256 is enough for 1e7; 61 of 19570 machines exceed the cap).
    --threads N, --certs FILE, --upstream (= 1024/250000)
    Extensions (the defaults behave like upstream): --triples first|last|both, --split greedy|dp|both, --cycle-factor X, --max-candidates N
  Output TSV columns: tm result(DECIDED/UNDECIDED/HALT/ERROR) dir n0 n1 split shifts reason state period triple_off split_algo
              nsplit nshift cycle_base_steps records sim_steps candidates split_ok time_s
  One --certs line: `tm dir n0 n1 [(w, r); ...] [(k, n); ...]`
     = Coq `verify_bouncer tm d n0 n1 split shifts` (Bouncers.v: d : dir, n0 n1 : nat, split shifts : list (nat * nat))
     Can be converted to a Coq file with tests/coq/gen_coq.py certs out.v [max_n0] (the TM is padded to 7 groups with '------').

Known-answer test results (2026-12-01)
  (1) BB5: on 971 known bouncers, 200k random machines, and 2M random machines (big5), the certificates
      (dir, n0, n1, split, shifts) and failure reasons all match the output of unmodified upstream. Coq: all 64 BB5 certificates (padded to 7 states) Qed.
      40 random BB6 certificates also Qed (Check7R6.v).
  (2) Non-bouncers: residual F1 3356 machines, A_TC 47, C1 2966, E1/E2, Z_bounded: 0 DECIDED at 1e7.
  (3) Halting: none of the 107 M2 halters (1e7, 1e8), the 300 + 3008 BB5/BB6 champion-type machines, or the 735k halting BB5 random machines
      becomes DECIDED.
  (4) 7 states: 4 of 100 machines in the B1 sample DECIDED at 1e7. One of them, with n0=44648, Qed in Coq (lazy)
      (1.9 s, RSS 1.0 GB, Check7B1.v). Over all 19570 residual machines: 299 (1.5%) at 1e7, B1 4.8%, B2 19.1%.

Build reproducibility and the binary used in production (added the evening of 2026-12-01, review C4)
  - On host_c, the stable rustc 1.100.0 makes LLVM SIGSEGV in the release build of this crate (reproducible). To rebuild, use
    `cargo +nightly-2026-11-26 (rustc 1.102.0-nightly 6c709eb42 2026-11-25, as embedded in production c2ecaa87; corrected 2026-12-04) build --release` (the nightly output matches the existing binary on all tests and on re-deciding 70 machines).
  - Existing unpatched binary: bouncer7/target/release/bouncer7 (sha256 e133c4e4c1312e92...).
  - The M3 production run (../../run/) distributes the split-patched ../../gpu/mapping/clean/target/release/bouncer7
    (sha256 c2ecaa87ca3576c2..., built with nightly). Its output was confirmed to be identical to the unpatched version on the following (../../run/tests_patched/):
    big5 2M machines (upstream setting, all match upstream beaver), BB5 halting 735,480 machines (S3 / 1e7 both-both, DECIDED 0),
    ch300 / champions 3008 / M2 halt 107 (DECIDED 0), 2,000 random residual machines (S3, all columns and certificates match), 64 S4-filter machines (S4, all columns match).
