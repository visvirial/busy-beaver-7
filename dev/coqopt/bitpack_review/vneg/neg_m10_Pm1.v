Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import BP BPTC.
Lemma nh_1: ~halts (TM_from_str "1RB1LF_0RC1RG_1RD1RA_1RE1RC_0LA0RB_1RC0LF_1LC---") c0.
Proof. apply (bp_TC2_spec _ 166647997%N 65%N 6 R). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
