Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From Prof Require Import Prof0.
Definition tm := TM_from_str "1RB---_1LC1RE_1LD0LC_1RB1LD_1RF1RG_1RG0RA_1RD0RB".
Definition N := 20000000%N.
Definition isl {A B} (x:A+B) := match x with inl _ => true | inr _ => false end.
Time Eval vm_compute in isl (loop_only N).
Time Eval vm_compute in isl (bare tm N).
Time Eval vm_compute in isl (bare_cnt tm N).
Time Eval vm_compute in isl (bare_hash tm N).
Time Eval vm_compute in isl (bare_hash2 tm N).
Time Eval vm_compute in isl (TC_state.upds tm TC_state.T0 N).
Time Eval vm_compute in fst (TC_state.decide tm [([N],O)]).
Time Eval vm_compute in isl (bare tm N).
Time Eval vm_compute in isl (TC_state.upds tm TC_state.T0 N).
Time Eval vm_compute in (match TC_state.upds tm TC_state.T0 N with inl x => (List.length x.(TC_state.hs), tlen x.(TC_state.bc)) | _ => (O,O) end).
