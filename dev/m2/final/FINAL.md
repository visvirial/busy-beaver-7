# M2 final results (updated 2026-12-04. Public repo is at main 38fce28a. Branch bouncers-s3 9d9f3143 is waiting to be pushed)

## Scan (gpulin v4, 2^30 steps, OUT rerun with SPANMAX 2^20)
- All 12,662,080 machines (BB(7) holdout list)
- translated cycler (TC): 232,846 (1.839%)
- cycler: 292 (0.002%)
- Halting (HALT): 5,997 (0.047%) → halter table halters/halters.tsv: 6,009 machines (including those from the earlier random sample)
  - steps 1.797e+08 .. 3.915e+09, max sigma 748,588. Exact re-simulation mismatches 0, already in the public list/wiki 0
- Undecided (UNKNOWN): 12,367,591 (97.674%); still OUT 55,354
- Certificate check failures 0, halting step mismatches 0

## Coq (bitpack checker, pushed 791dcf3 to 38fce28a)
- TC 232,846 + CYCLER 292 = **all 233,138 lemmas proved**, 11,098 files, 0 failures, 0 TC.v fallbacks
- Axioms: only PrimInt63.{add,eqb,int,land,lsr,ltb,mul,sub} + Uint63.eqb_refl / eqb_correct
- The old TC.v format (105,985 lemmas) remains in the history up to 163e2d5
- GitHub Actions verify (recompiles all files) running: run 46774120210 → then the scheduled run on 38fce28a
- Details: $WORK/tools_bb7/coqopt/SWITCHOVER_RESULT.md

## M2-ext (2^30 < steps <= 2^34, sample from UNKNOWN) — finished (2026-12-04)
- Machines examined: 1,082,763 after deduplication → 3,302 halting, 1,062,001 undecided at 2^34, OUT 17,460
  - Part U (uniform, 163,840 machines from 2 Vast machines): 574 halting = 0.350% (95% Wilson 0.323-0.380%) → estimated about **43,300 (39,900-47,000)** machines over all of UNKNOWN
    - step bands (U only): (1.07e9,2e9] 66 / (2e9,4e9] 60 / (4e9,8e9] 83 / (8e9,1.72e10] 365
  - Part N (not uniform, host_a 512,000 + host_c 409,600 machines): 2,731 halting. Biased because of `shuf --random-source=<(yes …)` (host_a first batch χ² 1,015,593 / df 185). The halters themselves are valid but are not used for the estimate
  - 2,677 machines overlap between U and N (3 of them halting)
- All 3,302 machines re-simulated exactly: step_check ok 3,302/3,302, already in the public list/wiki 0
- steps 1.07e9 to 1.72e10, max sigma 478,605. Step bands (all): 251 / 224 / 456 / 2,371
- Public repo: halters/halters_ext.tsv updated to 3,302 machines (source column ext:U / ext:N), README estimate corrected to use U only (commits 5b58dbcd, 9d9f3143, waiting to be pushed)
- History: the 12/02 version had 245,376 machines → 831, and an estimate of 41,900 (39,100-44,800) described as a "uniform sample" (wrong, corrected 12/04)
- Work directory: $WORK/tools_bb7/m2/ext/post_20261204_0858/ (check/halters.tsv is the final table)

## Afterwards
- M3 S3 (bouncer, light setting): finished. 351,200 machines (2.84% of UNKNOWN) decided, all proved in Coq (no axioms). Merged into the public-repo branch bouncers-s3 (waiting to be pushed: the token needs the workflow permission)
- M3 S4 (heavy setting, about 2.41 million machines left after S3): started 2026-12-04 12:51. Added 3 Vast + 7 Akash machines from 15:04. Expected to finish on the morning of 12/05, with about 80,000 additional machines decided
