# coqopt: speeding up the Coq verification of BB(7) TC / cycler (2026-12-01)

The target is lemmas of the following form, which pubrepo proves one lemma at a time (currently 68,623 TC machines and 84 cyclers; about 84k machines overall are expected).

```coq
Lemma nh_i: ~halts (TM_from_str "<tm>") c0.
Proof. apply (decide_TC_spec _ [([T%N],O)]). vm_cast_no_check (eq_refl true). Time Qed.
```

The goal is to make Qed faster **without weakening what is proved**. The requirements common to all tracks are these 4:

- The final theorem is exactly `~halts (TM_from_str "<tm>") c0`, using `halts` / `c0` from busycoq TM.v
- No Admitted / Axiom / Parameter
- Print Assumptions shows only PrimInt63.* and Uint63.eqb_refl / eqb_correct (or fewer)
- A wrong certificate fails

## 0. Conclusion

| rank | method | Qed total on the 16-machine bench | speedup | axioms | certificate | review |
|---|---|---|---|---|---|---|
| **1** | **bitpack (Track C)**: macro steps via a chunk table + direct check of the translation period | 736.0 s → **22.3 s** | **32.9x** | PrimInt63.* (adds ltb) + Uint63.eqb_* | **uses the existing certs columns (T, p, d) as they are** | OK |
| 2 | vmspec (Track B): dedicated simulator without hashing + bounded TC check | 736.0 s → 60.9 s | 12.1x | **none** ("Closed under the global context") | must be regenerated for all machines (T1, P, k, d) | OK |
| — | native_compute (Track A) | (413 s, 1.78x, using extracted OCaml as an upper bound) | — | — | — | OK (the conclusion not to adopt it is sound) |

- **We recommend adopting bitpack** for the CI re-verification of the public repository and for future TC proofs.
- Over all certs (68,623 TC machines), the current about 41 core-days (host_c equivalent) is expected to become about 1.4 core-days.
- vmspec is better in having "zero axioms" and "a small trusted code base", so it is kept as a fallback.

## 1. Baseline and profile (`profile/`, `bench/`)

- The bench is the 16 machines in `bench/bench.tsv` (13 TC, 3 cyclers, T = 8.5M-415M, P up to 2.06e8).
- Run with `bench/run.sh <variant>`. It automatically checks forbidden words, the theorem statement (STMT), Print Assumptions, and negative controls.
- Values for the current TC72 (host_c, -j 2):
  - Qed total 736.0 s, 2.454e9 steps, mean 3.33e6 it/s
  - Startup cost of about 0.7 s per file
  - m15 (cycler, n0 = 26 million) has an RSS of 1.2 GB because `N.to_nat n0` builds a unary nat
- Time breakdown (estimate over all certs):

| component | share |
|---|---|
| hashing (of which building type class dictionaries 22%) | 47% |
| TM transitions and tape operations | 22% |
| loop machinery | 10% |
| nat counters | 6% |
| steps' and progress for the periodic part | 15% |

- Hashing is used only to search for period candidates and plays no role in soundness. The certificate already contains the period. This is the main room for speedup.
- The certificate's T is almost minimal (it fails with T−1000). So there is no room to cut the budget within the current method.
- About the busycoq version:
  - lib was built from the busycoq in $SYNC (ed01dee). It is byte-identical to the pubrepo/busycoq checkout (10b280c) for every file used.
  - However, the commit pinned by pubrepo, d7ff927, does not exist in the local clone and could not be compared (see §5).

## 2. Results per track

### Track A: native_compute (`native/`, `native_review/`)

- **Not usable in this environment.**
  - The host_c switch bb, host_b, and the coqorg/coq:8.20.1 image are all `-native-compiler no` and do not have coq-native.
  - native_compute falls back to vm_compute, and the speed was the same as vm.
- As an upper bound, the same `decide_TC` was run via Extraction + ocamlopt.
  - Result 1.78x (1.46-2.52x per machine); remeasured in review at 1.75x.
  - Real native_compute would be slower than this.
- Reasons for not adopting it:
  - The trusted base (TCB) gains native code generation, ocamlopt, and dynlink.
  - The CI image and opam switch would have to be rebuilt.
  - Risk of stack overflow on large unary nats.
  - And the vm-based improvements above are much larger.
- Review verdict: **OK** (the conclusion "do not use" is sound).

### Track B: vmspec (`vmspec/`, `vmspec_review/`)

- **New checker**: `vcheck_spec : vcheck tm T1 P k d = true -> ~halts tm c0` (`lib/VMTC72.v` 272 lines, `lib/FastTC72.v` 266 lines).
- Verification steps:
  1. Run T1 steps from c0 on an unbounded tape.
  2. Run P steps on the bounded configuration (firstn k l, r ++ 0^d).
  3. Check that it returns to the original shape, and conclude non-halting with `progress_nonhalt_simple`.
- Implementation tricks:
  - No hashing and no nat counters.
  - State and direction are combined into a 14-value enumeration, and the transition table is built only once.
  - The symbol is carried in the constructor tag (`TN | T0 t | T1 t`).
  - As a result it reaches about 2.8e7 it/s (about 8.5x the current one).
- Speed:
  - Bench 60.9 s, **12.1x**.
  - About 13x on a sample of 200 machines.
  - In review, 13.6x on 8 machines and 12.6x on 24 random machines.
- Soundness:
  - **Print Assumptions is "Closed under the global context"** (not even PrimInt63).
  - 12 negative controls + 6 added in review all failed.
  - The review also confirmed that the theorem statement matches syntactically via `constr_eq`.
- Drawbacks:
  - **Certificates must be regenerated.** Running the C generator `gen/gen2.c` on all machines takes about 25 core-hours.
  - d and k are expanded as unary nats, so huge values eat memory. We recommend a cap on the generator side.
- Review verdict: **OK**.

### Track C: bitpack (`bitpack/`, `bitpack_review/`)

- **New checkers**:
  - `bp_TC2_spec tm T P d sg : bp_TC2 tm T P d sg = true -> ~halts tm c0`
  - `bp_CY2_spec tm T P n0 : bp_CY2 tm T P n0 = true -> ~halts tm c0`
  - Files: `final/BP.v` (568 lines), `final/BPTC.v` (616 lines), `final/Chunk.v` (3,097 lines, generated by `gen_chunk.py 10`).
- How it works:
  - k = 10 cells are represented by a type with 2^k constant constructors.
  - For each (state, entry, chunk), the result of running `BoundedConfig.step` until exit is put into a macro table, once per machine. The table's correctness is shown by `mkent_spec`.
  - One table lookup advances 8-10 steps on average. The table is a record with primitive projections, and lookups are inlined.
  - For the T part, it builds exactly the same `BoundedConfig` as after running busycoq's `TC_state.upds` T times.
  - When P > 4096, the translation period is checked directly for an arbitrary back tape t (`tcR`; leftward is reduced to rightward via fflip). Otherwise, and when this check fails, it falls back to busycoq's `check_TC` / `find_cycle`.
  - Bit packing into 63-bit words via PrimInt63 cannot be proved within the allowed axioms, because `land_spec` etc. are Axioms. So it is not used.
- Speed:
  - Bench 22.3 s, **32.9x**; 24x in wall time.
  - About 33x on a sample of 330 machines.
  - In review, as follows; all succeeded:
    - 23.9x on 7 machines remeasured the same day
    - 31-38x on 165 real certificate lemmas (all 84 cyclers, 40 random TC, the machine with the largest T+2P)
  - Regression: `Qed ≈ 0.128 s + T/1.15e8 + P/6.8e7` (host_c).
  - RSS is about 460 MB for all machines (about 610 MB even with 20-42 lemmas per file); the 1.2 GB of m15 is gone.
- Soundness:
  - Print Assumptions is PrimInt63.{add,eqb,int,land,lsr,**ltb**,mul,sub} + Uint63.eqb_refl / eqb_correct.
  - The general theorem is closed with Qed using only allowed axioms. So whatever the certificate values, int63 counters (including overflow), and table contents, no false `~halts` can result.
  - 9 negative controls + 8 added in review all failed.
- Caveats:
  - On the P > 4096 path **d is not used** (it is only a hint for the fallback).
  - A wrong certificate falls all the way through to busycoq, so it is slow (26 s at P = 9e7).
  - The review found a bug where `bench/run.sh` misreports info_* lines as INFO_STMT_FAIL. It does not affect the verdict.
- Review verdict: **OK**.

## 3. Trust trade-offs

**On soundness**

- For every method, the non-halting claim comes from "the checker's general theorem (closed with Qed) + kernel checking via vm_compute".
- So the checker's code itself need not be trusted. Only the following are trusted, the same as now:
  - The Coq kernel and VM
  - `halts` / `c0` in TM.v
  - `TM_from_str` in Individual72
- The new files are "sound without reading them", but auditing for no Admitted or Axiom and for correct statements is still needed. This can be checked mechanically with check_log.py and Print Assumptions.

**Comparison by method**

| aspect | current TC72 | vmspec | bitpack |
|---|---|---|---|
| axioms | PrimInt63.* (7) + eqb_* | **none** | PrimInt63.* (8, adds ltb) + eqb_* |
| added code (to review) | 0 (upstream busycoq TC.v) | 538 lines | 1,184 lines + 3,097 generated |
| track record in upstream busycoq | yes | no | no (but includes busycoq's check_TC / find_cycle as the fallback) |
| certificate | current | **regenerate** | **unchanged** |
| speed (bench) | 1x | 12x | 33x |
| basis of soundness | TC.v soundness theorem | `tc_core` (same argument as TC.v) | `mkent_spec` / `reachG_spec` / `tcR` + busycoq lemmas |

- native_compute effectively widens the TCB, but the difference does not show up in Print Assumptions. So it is not adopted.

## 4. Recommendations

### (1) Re-verification in the public repository's GitHub Actions (about 84k lemmas)

**Adopt bitpack.** vmspec is the fallback.

- Current cost:
  - Counting with the verify.yml planning values (1.5e6 it/s, 4 cores), T+2P ≈ 1.39e13 steps for the 68.6k TC machines is about 2,600 core-h, about 650 job-hours (about 3,100 core-h for 84k machines).
  - That means using the 200 jobs × 5 hours budget many times.
- With bitpack:
  - About 1.4 core-days (about 34 core-h) in host_c terms.
  - Even assuming GitHub runners are 2-3x slower than host_c, it is about 70-100 core-h, **small enough to finish everything in one verify run (about 5-10 five-hour jobs)**.
- Steps and effort:
  1. Add `final/{gen_chunk.py, Chunk.v, BP.v, BPTC.v}` to `coq/framework/` and to the library build in build.sh (0.5 day).
  2. Change the proof line emitted by `tools/gen_coq.py` (0.5 day).
     - TC: `apply (bp_TC2_spec _ T%N p%N |d| sg)`
     - cycler: `apply (bp_CY2_spec _ T%N p%N n0%N)`
     - check_sources.py compares byte for byte, so changing the generator is enough for it to follow.
  3. State `ltb` explicitly among the allowed axioms in check_log.py and the README. The pattern already allows `PrimInt63.*`, but confirm it (0.1 day).
  4. Change the cost model of the verify.yml planner to `0.13 + T/1.15e8 + P/6.8e7` seconds times a runner factor (×2-3, calibrated on sample measurements in ci.yml) (0.5 day).
  5. Verify everything locally. TC 68.6k + 84 cyclers on 4 host_b threads is about 34 core-h, so **about 9-10 hours**. Record individually any machines that are slow because of the fallback path (0.5 day of compute).
  6. If some machines do not pass, keep only those in the old form (`decide_TC_spec`), and make check_sources.py accept both forms (0.5 day).
  7. Update docs/method.md, the README, and framework/README (§5, 0.5 day).
- Total: **2-3 person-days of development + about 10 hours of compute**.
- It is safest to let the ongoing current Coq verification (expected to finish on the night of 12/02) complete without stopping it, and switch afterwards.
- The verification key includes the framework files, so switching makes every ledger entry subject to re-verification. It is good to keep the old ledger as "verification records in the old form".

### (2) Future TC proofs (TC / cyclers added from M2 on)

- **Generate directly in the bitpack form.** The gpulin certificates (T, p, d) can be used as they are, so no extra generator is needed.
- Put many lemmas in one file to amortize the startup cost (about 0.5 s/file). With 20-42 lemmas/file, RSS was about 610 MB.
- For the first few thousand machines, record the share and time of "machines that did not pass bp and fell back to busycoq"; if fallbacks are frequent, investigate the cause.
- Candidates for further speedup (not done; each 1-3 person-days):
  - Share table construction (about 0.13 s/lemma) between lemmas.
  - Use two-level macros (chunk pairs).
  - The T part currently dominates, so combine the T part with a vmspec-style "tagged tape".
- If zero axioms matter, use vmspec + gen2 (12x; regenerating certificates takes about 25 core-h).

### (3) M3 bouncer proofs (BouncersVM, being batched in a separate workflow)

Only the ideas that carry over are noted here.

- **Amortizing fixed costs comes first.**
  - t72 Qed has p50 1.54 s, but library loading costs 0.5-2.5 s per machine.
  - Batching (N = 30) is already planned. The results of this track lead to the same decision.
- **Use macro-step tables for the concrete simulation (substeps of n0, n1, shift).**
  - Currently about 6.7e6 step/s. The bitpack ideas (chunk table, primitive-projection table, inlined lookups) can be applied to `cstep_o` / `iter_N`.
  - If applied, the long-certificate side (p90 = 14 s, max = 34 s) is expected to get several times shorter.
  - But for the median machine fixed costs dominate, so the overall effect is estimated at 20-40% of about 450 core-h. Effort 2-4 person-days.
- **Carrying the symbol in the constructor tag** (vmspec's `TN | T0 t | T1 t`) reduces memory allocation per step.
- **Avoid unary nats** (N and iter_N are already used). **Keep type class dictionaries out of the hot loop** (in TC, dictionaries took 22%).
- To keep zero axioms, do not rely on proofs of specifications of PrimInt63 bit operations (`land_spec` etc.).

## 5. What changes in the public repository's claims

Adopting bitpack (or vmspec) requires changing the following statements.

1. **The claim "TC.v from busycoq re-proves"**:
   - The decision is made by a new checker in this repository's framework (`bp_TC2_spec` / `bp_CY2_spec`).
   - Its soundness theorem is proved in Coq against the semantics of busycoq's TM.v. Internally it uses busycoq's `BoundedConfig` lemmas and `check_TC` / `find_cycle`.
   - It is no longer code reviewed in upstream busycoq.
2. **The 2 lines of "Every proof has the same one-line shape"** change to the new form (and to both forms if some machines are kept in the old form).
3. **Add `ltb` to the list of allowed axioms** (for bitpack). For vmspec it becomes "no axioms", which makes the claim stronger.
4. **The statement about busycoq#126**:
   - The premise "once it lands upstream, the proof files do not change" no longer holds.
   - We need to decide whether to propose the new checker upstream too, or keep it in the framework.
5. **Meaning of the certs/ columns**:
   - With bitpack, `T`, `p`, `d` become the Coq arguments as they are. But d is not used when P > 4096 and is only a hint.
   - With vmspec, the certs format itself changes.
6. **CI**:
   - The verification key and the planner change, and everything is re-verified. The stated duration ("several thousand core-hours") becomes "tens to a hundred core-hours".
   - "Each proof file needs about 1-1.5 GB" drops to about 0.6 GB.
7. **What does not change**:
   - The theorem statement `~halts (TM_from_str "<tm>") c0`, where `halts` / `c0` are defined, and the property "a wrong hint only makes Qed fail".
   - The structure with two halts constants (on the TC72 side and the Individual72 side) stays as it is.
8. **Separate issue (to check)**:
   - The pubrepo submodule pins d7ff927, but the local checkout is 10b280c, and d7ff927 does not exist in the local clone.
   - To keep the claim "verified at the pinned commit", fetch d7ff927 and check that the files used by verify/ match.

## 6. Directories

| path | contents |
|---|---|
| `lib/` | shared library (dependency closure of busycoq + BB72 / Individual72 / TC72), `build.sh` |
| `bench/` | the 16 bench machines, `run.sh`, `gen_baseline.py`, `baseline/results.tsv` |
| `profile/` | profile (`README.txt`, `prof_T.out`, `prof_P.out`) |
| `native/`, `native_review/` | Track A and its review |
| `vmspec/`, `vmspec_review/` | Track B (`lib/VMTC72.v`, `lib/FastTC72.v`, `gen/gen2.c`) and its review |
| `bitpack/`, `bitpack_review/` | Track C (`final/`, `vfinal/results.tsv`, `sample/`) and its review |

Details of each track are in its own `README.txt` (with a review section at the end). All computation was done on host_c (at most 2 in parallel). host_b was used only for read-only ssh, and no files were left there. host_a was not used.
