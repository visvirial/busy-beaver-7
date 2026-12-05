coqopt/profile: baseline and shared benchmark (2026-12-01, host_c, Rocq/Coq 8.20.1 ~/.opam/bb)
================================================================================================

1. Shared library  $WORK/tools_bb7/coqopt/lib/   (later agents use it read-only)
   - Build: $WORK/tools_bb7/coqopt/lib/build.sh        (make -j2, inside a MemoryMax=8G scope)
             To redo from a fresh copy: build.sh --refresh
   - Content: the dependency closure of TC.v/Individual.v/Flip.v/HashTable.v in busycoq verify/ (TC, TM, Compute, Enumerate, Eqb,
     Flip, HashTable, Helper, Individual, LibTactics, Permute, Pigeonhole) + pubrepo's BB72.v/Individual72.v/TC72.v.
     Logical name -Q . BusyCoq. The build takes about 9 seconds.
   - Confirmed that all files of the source busycoq copy (HEAD ed01dee) are byte-identical to the files of the same name in pubrepo/busycoq (HEAD 10b280c).
   - Usage: coqc -Q $WORK/tools_bb7/coqopt/lib BusyCoq foo.v

2. Benchmark  $WORK/tools_bb7/coqopt/bench/
   - bench.tsv: 16 machines (TC 13, CYCLER 3). Columns id tm kind T P n0 d steps size src
       steps = T+2P (TC) / T+n0 (cycler), size L = m12,m13 (steps > 4e8). src = file:lemma in pubrepo.
       T 8.5M–415M, P 1–2.06e8, cycler n0 = 3 / 26,000,847 / 259.
   - gen_baseline.py: from bench.tsv generates baseline/mXX.v (exactly in the current TC72 format, lemma name nh_1),
       negative controls baseline/neg_T.v (T=1000), neg_n0.v (cycler n0=1), neg_halt.v (a halting machine, T=halting step+10),
       the informational info_Tm1.v (m01's T-1000), and neg.tsv.
   - run.sh <variant-dir> [--quick] [--neg] [--only m01,m05] [-j N]   (default -j 2)
       Compiles variant-dir/mXX.v inside systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0 with /usr/bin/time,
       and writes to variant-dir/results.tsv
         id kind T P n0 steps status qed_s wall_s maxrss_MB it_per_s axioms
       qed_s = sum of the "Finished transaction" seconds in the log. it_per_s = steps/qed_s.
       Checks: (a) the source has no Admitted/admit/Axiom/Parameter etc. (same forbidden words as pubrepo check_log.py),
             (b) a separate file loading the shared headers (Individual72, TC72) with
                 Definition chk : ~halts (TM_from_str "<tm from bench.tsv>") c0 := Bench.mXX.nh_1.
                 type-checks (detected as STMT_FAIL; behavior confirmed in profile/stmt_test),
             (c) Print Assumptions chk contains only PrimInt63.* / Uint63.eqb_refl / Uint63.eqb_correct.
       --neg: neg_*.v gives NEG_FAILED_OK if it fails, NEG_UNEXPECTED_OK (treated as an error) if it succeeds. info_*.v is only reported.
       If a variant uses its own library, put the load path on one line in variant-dir/coqflags
       (e.g. "-Q $V/lib BusyCoq"; $V is replaced by variant-dir). In that case run.sh checks that TM.v/BB72.v/Individual.v/Individual72.v are
       byte-identical to the shared lib.
       Exit code: 1 if there is even one result other than OK/NEG_FAILED_OK/INFO_*.

3. Baseline (current TC72 proofs, host_c, -j 2)   bench/baseline/results.tsv
   id   kind    T          P          n0        steps       Qed[s]   wall[s] RSS[MB] it/s
   m01  TC      8475221    1          0         8475223     3.35     4.09    431     2.53e6
   m02  TC      8978420    1292       0         8981004     3.84     4.65    432     2.34e6
   m03  TC      24990512   29         0         24990570    9.44     10.18   437     2.65e6
   m04  TC      24376004   928478     0         26232960    8.95     9.66    444     2.93e6
   m05  TC      22326716   5024286    0         32375288    9.49     10.18   451     3.41e6
   m06  TC      50616597   49         0         50616695    16.17    16.91   429     3.13e6
   m07  TC      51642918   1269354    0         54181626    19.69    20.47   482     2.75e6
   m08  TC      52754116   26376059   0         105506234   24.88    25.52   429     4.24e6
   m09  TC      92412324   12421      0         92437166    28.24    28.92   439     3.27e6
   m10  TC      166647997  66         0         166648129   59.95    60.81   519     2.78e6
   m11  TC      164559152  54850241   0         274259634   78.93    79.62   543     3.47e6
   m12  TC      414682993  962        0         414684917   134.61   135.35  576     3.08e6
   m13  TC      412717643  205802880  0         824323403   213.79   214.54  620     3.86e6
   m14  CYCLER  16783872   2          3         16783875    5.78     6.45    433     2.90e6
   m15  CYCLER  59556338   26000846   26000847  85557185    24.91    25.53   1210    3.44e6
   m16  CYCLER  268440364  258        259       268440623   93.99    94.67   480     2.86e6
   Total: Qed 736.0 s, 2.454e9 steps, mean 3.33e6 it/s (the 14 machines of --quick: Qed 387.6 s, 3.14e6 it/s)
   wall - Qed ≈ 0.7 s/file (startup and library loading).
   Negative controls: neg_T, neg_n0, neg_halt (56 s) all fail (as expected). info_Tm1 (T reduced by 1000) also fails
   -> the T in the certificates is nearly minimal, with no margin.
   Machines with large P (m08, m13) have higher it/s because the 2P part (steps'/progress) is about 2x faster than the T part.
   All Print Assumptions are PrimInt63.{add,eqb,int,land,lsr,mul,sub}, Uint63.eqb_correct, Uint63.eqb_refl.

4. Profile inside decide_TC (profile/Prof0.v, prof_T.v, prof_P.v; output prof_T.out, prof_P.out)
   (a) T part (TC_state.upds) — TM of m06, N = 2e7 steps, Time Eval vm_compute
       loop_only  (only uint63 succ in N_iter_until)                          0.71 s
       bare       (one step with the same tape representation as BoundedConfig, ht_r)    2.18-2.43 s   (≈ 9e6 it/s)
       + uint63 step counter                                                  2.82 s
       + hash (hash (s,m) ## h0, via type class = same as upd)                6.12 s
       + hash (instances unfolded: hv1 ## q_hash s ## sym_hash m ## h0)       4.56 s
       TC_state.upds itself                                                   5.93 s   (3.37e6 it/s)
       TC_state.decide (upds + check_TC)                                      5.98 s
     Breakdown of the 5.93 s of upds (estimated from differences):
       loop machinery (N_iter_until, inl/inr)      0.7 s   12%
       TM transition + tape (Build_T, cons, ht_r)  1.5 s   26%
       step counter t0 (Uint63.succ)               0.4 s    7%
       hash chaining, 3 times/step                 3.3 s   55%
         of which type classes (building/projecting the prod_Hash dictionary every step) about 1.5 s (26%),
         multiplications/additions and allocation of hash_t pairs about 1.8 s (30%)
     The length of the record hs is about the tape length (m06: 163, m08: 354), small.
   (b) 2P part — m08 (T=52.75M, P=26.38M)
       upds T                       16.19 s  (3.26e6 it/s)
       check_TC_2 (period candidate search)  0.001 s  (negligible)
       steps' P (4 nat counters)    3.81 s   (6.9e6 it/s)
       progress P (multistep)       about 3.2 s  (check_TC 7.02 s - steps')  (8.2e6 it/s)
       bare P (reference)           2.83 s
       whole decide                 22.49 s  (24.88 s in Qed; the kernel's vm conversion is about 10% slower than Eval)
   (c) Overall (the 68,623 TC machines currently in certs): sum T = 1.002e13, sum P = 1.968e12
       Estimate: T part ≈ 1.00e13/3.3e6 ≈ 3.0e6 core-s (85%), 2P part ≈ 3.9e12/7.5e6 ≈ 0.53e6 core-s (15%)
       Total ≈ 3.6e6 core-s ≈ 41 core-days. check_TC_2 and file startup are negligible.
     Share of total time (rough):
       hashing 47% (of which type-class dictionaries 22%), TM step + tape 22%, loop machinery 10%, counter 6% (the above: T part 85%),
       steps' 8%, progress 7% (2P part 15%).
     cyclers (84 machines): find_cycle builds a unary nat with N.to_nat n0 (m15 has RSS 1.2GB), but the total is small.
   (d) Observations (hints for later optimization)
     - The hash is used only to find the period candidate (p,d); soundness is guaranteed by the actual simulation in check_TC.
       Since the certificate already has P (and d), making the T part a bare loop without hashing (≈9e6 it/s, about 2.7x the current)
       and building a checker that takes P/d from the certificate and verifies them should make the T part much faster.
       Even just unfolding the type-class dictionaries shortens the T part by about 25% (5.93 -> about 4.4 s equivalent).
     - steps' re-simulates P steps with nat counters and then progress runs P steps again
       (2P). Merging them into one pass would roughly halve the P part.
     - The loop machinery alone is 0.7 s / 2e7 (3.5e-8 s/step). A bare step is 1.1e-7 s/step.

5. native_compute
   coqc -config of ~/.opam/bb: COQ_NATIVE_COMPILER_DEFAULT=no. The coqnative binary and ocamlopt/ocamlfind exist, but
   the stdlib .cmxs (coq-native package) do not. Even with -native-compiler ondemand it says
   "Native compiler is disabled ... ignored", and native_compute / native_cast_no_check give
   "native_compute disabled at configure time; falling back to vm_compute", same speed as vm (profile/native_test.out).
   => native_compute cannot be used in the current environment (using it needs rebuilding the switch with coq-native; not installed this time).

Files
   profile/Prof0.v     loop variants for experiments (bare, bare_cnt, bare_hash, bare_hash2, loop_only). Compile with ./build.sh
   profile/prof_T.v, prof_P.v, native_test.v and each .out
   profile/stmt_test/  confirms that the statement check rejects a lemma about a different machine with STMT_FAIL
