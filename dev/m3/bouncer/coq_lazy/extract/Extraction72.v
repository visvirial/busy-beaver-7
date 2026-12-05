(** OCaml extraction of meithecatte's Bouncers.verify_bouncer instantiated at BB72
    (same trust model as busycoq/verify/Extraction.v for BB5: Peano nat, nat_of_int). *)
From Coq Require Extraction.
Require Import ExtrOcamlBasic ExtrOcamlIntConv ExtrOcamlString ExtrOCamlInt63.
From Coq Require Import String.
From BusyCoq Require Import Basic72 Individual72.
Import Bouncers72.

(** Entry point: parse the TM with the same TM_from_str used by the Coq lemmas. *)
Definition vb (s : string) (d : dir) (n0 n1 : nat) (sp sh : list (nat * nat)) : bool :=
  verify_bouncer (TM_from_str s) d n0 n1 sp sh.

Extraction Language OCaml.
Extraction "bext.ml" nat_of_int vb.
