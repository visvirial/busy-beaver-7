Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
Lemma nh_ff2: ~halts (TM_from_str "1RB0LE_0RC0RD_1LD1RA_0LA1RF_1LF0RC_1RG0RB_---1RD") c0.
Proof. apply (decide_TC_spec _ [([631702077%N],O)]). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_ff2.
