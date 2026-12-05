Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import BP BPTC.
Lemma nh_1: ~halts (TM_from_str "1RB---_1RC0RE_1RD1RG_1LE1LB_0LF0LD_1RB1LB_0RC0RA") c0.
Proof. apply (bp_TC2_spec _ 412717643%N 205802880%N 24043 L). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
