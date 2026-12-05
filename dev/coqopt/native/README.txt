Track A: evaluation of native_compute (2026-12-01)

Conclusion: native_compute cannot be used in this environment (stopped without installing it). Instead,
we measured an "upper-bound estimate" by extracting the same decide_TC and compiling it with ocamlopt;
it is only 1.78x faster than vm_compute in total (1.46-2.52x per machine). native_compute
uses representations slower than extracted code (accumulator checks, generic values), so the real gain is below this.
It does not justify the larger TCB and the CI changes, so native is not recommended.

1. Availability (evidence in evidence/)
 - Local switch bb: coq_config.ml says "-native-compiler no" / NativeOff. The coq-native package is not installed.
 - The coqc in host_b's ~/.opam/default also has COQ_NATIVE_COMPILER_DEFAULT=no.
 - coqorg/coq:8.20.1 (a local image, built 2026-11-05) was also checked by extracting
   coq_config.ml with docker create + docker cp: "-native-compiler no", NativeOff. No coq-native among the packages
   (OCaml 4.13.1+flambda, coq-core/coq-stdlib 8.20.1, coq-bignums, coq-serapi).
   => If this image is used as is in GitHub Actions, native_compute falls back to vm.
   (docker run was not permitted in this session, so running inside the image was not checked)

2. What would be needed to use it (not done)
 - A new opam switch (do not touch bb):
     opam switch create bb-native ocaml-base-compiler.4.14.2
     opam install coq.8.20.1 coq-native   (coq-native.1 pulls in rocq-native.1.
       The coq-core opam configures with "-native-compiler yes {coq-native:installed}",
       and coq-stdlib generates .coq-native/*.cmxs. rocq-native.2/3 conflict with coq-core<9.2, so .1 is chosen)
   coq-8.20.1.tar.gz is in ~/.opam/download-cache (md5 0cfaa70f...), but other dependencies may need the network.
 - Rebuild the BusyCoq lib with native (coqc -native-compiler yes, or coqnative on each .vo).
 - Proof side: vm_cast_no_check -> native_cast_no_check (the kernel uses native conversion at Qed).
   Each lemma gets the overhead of OCaml code generation + ocamlopt + dynlink (usually around ~1 s).
 - CI: with coqorg/coq:8.20.1, either opam install coq-native inside the job (rebuilding coq-core+stdlib) or
   a different image with native support is needed (whether docker-coq has -native tags was not checked offline).

3. Upper-bound estimate: extract/ (not a proof)
 - Ext.v: extracts run s t n := decide_TC (TM_from_str s) [([t],n)] with ExtrOcamlBasic + ExtrOCamlInt63.
 - main.ml: runs with arguments tm T n0 and measures time. Built with ocamlfind ocamlopt (OCaml 4.14.2, no flambda,
   Uint63 from coq-core.kernel) -> tcx. All 16 machines true, negative controls (neg_T, info_Tm1) false.
 - m15 overflows the stack with a nat of 26 million elements (rerun with ulimit -s unlimited, RSS 601MB).
 - Results in extract/ratio.tsv: id baseline_Qed extract_s ... speedup it/s RSS_MB
   Total 736.0 s -> 413.2 s (1.78x). Even the extracted code runs only at about 5.0-6.4e6 it/s, dominated by memory allocation.

4. Trust
 - TCB of native_compute: Coq's native code generation (nativelambda/nativecode), the OCaml compiler
   (ocamlopt), the linker/dynlink, and the OCaml runtime. Larger than vm, and past soundness bug reports are also more common on the native side.
 - Print Assumptions does not change (native/vm casts introduce no axioms), so the difference in trust
   does not show up in Print Assumptions. It would need to be stated explicitly in the README.
 - busycoq itself has -native-compiler yes in _CoqProject and uses native_cast_no_check
   /native_compute in 101 files of verify/*.v (checked in a local clone). pubrepo currently states "native compiler is not needed".
 - The policy of bbchallenge/Coq-BB5 was not checked (no local material).

Review (2026-12-01, adversarial review; work directory coqopt/native_review/)
==========================================================================
Verdict: OK (valid as a negative conclusion, "do not use native". No new checker/proof was submitted,
      so there is no change that could harm soundness)

What was reproduced
 - Copied lib again and rebuilt on host_c (8.7 s). TM.v/TC.v/Compute.v/HashTable.v/Individual.v are byte-identical to busycoq in $SYNC,
   and BB72.v/Individual72.v/TC72.v to pubrepo/coq/framework.
 - Native not available: coqc -config on host_c bb and host_b default both give COQ_NATIVE_COMPILER_DEFAULT=no.
   Actually running the m01 proof with native_cast_no_check + -native-compiler yes gives
   "Warning: Native compiler is disabled, falling back to VM conversion test." and Qed 2.96 s (same as vm).
   Print Assumptions shows only PrimInt63.* and Uint63.eqb_refl/eqb_correct (identical to the vm version) -> as reported, the trust difference is invisible.
 - opam claims: coq-native.1 depends on rocq-native, rocq-native.2/.3 conflict with coq-core<9.2/<9.3,
   and the coq-core.8.20.1 opam has "-native-compiler" "yes" {coq-native:installed}. Checked in the local repo, as reported.
 - busycoq verify/_CoqProject has -native-compiler yes. .v files using native: 89 directly under verify/, 101 including subdirectories.
 - Re-extracted Ext.v -> tcx.ml is byte-identical. Rebuilt with ocamlfind ocamlopt (4.14.2) and ran it (systemd-run scope, 2 parallel).
   In the same session the vm_compute baseline (baseline/mXX.v compiled with our own lib) was also remeasured:
     id   vm Qed[s]  extract[s]  ratio
     m01   3.03      1.43     2.12
     m05   8.41      5.39     1.56
     m08  22.59     16.06     1.41
     m10  53.40     27.55     1.94
     m14   5.42      2.62     2.07
     m16  (93.99)   45.10     2.08  (vm value from the profile)
     Total of 5 machines 92.85 s -> 53.05 s = 1.75x (consistent with the reported 1.78x)
 - Negative controls (extracted version): neg_T(T=1000), m01 with T-1000, neg_n0 (cycler n0=1), neg_halt (halting machine), mixed-up TM
   (m01's T with m02's TM): all 5 false.

Findings (minor; the conclusion does not change)
 1. The build command for tcx is not recorded (it could be reproduced with ocamlfind ocamlopt -package coq-core.kernel,unix -linkpkg
    tcx.mli tcx.ml main.ml).
 2. The "upper bound" is a guideline, not a strict upper bound. native_compute has heavier value representations, while the ocamlopt version runs the same
    algorithm apart from erasure, so there is no reason for it to be far off.
 3. m15-type cyclers (a nat of 26 million elements via N.to_nat) also use the OCaml stack under native_compute, so
    if native were adopted, stack overflow (ulimit -s) would be an additional operational risk. Should be added to the report.
 4. The "101 files" in the report counts subdirectories (BigInt etc.).
