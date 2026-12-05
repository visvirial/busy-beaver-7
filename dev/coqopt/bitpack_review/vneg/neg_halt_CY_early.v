Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import BP BPTC.
Lemma nh_1: ~halts (TM_from_str "1RB0LE_1LC1RF_0RB1RD_1LE1LD_0LB0LC_0RG1RA_---1RA") c0.
Proof. apply (bp_CY2_spec _ 100000000%N 90000000%N 1%N). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
