Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
Lemma nh_ff1: ~halts (TM_from_str "1RB0LD_0RC1RG_1RD---_1LE1LA_0RF1LD_1RA0RG_1RF1RA") c0.
Proof. apply (decide_TC_spec _ [([477578704%N],O)]). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_ff1.
