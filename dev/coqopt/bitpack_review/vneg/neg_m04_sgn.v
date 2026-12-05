Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import BP BPTC.
Lemma nh_1: ~halts (TM_from_str "1RB1RE_1RC0LF_1RD0RG_0LA1RA_1LB1RG_1LA1LB_0RB---") c0.
Proof. apply (bp_TC2_spec _ 24376004%N 928478%N 1714 R). vm_cast_no_check (eq_refl true). Time Qed.
Print Assumptions nh_1.
