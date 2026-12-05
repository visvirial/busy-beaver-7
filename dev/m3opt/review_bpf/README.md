# review_bpf: adversarial review of m3opt/bpf (2026-12-04)

Candidate: ../bpf/src/bpf.c (bin/cand, rebuilt here from source = sha256 624689bc..., byte-identical to ../bpf/bin/bpf;
`patch -p1` of bpf.patch onto bpf.orig.c reproduces src/bpf.c). Baseline: ../base/bin/bpf (0a7f9767..., production).

Tests (all at nice 19, memory-capped scope, <= 2 threads). Results: results.tsv, outputs in out/.
- cmp.sh: base vs cand, timing columns blanked (../base/norm.sh); cand alternately --threads 1/2.
- 3000 random S3 inputs from 60 shards in s0400..s0999 (in/s3rand.in): cand --first vs production bpf.tsv.gz rows; full count vs base.
- 300 random S4 inputs from shards s0022..s0050 (in/s4rand.in): cand --first vs production rows.
- sweep1.sh: 25 limit configs (TL 1..4e6, space 1,2,8,9,15,16,17,63,65,127,129,255,257,513,777,1000,1024,2048,2049,4096,65536,
  max-record-mb 1, --first, --check, --nomacro, --first --check) on 12000 random TMs (gen/gen.py: 7-state 1 halt, no halt,
  2-5 states, random halts) + 1500 real S3 holdouts.
- sweep2.sh: 187 time limits (3,000,000..3,000,149 consecutive, 30 random, 2^20, 2^21, 2^25, 2^26 and +1) on 40 bouncers + 20 counter-like machines.
- hashcmp.sh: instrumented copies (hash/) print an FNV hash of the full record list (steps, state, dir) per machine: S3 1500 real, 12000 random, S4 300.
- 32/64-bit count path: TL 2^31-1, 2^31, 2^33+5 on 2000 OutOfSpace machines with 256M candidates in total.
- abbench (../base/abbench.sh, pair mode, 7 repeats, --icount): abbench/summary.txt.
