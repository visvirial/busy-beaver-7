# m3opt/base: baseline, equivalence harness and profile for bpf / bouncer7 (2026-12-04)

Everything that later optimization work checks itself against. Read-only references; do not edit `bin/`, `src/`, `corpus/`.

## Binaries (`bin/`)
| file | what | check |
|---|---|---|
| `bpf` | `gcc -O3 -march=x86-64-v3 -pthread` of `src/bpf.c` (copy of `gpu/proto/bpf.c`) | sha256 `0a7f9767…` = production |
| `bouncer7` | copy of the production binary `gpu/mapping/clean/target/release/bouncer7` | sha256 `c2ecaa87…` |
| `bouncer7.rebuilt` | `cargo +nightly build --release --locked` of `src/bouncer7/` (= `mapping/clean`, split patch applied; `+nightly` = rustc 1.102.0-nightly 6c709eb42 2026-11-25 = nightly-2026-11-26) | after `objcopy --strip-all --remove-section=.note.gnu.build-id`, byte-identical to production |

Build candidates the same way: `cargo +nightly build --release` (stable 1.100 SIGSEGVs). `src/rust-toolchain.toml.ref` is the pubrepo pin (kept out of the crate dir so rustup does not try to download a toolchain).

## Corpus (`corpus/`, made by `make_corpus.py`, seed fixed)
Expected outputs `corpus/expected/<set>.{tsv,certs,time}` were produced by `mkexpected.sh` with `bin/bpf` + `bin/bouncer7` (1.20 core-h in total).
Cross-checked: every non-timing column and every certificate of s3_b7 / s4_b7 / s3_bpf / s4_bpf equals the production rows (results/s0004..s0013 s3, s0000..s0003 s4).

| set | tool | settings | n | content |
|---|---|---|---:|---|
| s3_bpf / s3_bpfall | bpf | S3 `--first` / S3 full count | 2000 | shards s0004..s0013: 1,100 bouncer7 survivors + 900 dropped |
| s3_b7 | bouncer7 | S3 | 1200 | 200 DECIDED, 800 OutOfTime, 100 RecordMemory (strata from production), 100 bpf-dropped (80 OOT + 20 RM) |
| s4_bpf | bpf | S4 `--first` | 504 | s4_b7 + 80 S4-dropped |
| s4_b7 | bouncer7 | S4 `--max-candidates 100` | 424 | all 324 pilot-decided (certificates) + 70 OutOfTime + 30 RecordMemory |
| q3_* / q4_* | | as above | 226/76, 21/11 | quick subsets (cheapest machines of each stratum) |
| e_up_{bpf,bpffirst,b7} | both | upstream 250000/1024 | 4202 | BB5 known bouncers 971, 107 halting BB7, 77 hard BB5, 9 big5 OutOfSpace mismatch cases, ch40, 2000 rand5, 1000 rand6 → 1140 Halted, 86-2186 OutOfSpace, 2684 DECIDED |
| e_mid_* | both | 1e7 / 4096 / 16 MB | 400 | S3 machines at small limits: OutOfSpace 208, OOT, 5 DECIDED |
| e_halt_* | both | S3 | 107 | halting BB7 machines (none halts within 1e8 → OutOfTime) |

`corpus/strata.tsv` lists the stratum of every machine; `corpus/prod/` has the production rows.

## Harness
- `check.sh CAND_BPF CAND_B7 [quick|full] [SET...]` — runs the sets (2 threads, nice 19, scope MemoryMax=8G, MemorySwapMax=0) and compares with
  `norm.sh` (blanks ONLY timing columns: bpf `t_sim`,`t_enum` (cols 6,7; col 9 `t_forward` with --check); bouncer7 `time_s` (col 20)); `# params`/header
  lines are compared too; certificates byte-for-byte. `-` skips a tool. quick ≈ 2 min wall, full ≈ 36 min wall (~1.2 core-h).
  Self-tests: `runs/selftest-quick` (bouncer7.rebuilt: ALL PASS), `runs/selftest-neg` (`tests/mut_*.sh` corrupt one value: detected).
- `abbench.sh A_BPF A_B7 B_BPF B_B7 [REPEATS] [--alt] [--icount] [--parts ...]` — A/B on `bench/` (made by `make_bench.py`, shards disjoint from the corpus,
  uniform samples of what each tool sees in production, mean within 10% of the population): b7s3 30 machines (27 OOT/1 RM/2 DEC, ~38 s),
  b7s4 8 (~50 s), bpfs3 300 (~17 s), bpfs4 40 (~14 s). Default "pair" mode runs A and B concurrently (same load); reports median B/A of user+sys
  and a production-weighted ratio. `--icount`: callgrind instruction counts on `bench/ic_*` (deterministic; valgrind 3.27 unpacked in `tools/vg`
  because perf_event_paranoid=4 forbids perf).
  **Noise warning**: A=B self-test (`runs/ab-selftest`) gave per-repeat ratios 0.69–1.11 on the loaded host_c; use ≥5 repeats and trust icount
  (A=B icount ratio 1.0000 ± 3e-8).

## Profile (baseline)
bouncer7, wall-time split by timers (`prof/`, timer-instrumented copy; t_sim excludes record creation):

| | sim steps | make_record (copy + pack_bits) | find_progressions enum | split | cycle check |
|---|---:|---:|---:|---:|---:|
| S3 corpus 1200, undecided | 26.4% | 14.6% | 50.1% | 7.9% | 0.0% |
| S3 corpus, DECIDED | 28.5% | 17.2% | 13.5% | 0.3% | 39.5% |
| S3 production-weighted (80/20) | ~27% | ~15% | ~43% | ~6% | ~8% |
| S3 bench 30 | 20.6% | 17.0% | 39.2% | 21.6% | 0.1% |
| S4 bench 8 | 33.5% | 19.7% | 45.4% | 0.0% | 0.0% |

Callgrind (instructions): S3 — find_progressions iterator chain ~29%, `Configuration::step` + enum_map lookups ~30%, `pack_bits` 17%;
S4 — step loop ~55%, make_record 11%, pack_bits 9.5%.

bpf (callgrind, 30 S3 machines, `-g` copy in `prof/bpf`): macro loop 93% of instructions (~16 instr/macro step, ~16 TM steps per macro
step); hottest lines: table lookup `tbl[(st<<11)|(tape[b]<<3)|(pos&7)]` 22%, window guard `pos<SPACE_LIMIT && base>left && base+8<=right` 16%,
validity/time check 10%, index computation 9%, writes 18%; single-step fallback ~9%; closed-form enum ~4%; table build <0.5% (but dominant at
upstream limits: e_up_bpf is 5x slower than bouncer7).

## Optimization ideas (ranked by expected gain; all must stay exactly equivalent)
1. bouncer7: closed-form find_progressions (port bpf `count_fast`), then for each hit (k, residue) run the original forward scan on that
   residue only to get the exact (start, k, count); yield in the original order (k ascending, residue ascending), lazily (max_candidates /
   early DECIDED). Removes ~40-48% of bouncer7 time.
2. bouncer7: bpf's macro-step simulation (8-cell table) for record detection (~9x faster steps); keep the wrapping_sub fake-R record on OutOfSpace
   (bpf differs there: it calls it L). ~25-30% of time → ~3%.
3. bouncer7: stop copying every record tape. Pass 1 records only (steps, state, dir, span) (record_bytes = Σ span is exact); enumerate
   candidates; pass 2 re-simulates (macro) and snapshots only the records used by candidate triples (fallback: bit-packed-only capture for
   machines with very many candidates; materialize Sym slices only for successful splits). Removes the 15-20% make_record cost and cuts S4
   RSS from ~2.5 GB to MBs (more S4 slots per host). Quick partial win: SIMD/word-wise pack_bits (9-17% of instructions).
   1+2+3 together: undecided bouncer7 ≈ bpf cost + split → expected 4-8x on S3, 5-10x on S4.
4. bouncer7 DECIDED: symbolic cycle check is ~40% of DECIDED time (~8% of S3 total): avoid per-step VecDeque<Segment> work for Sym runs.
5. bouncer7 split (S3 6-8%, heavy on machines with huge candidate counts): early-fail precheck (mapping/fast `lcp_bits` trick), reuse lcp
   between candidates sharing records.
6. bpf: shrink the critical table to 16-bit entries (w, st, dir, valid = 13 bits; n in a side table off the critical path) so it fits L1
   (57 KB → 28 KB); keep the current tape word in a register; replace the 3-part window guard by one unsigned range compare on the byte
   index updated only at record events. Expected 20-40% on bpf.
7. bpf: build the macro table lazily / per (state, window) on demand (matters only at small limits; <1% in production).
