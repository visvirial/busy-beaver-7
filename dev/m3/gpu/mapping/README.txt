m3/gpu/mapping (2026-12-01): measurements and patches for studying how to put bouncer7 on the GPU. File index only.
  prof/            a copy of bouncer7 with section timers (t_sim/t_enum/t_split/t_cycle) and split operation counters (PROFSPLIT=1) added
  fast/            prof + a prototype split speed-up (for measurement)
  clean/           port/bouncer7 + only the split speed-up (= split_bits.patch). clean/target/release/bouncer7 is built with nightly
                   (the stable rustc 1.100 on host_c hits SIGSEGV building this crate; nightly works)
  split_bits.patch diff against port/bouncer7/src/bouncers.rs: Record carries a bit-packed tape, and the greedy split_tapes is
                   replaced by split_tapes_bits, a bit-parallel exactly equivalent version (BOUNCER7_SLOWSPLIT=1 gives the original code)
  prof_sample.txt  400 random machines from S3_all (seed 20261201). prof_S3.tsv = original code, bits_S3.tsv/clean_S3.tsv = patched version
  dec563*.{tsv,certs}  the 563 machines decided in S3, rerun with the patched version → byte-identical to measure/results/S3_decided.certs
  h1/h2*           standalone measurements of 2 machines where split is heavy. ana_prof.py / scen2.py = aggregation
