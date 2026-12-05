Require Import List. Import ListNotations. Require Import NArith.
From BusyCoq Require Import Individual72 TC72.
Lemma nh_1: ~halts (TM_from_str "1RB1LF_1RC0LG_0LD0RA_1LE1LD_0RE1LB_1LF0RG_---0LA") c0.
Proof. apply (decide_TC_spec _ [([8475221%N],O)]). native_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
