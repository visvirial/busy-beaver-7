M3 study (coq/): can the busycoq Coq deciders be used with 7 states (BB72)? (2026-11-30, host_c 4 threads, Rocq 8.20.1 vm)

Build: copied into build/ the dependency closure from busycoq/verify (LibTactics Helper Eqb HashTable TM DHTM CTL Compute Flip Permute
Pigeonhole Enumerate Individual Ternary Inductive RWLAcc DirectedCompute Subtape Bouncers Cyclers TranslatedCyclers TC
BackwardsReasoning) and BB72.v/Individual72.v from m1, then make -j4 (about 16 seconds, make.log). busycoq/ is unchanged.
New instantiations (all compile):
  CTL72.v       Module CTLDecider72 := CTLDecider BB72  (+ solve_cert ltac, vm version)
  TC72.v        Module TC72 := TC BB72
  RWLAcc72.v    Module RWLAcc72 := RWLAcc BB72
  Inductive72.v Module Inductive72 := Inductive BB72
  Basic72.v     Cyclers / TranslatedCyclers / BackwardsReasoning / Bouncers (meithecatte version) instantiated with BB72
  (BB62/Individual62/CTL62 are for comparison)
Functors not yet compiled: RRBA(Ctx), LongAcc(Ctx), LongLoop(Ctx). LongN is fixed to Individual62.
Skelet*/Finned*/ShiftOverflow*/SOBC* etc. are hand-written proofs for individual machines, not deciders.

Checks:
- Sanity62.v / Sanity72.v: re-evaluate CTLv1 BB6 certificates (NG, RWL_mod) on 7-state machines with an unreachable state G -> both true.
- Real BB(7) holdouts: the 48 machines in sample/decider/decider_solved.tsv (FAR CPS_LRU 43, FAR RWL_mod 5).
  cpp/: ran ccz181078 TM/main.cpp (#define BB7, deciders/scripts/main_bb7.cpp) through exec with 126 cps + 150 rwl settings;
  271 (machine, setting) pairs decided (decided_lines.txt), and to_coq printed solve_cert lines (coqgen_all/log.txt).
  build/EV72_*.v: vm_compute on the 271 -> 252 true / 19 false (difference in how C++ and Coq count maxT).
  The 4 machines that had only false also become true with maxT raised from 1e5 to 1e6 (EVbad.v).
  build/P72_0..3.v: all 48 machines proved with Lemma ... Qed (certs48.tsv). Qed 0.01-2.7 seconds per machine, 47 seconds in total,
  max RSS 750 MB per process. Print Assumptions: only the PrimInt63/PArray/Uint63 primitives and inj_pair2 (Eqdep).
- Ladder72.v (the 26 CTL parameter steps of Enumerate62) applied to 32 machines of sample20k (8 each of sqrt/log/subsqrt/linear):
  0/32 (0.2-0.8 seconds/machine). Expected, since holdouts are no longer solved by weak settings.
- IndTest.v: Inductive default_config T=1e5 on 8 machines -> all false, 35-125 seconds/machine (vm).
- RWLTest.v: RWLAcc bsz4 T=1e6 on 8 machines -> all false, 4-10 seconds/machine (vm).
