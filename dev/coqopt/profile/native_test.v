Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
Definition tm := TM_from_str "1RB1LE_1RC1RE_1LD0RA_0LE1RA_0LF0LC_1RA1LG_---0LB".
Time Eval vm_compute in decide_TC tm [([8978420%N],O)].
Time Eval native_compute in decide_TC tm [([8978420%N],O)].
Time Eval native_compute in decide_TC tm [([8978420%N],O)].
Lemma nh_1: ~halts (TM_from_str "1RB1LE_1RC1RE_1LD0RA_0LE1RA_0LF0LC_1RA1LG_---0LB") c0.
Proof. apply (decide_TC_spec _ [([8978420%N],O)]). native_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
