M3 bouncer: BouncersVM, a bouncer certificate checker for vm_compute (2026-12-01)

Purpose
  meithecatte's Bouncers.v (verify_bouncer) takes exponential time under vm_compute because of functions defined with Program Fixpoint / returning sig types
  (cmultistep, split_tape, grab_tail, strip_prefix, Cycle) (m3/review). We made a version that takes the same certificate format
  (bouncer7 --certs: `tm dir n0 n1 [(w, r); ...] [(k, n); ...]`) unchanged and
  can be closed with Qed via `vm_cast_no_check (eq_refl true)`.

Deliverables
  lib/BouncersVM.v    the main file (Module BouncersVM (Ctx)). Instantiates the Bouncers.v functor inside and reuses its lemmas.
    - iter_nat / iter_pos / iter_N: binary (positive) iteration of partial functions returning option. Proved iter_N n = iter_nat (N.to_nat n).
    - cstep_o + iter_N: concrete simulation for n0 (same ctape representation as Compute; exactly the same meaning as the certificate's split).
    - split_tape_o, grab_tail_o, strip_prefix_o, strip_sym_prefix_o: plain Fixpoints + soundness lemmas.
    - palign'/palign: Cycle (sig) replaced by a plain pair; proved equal to the original align' so that align'_correct can be reused.
    - try_shift_rule_o: the shift base step count n is an N, iterated with iter_N (substep). Shows submultistep = iter_nat and
      reuses shiftrule_left (the original lemma).
    - step_o / sstep: same case split as the original step. The symbolic step count n1 also uses iter_N.
    - subsumes_o: bool version with fuel (fuel = 1 + |t1| + |t0| bounds the original measure from above), reuses transfer_*.
    - unflip_progress_nf: the original unflip_progress goes through flip_involutive (functional_extensionality), so
      an axiom-free version was added (needed for the R direction). The end of the R direction also uses flip_halts without axioms.
    - Main theorem verify_bouncer_v_correct : verify_bouncer_v tm d n0 n1 split shifts = true -> ~ halts tm c0
      Print Assumptions: "Closed under the global context" (zero axioms; PrimInt63 not used either).
  lib/BouncersVM72.v  Module BouncersVM72 := BouncersVM BB72.
  lib/*.v (others)    copies of the dependency closure (from m3/coq/build = busycoq/verify + BB72/Individual72 from m1). busycoq/ is unchanged.
                      Build: cd lib && systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0 make -j4 BouncersVM72.vo Individual72.vo
  gen/gen_vm.py       certs -> one file per machine (proofs/*/BV_<tm>.v). The theorem is
                        Lemma nonhalt : ~halts (TM_from_str "<tm>") c0.
                        Proof. apply (verify_bouncer_v_correct _ d n0 n1 split_cert shift_cert).
                               vm_cast_no_check (eq_refl true). Qed.
                      All numbers are N literals (the unary nat representation is not used).
  gen/run_one.sh      runs coqc on one file in a memory-capped scope and records Qed time, wall, peak RSS, and Print Assumptions in .res.
  gen/summarize.py    joins .res and cert_params_S3.tsv and aggregates.
  cert_params_S3.tsv  parameters of the 563 S3 certificates (n0, n1, number of split segments, number of shifts, max repeater length, sum of shift n, max k).
  selected30.txt      30 machines measured alone on host_c (top machines by each of n0/n1/split/number of shifts/repeater length/sum of shift n/k + random picks).
  proofs/S3/          proof files for all 563 machines of S3_decided.certs from measure. proofs/sel30/ = the 30 machines above.
  results/host_c30.tsv, results/host_c30/      the 30 machines on host_c (2 parallel, 3G scope each).
  results/host_b563.tsv, results/host_b563/  all 563 machines on host_b (6 parallel, 3G scope each, under load ~26/32).
  results/negctl/     4 kinds of altered certificates (dir flipped, n1-1, one shift n -1, split repeater length -1): all fail at Qed.

Results
  563/563 machines Qed, all "Closed under the global context". 0 failures.
  host_c 30 machines (including extreme certificates): Qed (= the vm evaluation itself) mean 7.35 s, p50 7.3, max 19.0 s; wall max 20.1 s;
    peak RSS 435-485 MB (of which ~430 MB is library loading).
  host_b 563 machines (under load): Qed mean 4.83 s, p50 1.77, p90 14.3, p99 24.1, max 34.0 s; wall mean 7.65 s; RSS max 494 MB;
    Qed total 2,722 s, wall total 4,309 core-s (= 1.2 core-h).
  Cost model (host_c, least squares): Qed ≈ 0.15 s × n0/1e6 + 0.22 s × n1/1e6 + 0.28 s × (sum of shift n)/1e6 + 0.5 s
    (concrete simulation ~6.7e6 step/s, on par with or faster than TC.v).
  Scaled to the full residual (~360,000 machines in S3): ~760 core-h at the measured host_b wall mean of 7.65 s, ~450 core-h at host_c speed.
    Putting tens of machines into one file would amortize library loading (0.5-2.5 s/machine).

Known room for improvement (not done)
  - The R direction calls flip tm through a closure at every step. Precomputing a flipped transition table specialized to BB72 would close
    the ~25% by which R is slower than L on host_b.
  - Batching (several Lemmas per file).
