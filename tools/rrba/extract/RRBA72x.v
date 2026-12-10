(* Extraction of the RRBA decider of coq/framework/RRBA72.v (busycoq verify/RRBA.v instantiated with BB72) for the
   RRBA run (tools/rrba/). The extracted function is the very boolean that the proof files evaluate by vm_compute:
   rrba72_run s b0 b1 n_skip loop1 k T = RRBA72.decide_loop2 (TM_from_str s) (b0, b1) 1 n_skip loop1 k T,
   which is what RRBA72.decide_loop1_spec' (loop1 = true) and RRBA72.decide_loop2_spec' (loop1 = false) require to be
   true. Nothing here is trusted by the Coq claims; the runner only selects machines and parameters. *)
Require Import String.
From BusyCoq Require Import RRBA72.
From BusyCoq Require Import Individual72.
Definition rrba72_run (s:string) (b0 b1:PrimInt63.int) (n_skip:nat) (loop1:bool) (k maxT:PrimInt63.int) : bool :=
  RRBA72.decide_loop2 (TM_from_str s) (b0, b1) 1%nat n_skip loop1 k maxT.
Require Import Extraction ExtrOCamlInt63 ExtrOCamlPArray ExtrOcamlNativeString.
Extract Constant PArray.array "'a" => "'a Parray.t".
Extraction NoInline PArray.array.
Extraction "rrba72" rrba72_run.
