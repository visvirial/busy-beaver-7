M1 CERTIFY: BusyCoq non-halting proofs for BB(7) translated cyclers (2026-11-30)

Method
- busycoq/verify/TC.v (the record-based translated-cycler decider, functor TC(Ctx), used by TCv1/TCv2/TC2x5v1)
  proved sound: decide_TC_spec : decide_TC tm ls = true -> ~halts tm c0.
- No 7-state support existed in busycoq (only BB62/BB25/BB33). Minimal addition (coq/):
  BB72.v       = BB62.v + state G (q_hash G = hv7, all_qs includes G)
  Individual72.v = Individual62.v + G in notations, Q_from_char, TM_from_str (7th group), Q_to_str, TM_to_str
  TC72.v       = Module TC72 := TC BB72.
  Build order: TC.v (generic) BB72.v Individual72.v TC72.v, then each M_*.v. coqc -Q . BusyCoq.
- One file per machine, M_<TM with --- as HHH>.v, lemma nonhalt : ~halts (TM_from_str "...") c0,
  proof apply (decide_TC_spec _ [([T],O)]); vm_cast_no_check (eq_refl true). (TCv2 style; vm because
  the host_a Coq has no native compiler.)
- Budget T = t0 + 3p + span + 1000 (gen.sh). IMPORTANT: TC.v counts each record event (head enters an
  unvisited cell) as one iteration, so the real step count after T iterations is T - (#visited cells).
  The first attempt with T = t0+3p+64 failed for 3 machines with small p (span 3-4k > 3p).
  emu/tcemu.c emulates TC_state (records, check_TC_2 with exact segment comparison instead of hashes)
  and confirmed n = |d| records and the correct period at the chosen T for all machines.
- Print Assumptions: only the PrimInt63 primitives / Uint63.eqb_refl, eqb_correct (same as upstream TC proofs,
  which use Uint63 for record times and hashes). No other axioms.

Files: picked.txt / picked2.txt (TM t0 p d span from gpulin ext758_gpu.tsv), scaling.txt, gen.sh,
coq/ (BB72, Individual72, TC72, 12 proofs), (3 larger scaling proofs are also in coq/), logs/ (coqc logs, TIME/MAXRSS).
Results: results.tsv.

Results (host_a, Coq 8.20.1 vm, 12 or 3 coqc in parallel): all 15 proven (results.tsv columns:
TM t0 p d span T qed_s wall_s maxrss_KB ok).
- 12 requested (10 smallest t0+p, plus p = 1,171,463 and 965,444): Qed 3.9-7.5 s, 432-441 MB.
- Scaling points: p=21 t0=4.3e7 -> 17 s; p=1.17e8/1.32e8, T=4.8e8/5.3e8 -> 208/227 s, 672/635 MB.
- Cost ~ (T + 2p) / ~3.3e6 iterations/s (vm); memory ~430 MB base + O(span) (records list + tape lists).
- All 253 with this budget: sum(T+2p) = 2.25e10 -> about 1.9 core-hours.
Remote cleanup: host_a ~/bb7m1/certify (logs, copied here) and the 15 M_*.v/.vo in ~/busycoq/verify deleted.
Kept on host_a ~/busycoq/verify: BB72, Individual72, TC72 (.v/.vo) and TC.vo for later runs.
