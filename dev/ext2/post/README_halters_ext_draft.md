## Long halters: `halters_ext.tsv` (2^30 < steps <= 2^34, sampled machines)

`halters_ext.tsv` lists 5,841 more halting holdouts, found by a separate search that ran the same decider (`gpulin`)
up to 2^34 = 1.72e10 steps on samples of the machines the main scan left `UNKNOWN`
(table generated on 2026-12-05). Same columns as `halters.tsv`; `source` is `ext:U`, `ext:U2`, `ext:N` or several (see below).

- Searched: 1,746,757 distinct machines of the 12,367,591 `UNKNOWN` machines of the main scan, in three parts.
  Result: 5,841 halt, 1,713,355 stay undecided at 2^34 steps (or are proven non-halting, see part U2),
  27,561 exceed the tape span limit (`OUT`).
  - Part U (`ext:U`): 163,840 machines drawn uniformly at random. 574 of them halt.
  - Part U2 (`ext:U2`, 2026-12-05): 655,360 machines drawn uniformly at random without replacement from the
    `UNKNOWN` machines not in part U (Python `random.Random('bb7-m2ext2-20261204').sample(sorted(UNKNOWN - U), 655360)`).
    Chi-square of the 10-character prefix counts: 198.7 on 187 degrees of freedom against `UNKNOWN - U`
    (p = 0.27), 197.7 on 187 for parts U and U2 together against `UNKNOWN` (p = 0.28).
    585,483 were run on the GPU; 52,482 were already in part N and keep their part-N result;
    17,395 are proven non-halting by the bouncer stage S3 and count as non-halting without simulation.
    2,301 of them halt (10,019 `OUT`); 2,129 of these halters are new (not in part N).
  - Part N (`ext:N`): 983,040 machines that are **not** a uniform sample (921,600 in the table of 2026-12-04; the
    host_a part of N ran on until 2026-12-04 15:52 and added 61,440). Their shuffle used a degenerate random
    source, so they cluster in a few prefix ranges of the sorted list (chi-square of the prefix counts about 2.2e6 on
    187 degrees of freedom). 3,145 of them halt. These halters are valid, but part N is not used for the estimate below.
- Every halter was re-simulated by `tools/hcanon.c`: `step_check` is `ok` for 5,841 of 5,841.
  0 appear in the public halter lists or on the wiki (`known = yes`), checked as for `halters.tsv` below.
- They halt at 1.07e+09 to 1.72e+10 steps, with sigma up to 478,605. By step range (1.07e9, 2e9], (2e9, 4e9],
  (4e9, 8e9], (8e9, 1.72e10]: 557, 479, 896, 3,909. In parts U and U2 alone: 304, 258, 443, 1,870.
- Halter rate in parts U and U2 together (819,200 machines, a uniform sample of `UNKNOWN`): 0.351%
  (95% Wilson interval 0.338% to 0.364%). Extrapolated to all 12,367,591 `UNKNOWN` machines, about
  **43,400 (41,800 to 45,000) machines of the holdout list halt between 2^30 and 2^34 steps**.
  This is an estimate; only the 5,841 machines in the table were actually found.
  (Part U was drawn from the main-scan `UNKNOWN` set before 20,715 re-run machines were added to it; a stratified
  estimate that accounts for this is in the summary and differs by far less than the interval width.)
- The counts grow with the step range, so many more halters probably remain beyond 2^34 steps.
- History: 2026-12-02: 831 halters, first 245,376 machines called uniform (wrong); 2026-12-04: 3,302 halters,
  estimate from part U only (about 43,300, 39,900 to 47,000); 2026-12-05: part U2 added, estimate from parts U and U2.
  Rows of the earlier tables are unchanged except `source`.
