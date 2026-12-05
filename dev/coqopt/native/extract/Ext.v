(* Extraction proxy: NOT a proof. Measures how fast the same decide_TC code runs when compiled by ocamlopt,
   as a rough upper bound on what native_compute could reach. *)
Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
Require Extraction ExtrOcamlBasic ExtrOCamlInt63.
Definition run (s:string) (t:N) (n:nat) : bool := decide_TC (TM_from_str s) [([t],n)].
Definition nat_of_N := N.to_nat.
Extraction "tcx.ml" run nat_of_N.
