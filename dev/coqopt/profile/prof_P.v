Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From Prof Require Import Prof0.
(* bench m08: T = 52754116, P = 26376059 *)
Definition tm := TM_from_str "1RB1LF_1RC0RB_1LD1RF_1LE0LD_1LF1LG_1LA0LB_0RF---".
Definition T := 52754116%N.
Definition P := 26376059%N.
Time Definition st := Eval vm_compute in
  match TC_state.upds tm TC_state.T0 T with inl x => x | inr (x,_) => x end.
Time Eval vm_compute in (List.length st.(TC_state.hs), tlen st.(TC_state.bc)).
Time Eval vm_compute in TC_state.check_TC_2 st.(TC_state.hs).
Time Eval vm_compute in (let '(a,b,_,_) := snd (BoundedConfig.steps' tm st.(TC_state.bc) P) in (a,b)).
Time Eval vm_compute in TC_state.check_TC tm st.
Time Eval vm_compute in (match BoundedConfig.progress tm st.(TC_state.bc) P with inl x => tlen x | inr _ => O end).
Time Eval vm_compute in (match bare tm P with inl x => true | inr _ => false end).
Time Eval vm_compute in fst (TC_state.decide tm [([T],O)]).
