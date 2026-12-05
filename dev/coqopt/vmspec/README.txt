vmspec (Track B): a checker for vm_compute specialized to TC/cyclers
====================================================================

■ Overview
  Instead of decide_TC (which searches for the period with a hash and runs T+2P steps), we made a checker that
  verifies a certificate (T, P, k, d) directly. The cost is T1+P steps (T1 is the start time of the new certificate).
  No hash, no nat counter, and only 2 allocations per step.
  The final theorem is the same as before:  ~halts (TM_from_str "<tm>") c0  (halts / c0 in TM.v unchanged).

■ Files
  lib/                  copy of the shared lib (TM.v, BB72.v, TC.v etc. byte-identical) plus the following 2 files
    FastTC72.v          first-version checker fcheck and fcheck_spec. The definition of cfg is also here and is used by VMTC72
    VMTC72.v            second-version checker vcheck and vcheck_spec (recommended). Generated from gen/mkvmtc.py + gen/vmtc_tail.v
  gen/gen2.c            certificate generator (C, recommended). gen/gen.c is the old version, with identical output
  gen/mkvariant.py      generates the benchmark mXX.v and negative controls (argument FastTC72|VMTC72)
  gen/certs.tsv         new certificates for the 16 benchmark machines (columns: id tm kind T1 P k d status)
  v1/, v2/              benchmark variants (v1=FastTC72, v2=VMTC72). results.tsv and logs/
  bench/                copy of the harness (run.sh unchanged; this track's controls appended to neg.tsv)
  sample/               verification of 200 machines picked at random from certs (TC 190, CYCLER 10). 20 lemmas/file
  exp/                  vm speed experiments (exp1-4.v)

■ Theorems
  fcheck_spec : forall tm T P k d, fcheck tm T P k d = true -> ~ halts tm c0
  vcheck_spec : forall tm T P k d, vcheck tm T P k d = true -> ~ halts tm c0
  Format of a proof file:
    Lemma nh_1: ~halts (TM_from_str "<tm>") c0.
    Proof. apply (vcheck_spec _ T1%N P%N k%N d%N). vm_cast_no_check (eq_refl true). Time Qed.
  Print Assumptions: "Closed under the global context" for all 16 benchmark machines and all 200 sample machines
  (no axioms; PrimInt63 is not used either).

■ What is checked (vcheck)
  1. Run T1 steps from c0 on an unbounded tape and get X = (l, r, s, g)
     (direction-relative representation, as in busycoq's BoundedConfig: r is the side being faced, l is behind).
  2. Run P>=1 steps in the bounded configuration (firstn k l, r ++ 0^d, s, g). Fail if the front list is read to the end.
  3. Check that the result is (firstn k l ++ l3, r, s, g).
  Then, for C t := t <* l1 {{s}}> r *> 0inf (mirrored if g=L), C t -->+ C (l3 *> t) holds.
  The argument is the same as TC_state_check_TC_spec in TC.v (tc_core lemma, using progress_nonhalt_simple).
  Cyclers are the special case d=0, k=|l|.
  Speed-ups (VMTC72):
  - state and direction combined into a 14-value enumeration sd
  - a 28-entry transition table (H / K0 / K1 / F0 / F1 + next sd) built only once
  - the tape is represented as TN | T0 t | T1 t (the symbol is carried in the tag)
  - the table lookup is unrolled into the loop
  - the unbounded loop and the bounded loop are separated
  - iteration in nat chunks of 2^20 steps

■ Certificate generation (gen2.c, needs no trust: Coq rechecks everything)
  - TC: record the times R_i at which the head moves onto an unvisited cell (right-edge/left-edge records).
    Pairs (i, j) with R_j - R_i = P and the same state are candidates; d = j - i, k = the maximum distance it goes back behind.
  - Candidates are confirmed by emulating in C the same check as Coq.
    If none of the first 8 candidates passes, use a candidate after busycoq's reach time (the region where the old certificate holds).
  - CYCLER: T1 = the certificate's T (iteration count), k=|l|, d=0.
  Usage: gen/gen2 < input.tsv > certs.tsv  (input columns: id tm kind T P n0)

■ Results (host_c, -j 2, Qed seconds)
  Total over the 16 benchmark machines: baseline 736.0 s → v1 131.6 s (5.6x) → v2 60.9 s (12.1x)
  sample 200 machines: all OK. Qed total 970 s (old format estimated at about 12,900 s, about 13x).
                 Step count old 4.28e10 → new 2.71e10. The generator takes 262 s on 1 thread of host_c.
  All 12 kinds of negative controls fail (vm returns false and eq_refl gives a type error):
    P±1, 2P (with d unchanged), d±1, T+1, T=1000, k-1, P=0, cycler with P+1, cycler with d=1, a halting machine
  info: T-1 passed. This is because the time just before is also valid TC evidence; not a soundness problem.
  info: the pair 2P and 2d also passes (valid evidence).

■ Review (2026-12-01, independent re-verification. Work location $WORK/tools_bb7/coqopt/vmspec_review/)
  Verdict: OK (sound; the speed claims also reproduce)
  - Rebuild: lib freshly copied from busycoq verify/ (ed01dee) and pubrepo/coq/framework, with only FastTC72.v / VMTC72.v
    added from vmspec, built from scratch (6.8 s). All other files in vmspec/lib are byte-identical to upstream.
    Recompiled gen2.c and regenerated the certificates for the 16 benchmark machines -> identical to gen/certs.tsv.
    Rerunning mkvmtc.py regenerates lib/VMTC72.v with identical content (this is why only the mtime of VMTC72.v changed; the content is unchanged).
  - Soundness: no Admitted/Axiom/Parameter/Unset/bypass_check/Register etc. in FastTC72.v / VMTC72.v.
    fuU_spec/fuB_spec are proved by induction against step in TM.v (via BoundedConfig.to_config of TC72),
    tc_core uses progress_nonhalt_simple + multistep_nonhalt (TM.v). int63 is not used (only N and nat).
    The final theorem was checked in a separate file (same header as pubrepo, Require only) with
      Definition chk : ~halts (TM_from_str "<tm>") c0 := ...   and a syntactic match via constr_eq.
    halts/c0 resolve to the same BusyCoq.TC72.TC72.TM.halts / .c0 as before (the same constants as the existing pubrepo proofs).
    Print Assumptions: all of the new format "Closed under the global context" (32 theorems).
  - Speed (host_c, -j 2, under a load average of ~9):
      m02 3.10->0.51 s (6.1x), m05 8.70->1.18 (7.4x), m08 23.84->1.17 (20.4x)  [baseline remeasured at the same time]
      m11 78.93->8.11 (9.7x), m13 213.79->7.79 (27.5x), m14 5.78->0.77 (7.5x), m15 24.91->3.34 (7.5x),
      m16 93.99->10.77 (8.7x)  [baseline from the profile]
      Total over 8 machines 455.6 -> 33.6 s (13.6x). 8.8x over the 6 machines excluding the effect of the shorter T1.
    24 random machines from the pubrepo certs (TC 20, CYCLER 4, seed 20261201) -> gen2 -> checked as 1 file with 24 lemmas:
      all OK, Qed total 29.6 s (old format estimated at 374 s, about 12.6x).
  - Negative controls (additional; all fail with vm returning false): m02's certificate on another machine's TM string, m08 with T1=0,
    m13 with P=1,d=0, m16 (cycler) with k=0, m11 with d+P, a halting machine (T1=1e8,P=1).
    info: m05 with k+5000 passes (keeping more of the tape behind is still valid TC evidence; not a soundness problem).
    info: the L/R mirror of m02 passes with the same certificate (expected with a direction-relative representation; the mirror is also non-halting, correctly).
  - Caveat (not soundness): k and d are expanded to unary nat, so a huge d (e.g. d=5.5e7 for m11)
    inflates RSS to 5.4 GB. The generator outputs d <= about 8e4, so there is no practical harm, but in production it is recommended
    to check an upper bound on d/k (e.g. 1e6) on the generator side.
