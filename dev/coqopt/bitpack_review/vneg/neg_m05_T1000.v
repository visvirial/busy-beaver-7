Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import BP BPTC.
Lemma nh_1: ~halts (TM_from_str "1RB1RA_1LC0RA_1LD0LC_0LE0LB_1LA0LF_0RA1LG_1LA---") c0.
Proof. apply (bp_TC2_spec _ 1000%N 5024286%N 33234 L). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
