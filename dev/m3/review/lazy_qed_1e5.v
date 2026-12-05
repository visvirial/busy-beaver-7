From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List. Open Scope string.
Import ListNotations.
Import Bouncers72.
Definition tm := Eval compute in (TM_from_str "1RB0RC_0LC0LE_1RE0LD_1LB0RD_0RA1LF_1LD1LG_0LE---").
Definition run (n:nat) : bool := match cmultistep tm n starting with inleft _ => true | inright _ => false end.
Time Eval lazy in run (N.to_nat 100000%N).
Lemma k4 : run (N.to_nat 10000%N) = true. Proof. Time lazy. Time reflexivity. Time Qed.
Lemma k5 : run (N.to_nat 100000%N) = true. Proof. Time lazy. Time reflexivity. Time Qed.
