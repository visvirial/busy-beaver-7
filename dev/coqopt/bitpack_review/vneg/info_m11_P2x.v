Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import BP BPTC.
Lemma nh_1: ~halts (TM_from_str "1RB---_1LC1RE_0LD1LC_0RA0LE_1RG0RF_1RA0LF_1LF0LF") c0.
Proof. apply (bp_TC2_spec _ 164559152%N 109700482%N 82 L). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
