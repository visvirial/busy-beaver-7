M3 GPU study Task A: breakdown of bouncer7 CPU time, and the parts a GPU could change (2026-12-01)

Layout
  analysis/time_share.py  aggregates the time in measure/results/S{2,3}_all.tsv by result/reason/failure stage/class -> time_share_S{2,3}.md
  analysis/early.py       steps needed for decided machines (n0 + cycle), and evaluation of concrete prefilters using S1/S2 features (at 1e7 steps) -> early_out.md
  analysis/savings.py     savings curves of a prefilter (drop x% of undecided after N steps). cheap-first / random / dear-first × CPU/GPU -> savings_out.md
  analysis/prof.py        weights the 200-machine sample of the instrumented bouncer7 and splits the time into sim / record copy / progression search / split / symbolic cycle -> prof_out.md
  analysis/capcmp.py      comparison with the same sample run with --max-candidates 1000 / 10000 -> capcmp_out.md (per class: capclass_out.md)
  bouncer7prof/           a copy of port/bouncer7 with only timers added (algorithm unchanged; results match S3 on 200/200 machines).
                          Appends t_sim t_rec t_prog t_split t_cycle rec_bytes max_span n_split n_cycle cycle_steps_total to the end of the output TSV.
  prof/sample200.txt      split by S3 time into 4 strata ([0,0.5) [0.5,2) [2,10) [10,inf) s), 50 machines each (seed 20261201). Population sizes in strata.tsv.
  prof/prof_S3*.tsv       S3 setting (1e8 / 262144 / 512 MB) on host_c, 2 threads. No cap 604 s wall, cap 10000 67 s, cap 1000 38 s.

Key points
  - 96% of the S3 CPU time (22,190 core-s / 19,570 machines) is spent on UNDECIDED:OutOfTime machines. DECIDED is only 1.2%.
  - Breakdown (weighted): split_tapes 58%, progression search 16%, concrete simulation 23%, record copy 1.6%, symbolic cycle 0.9%.
    splitfail machines try split on a median of 390,000 progression candidates per machine and all fail (mostly B1 bells).
  - Decided machines succeed at candidate p50=1, p90=151. With --max-candidates 10000 the CPU is 0.365x (loss of 6/563 S3-decided),
    with 1000 it is 0.328x (loss 18/563). After that, simulation takes 66-74%.
  - Non-bouncers that are cheap to recognize (F/E: span growth exponent < 0.3) were already cheap machines at 0.28 s/machine; dropping them saves only 7-10% (~26% after the cap).
