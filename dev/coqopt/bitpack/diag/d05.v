Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BitPack Require Import Chunk BP BPTC.
Definition tm0 := TM_from_str "1RB1RA_1LC0RA_1LD0LC_0LE0LB_1LA0LF_0RA1LG_1LA---".
Definition tm := fflip tm0.
Definition bcT := match reach tm 22326716%N with Some y => TC_state.bc y | None => BoundedConfig.T0 end.
Time Eval vm_compute in (N.of_nat (List.length (BoundedConfig.l bcT)), N.of_nat (List.length (BoundedConfig.r bcT)), BoundedConfig.sgn bcT).
Definition P := N_to_int 5024286%N.
Definition tb := build_tabs tm.
Time Eval vm_compute in (let '(LL,h,RR) := canon0 bcT in depth tm tb (BoundedConfig.s bcT) LL h RR P).
Time Eval vm_compute in tcR tm P bcT.
