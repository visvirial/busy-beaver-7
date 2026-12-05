#!/bin/bash
# usage: gen.sh picked2.txt outdir
# picked2.txt lines: TM t0 p d span   (gpulin certificate; span = visited cells at detection)
# One M_<TM with --- as HHH>.v per machine. The TC.v decider counts record events as iterations,
# so the budget is T = t0 + 3p + span + 1000 (>= 2 full record periods after t0, plus one record per visited cell).
while read tm t0 p d sp; do
  name=M_${tm//---/HHH}
  T=$((t0 + 3*p + sp + 1000))
  cat > "$2/$name.v" <<EOT
(** $tm does not halt (translated cycler).
    BB(7) holdout. gpulin Lin certificate: t0 = $t0, period = $p, shift = $d.
    Proof: BusyCoq TC decider (TC.v) instantiated for 7 states (TC72), one check after $T iterations. *)
Require Import List.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.

Definition TC_param (T:N) := [([T],O)].

Lemma nonhalt: ~halts (TM_from_str "$tm") c0.
Proof.
  apply (decide_TC_spec _ (TC_param ${T}%N)).
  vm_cast_no_check (eq_refl true).
Time Qed.

Print Assumptions nonhalt.
EOT
done < "$1"
