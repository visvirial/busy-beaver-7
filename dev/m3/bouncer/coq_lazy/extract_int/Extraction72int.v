(** Variant of ../extract/Extraction72.v: nat extracted to OCaml native int (ExtrOcamlNatInt).
    Faster, but adds trust in the nat->int realization (no overflow: all values < 2^31 here). *)
From Coq Require Extraction.
Require Import ExtrOcamlBasic ExtrOcamlNatInt ExtrOcamlString ExtrOCamlInt63.
From Coq Require Import String.
From BusyCoq Require Import Basic72 Individual72.
Import Bouncers72.
Definition vb (s : string) (d : dir) (n0 n1 : nat) (sp sh : list (nat * nat)) : bool :=
  verify_bouncer (TM_from_str s) d n0 n1 sp sh.
Extraction Language OCaml.
Extraction "bext.ml" vb.
