Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
Require Bench.m13 Bench.m15.
From BitPack Require BP BPTC.
Locate halts. Locate c0. Locate TM_from_str.
Check Bench.m13.nh_1.
(* the statement, with every name fully qualified to busycoq's TM functor instance *)
Definition chk13 : ~ BusyCoq.TC72.TC72.TM.halts (BusyCoq.Individual72.TM_from_str "1RB---_1RC0RE_1RD1RG_1LE1LB_0LF0LD_1RB1LB_0RC0RA") BusyCoq.TC72.TC72.TM.c0 := Bench.m13.nh_1.
Definition chk15 : ~ BusyCoq.TC72.TC72.TM.halts (BusyCoq.Individual72.TM_from_str "1RB0RC_0RC1RF_1LD1RA_0LE0LD_0RB1LD_1RB0RG_1RD---") BusyCoq.TC72.TC72.TM.c0 := Bench.m15.nh_1.
Print BusyCoq.TC72.TC72.TM.halts. Print BusyCoq.TC72.TC72.TM.c0.
Print Assumptions chk13. Print Assumptions chk15.
Print Assumptions BPTC.bp_TC2_spec. Print Assumptions BPTC.bp_CY2_spec.
About BPTC.bp_TC2_spec. About BPTC.bp_CY2_spec.
