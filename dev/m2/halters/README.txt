M2 HALTERS (2026-11-30): halters found so far in the BB(7) holdout list, exact sim + known-list check.

Input: 20 M1 sample halters (m1/measure/halts.tsv) + 88 HALT rows of the verified M2 batches b000,b001
  -> 107 distinct TMs (1RB1LF_1LC0RF_---1RD_0RE1RD_1LA1RE_1LG0LB_0LA1LB is in both).
Result: halters.tsv (= run_20261130/halters.tsv). Columns: tm steps sigma sigma_1RZ span halt_tr source canon usedkey
  claimed_steps step_check in_halter_lists in_holdout_lists wiki known.
  steps include the halting transition (bbchallenge/bb7sim/hsim convention); sigma = 1s on tape when the undefined
  transition is reached; sigma_1RZ = score if that transition is taken as 1RZ. canon = TNF (mirror if A0 moves L,
  states renamed by first entry, halt -> ---). usedkey = canon with never-executed transitions as '...'.
  All 107: exact step == M2/M1 claim, canon == input (already TNF), all 14 transitions used (usedkey == canon).
  Steps 2.61e8 .. 3.92e9, sigma 45 .. 71,622, span 61 .. 112,971. A family of 19 has sigma 25,408..25,423
  (steps 7.74e8 / 9.68e8, span ~38,125): the same counter run under different state wirings.

Known check (all downloaded 2026-11-30 without login; sizes in run_20261130/download_log.txt, lists_compared.tsv):
  Drive Phase 3 folder 1YZNpzqhmVuopX5Qgz8vvcpnY1c7EXax4 (+ gpu_enumeration, decider_maxT_100k_enumeration subfolders),
  undecided_06.06 folder 1mxNs8v9dg2V2TZ-lRRyWN0QdujM1Yh2s, holdouts root 1_lIqfvj4_J7WWl5LOBUp_pntoI99QYui:
   halter lists: gpu_simmed_halters_873703 (=halters_06.06.2026, 873,703), gpu_simulated_TNF_complete_solved_halt_861325,
     finlay solved_halting_37807, inductive_solved_halting_1599, gpu_halting_base_for_enumeration (12,378),
     inductive_decider_ready_for_enumeration (301): 0 of 107, exact and canonical (hcanon EARLY on every list entry).
   children lists gpu_children_346584, gpu_children_holdouts_66136, novel_holdouts_6758: 0.
   holdout lists 17,823,260 (May 25), undecided_06.06.2026_16,949,557, 15,743,264 (Oct 18): 107 of 107 in each.
  wiki.bbchallenge.org (api.php; index.php raw is behind a cookie wall): pages BB(7), Holdouts lists, TMBR Nov/Oct 2026,
   Champions (data/wiki_raw_20261130/): 0; full-text phrase search of all 107 in '---' and '1RZ' spelling: 0 hits
   (positive controls: champion and a BB6 TM are found).
  GitHub (shallow clones 2026-11-30): sligocki/busy-beaver a7dbdec, jeff87654/busy-beaver 830ef24, ccz181078/TM a41db6c,
   David5768/David-BB7-GPU-Deciders d5bec58, jhuang97/bb7x2 6f80510, Iijil1/MITMWFAR 3937731: 0 (champion string found).
  => all 107 are new as far as public data shows (Discord not checked here; the 11/30 Discord check found none of the 20).

Why they survived the "1e12" GPU direct simulation (David SG, June 2026):
  - 16,949,557 = 17,823,260 - 873,703 exactly; every GPU halter is in the 17.8M input; all 107 are in input and output.
    So the run covered the whole 17.8M list and simply did not report these.
  - GPU halter steps: min 16,777,286 (> 2^24: input had been simulated to 2^24 before), max 1.88e11 (not 1e12).
  - Miss rate by step range (our estimate for the list / GPU halters found): <1e8 0/205k, 1e8-3e8 ~63/119k (0.05%),
    3e8-6e8 ~1.6-1.9k/83k (2%), 6e8-2^30 ~3.2-3.9k/93k (4%), 2^30-2e9 ~4.4k/91k (5%), 2e9-4e9 ~3.2k/88k (3.6%).
    The loss starts sharply at ~3e8 steps and is not clustered by position in the 17.8M file
    (data/neighbors_in_17823260_order.txt: GPU-halter density around each of ours = average), so no lost batches.
  - The public quick_sim kernel (gpu_quick_sim.cu @d5bec58, src/qsim_port.c = line-by-line CPU port, no timeout) halts
    all 107 at exactly our step count (data/qsim_port.tsv): the kernel logic is not the cause.
  - Most consistent explanation: run-time limits, not the 1e12 step cap: the kernel has a per-TM clock64 wall-clock
    timeout (timeout_sec) that reports "unknown" exactly like max_steps. Our halters get less macro speed-up
    (median 1.89 steps per kernel iteration vs 3.13 for 40 GPU-found halters of the same step range,
    data/qsim_steps_per_iter.tsv), i.e. they are slower per wall second. The exact parameters of the June run are not
    published in the Drive folders (only in Discord), so this part is inference.
  - Expected number of such halters in the current list: ~5.6k below 2^30 (M2 rate 0.044%), ~12.7k below 4e9 (sample).

Rerun after ALL_DONE (uses final_detect.tsv HALT rows automatically; ~10 min for the downloads, minutes of host_b CPU):
  bash tools_bb7/m2/halters/rerun_halters.sh [OUTDIR]       (NJ=16 host_b jobs, KEEP_DL=1 keeps host_a lists, NOWIKI=1)
  Steps: collect -> hcanon on host_b (MemoryMax 3G each) -> download + normalise + exact/canonical match on host_a
  (MemoryMax 12G) -> wiki API search (host_c, 1 thread) -> src/make_table.py -> OUTDIR/halters.tsv. Remote scratch deleted.
  Note: M2 HALT rows only go to 2^30 steps; the rerun-only steps cap is 1e11.

Files: src/hcanon.c (simulator + canonical form), src/qsim_port.c, src/wiki_search.py, src/make_table.py,
  rerun_halters.sh, halters.tsv, run_20261130/ (full test run of the script), data/ (inputs, sim_raw, gpu_ctrl40,
  qsim results, wiki raw + search). Remote: host_a bb7halt_dl and host_b bb7halt* deleted.

== Independent check notes (2026-11-30, see ../halters_check/) ==
- Halting and novelty are confirmed. Re-simulating 35 machines matched exactly. Normalized matching (1,440 relabelings and mirrors) found 0 hits in the halter and child lists, and 10/10 positive controls were detected.
- CORRECTION: a uniform per-TM clock64 timeout does NOT explain why the 1e12 GPU scan missed these machines. The GPU detected halters up to 1.88e11 steps, and the miss rate is flat at 2-5% rather than rising toward 100%. The cause is unknown.
- The "sharp rise at 3e8" claim rests on very small counts.
- Wiki full-text search only matches exact strings. Searches using the '---' notation tell us nothing (control: BB6 champion = 0 hits). Only the 1RZ-notation searches count.
- Out of scope so far: b002 and later HALT rows (b002 has 41), the OUT rerun, and Discord.

== Update 2026-12-01 (547 halters = M1 sample 20 + M2 b000..b010 528, minus 1 overlap; see ../final/draft_factcheck.md) ==
The numbers above are from the 107-halter stage. With 547 (run_20261130_b11/halters.tsv), they change as follows:
- Steps 1.85e8 .. 3.92e9 (not 2.61e8: 5 halters are below 2.6e8). sigma max 296,696 (not 71,622; hcanon and the kernel port agree).
- Miss rate by step range (estimated missed / GPU halters found):
    1e8-3e8: M2 18 halters -> about 207 estimated, 0.17% (the 107-stage row "~63/119k (0.05%)" was WRONG)
    3e8-6e8: 1.62k/83k (1.95%); 6e8-2^30: 4.25k/93k (4.6%); 2^30-2e9 and 2e9-4e9 are unchanged (they come from the 20-machine sample).
- Expected number below 2^30 in the current list: about 6.1k (0.048%), not 5.6k (0.044%).
- Kernel port (qfeat) on all 547: 547/547 halt at exactly our step count. The lowest kernel iteration count among
  ours is 1.77e8. By kernel-iteration stratum (control: 1,200 GPU halters):
  below 1.75e8 iterations 0 missed; 1.75e8-2e8 3.7%; 2e8-5e8 4.9%; 5e8-2e9 5.6%
  (data in ../final/factcheck_missrate.txt, ../final/factcheck_qfeat547.tsv).
  Measured in steps, the miss rate does rise with length (0.17% -> 1.9% -> 4.4%). The flat rate is per kernel iteration.
- Wiki 1RZ search: `sed 's/---/1RZ/'` replaces only the first '---'. For 7 of the 547, that is an unused transition,
  not the halting one, so their 1RZ search proves nothing (the '---' search is uninformative anyway, see above).
