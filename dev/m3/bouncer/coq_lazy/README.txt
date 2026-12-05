M3 bouncer: measurement of two cheap Coq routes (2026-12-01)
Inputs: the decided certificates in measure/ (S1 36 / S2 299 / S3 563) and 90 altered certificates (NEG).
Checker: Bouncers72.verify_bouncer (m3/coq/build, Basic72.v), i.e. meithecatte's Bouncers.v (byte-identical to busycoq/verify/Bouncers.v)
instantiated with BB72. Rocq 8.20.1.

(1) lazy/  prove verify_bouncer ... = true with `lazy. reflexivity. Qed.`
  gen_one.py      one cert line -> one file per machine (numbers as N literals -> N.to_nat). The 4th argument selects lazy|cbv.
  run_one.sh      runs coqc and prints eval / Qed time and peak RSS on one line.
  s3_sorted.certs the 563 S3 certificates sorted by n0 ascending. rNNN.v = line NNN of it.
  results_host_c.tsv host_c (3 parallel, 8G scope each). results_host_b.tsv host_b (r125-r240, 28-40G scope). host_b_logs/.
  summary_lazy.txt output of analyze_lazy.py (table of 31 machines + least-squares fit).
  pa001.v/.log    Print Assumptions: only functional_extensionality_dep.
  c001.v          the same smallest certificate (n0=4465) with cbv -> timeout at 1200 seconds (lazy takes 0.14 seconds). cbv_c001.tsv.

(2) extract/  OCaml extraction of verify_bouncer (Peano nat; same approach as busycoq/verify/Extraction.v)
  Extraction72.v  extracts vb s d n0 n1 sp sh := verify_bouncer (TM_from_str s) d n0 n1 sp sh -> bext.ml
  main.ml         driver that reads the bouncer7 --certs format, converts with nat_of_int and calls vb. bverify = executable.
  uint63.ml       stand-in Uint63 for the HashConcat constants (not called from verify_bouncer).
  alljobs.tsv     988 jobs (NEG 90, S1 36, S2 299, S3 563).
  results_all.tsv first full run, mixed host_b+host_c. results_host_c_merged.tsv = times retaken on host_c only (all 988 jobs).
  summary_ext_host_c.txt  output of analyze_ext.py results_host_c_merged.tsv.
  Running needs ulimit -s unlimited (or a large stack) and OCAMLRUNPARAM=l=4G (not tail-recursive).

(2') extract_int/  variant of the same extracted with ExtrOcamlNatInt (nat -> OCaml int)
  build.sh, run_all.sh (sequential, up to 902 jobs: results_int_seq.tsv), run_rest.sh (remaining 86 jobs, 3 parallel: results_int_rest.tsv)
  compare.py      agreement and time comparison with the Peano version -> compare.txt

Results (summary)
  lazy: all 31 machines (n0 4.5e3-2.5e6, split 1-5, shift 4-712) Qed succeeds. eval ≈ Qed ≈ 1.2e-4 s × n0 (log-log slope 1.16),
        peak RSS ≈ 15 MB / 1e3 n0 (r240: 709 seconds, 38.5 GB at n0=2.5e6). cbv does not finish in 1200 seconds even at n0=4465.
        Trusted base: Coq kernel + functional_extensionality_dep (Print Assumptions).
  Extraction (Peano): 988/988 as expected (S1/S2/S3 all true, NEG 90 all false). S3 average 20.5 seconds/machine (host_c),
        p50 4.8, p99 212, max 252 seconds, max RSS 5.9 GB.
  Extraction (int): 988/988 agree with the Peano version. Small certificates are 2-4x faster but large S3 ones are not faster (average 22.0 seconds).
        Not adopted, since the realization of ExtrOcamlNatInt (nat -> 63-bit int; values here are < 2^31) would be added to the trusted base.
  Note on NEG: 19 of the 30 n0+1 alterations are valid certificates according to certsim, but verify_bouncer says false (only incompleteness, not a soundness problem).
