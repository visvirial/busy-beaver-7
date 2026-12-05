Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import BP BPTC.
Lemma nh_1: ~halts (TM_from_str "1RB1LF_1LC1RF_1LD1RC_0RE0LC_0LG0RA_1RE0LE_---0LA") c0.
Proof. apply (bp_CY2_spec _ 268440364%N 5000%N 1%N). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
