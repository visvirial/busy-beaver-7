(* Profiling helpers: variants of the TC.v inner loop, to be timed with Time Eval vm_compute. *)
Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BusyCoq Require Import HashTable Eqb.
Require Uint63.
Import HashConcat.
Import BoundedConfig.

(* bare step: same tape representation as BoundedConfig, extends tape with s0 on nil (like ht_r in step') *)
Definition bstep (tm:TM) (x:BoundedConfig.T) : BoundedConfig.T + BoundedConfig.T :=
  let (l,r,s,sgn):=x in
  let (m,r0):=ht_r r in
  match tm (s,m) with
  | None => inr x
  | Some (m',sgn',s') =>
    if dir_eqb sgn sgn' then inl (Build_T (m'::l) r0 s' sgn')
    else inl (Build_T (m'::r0) l s' sgn')
  end.
Definition bare tm n := N_iter_until (bstep tm) (inl BoundedConfig.T0) n.

(* bare step + uint63 step counter *)
Definition cstep (tm:TM) (x:BoundedConfig.T*Uint63.int) :=
  let (x0,t):=x in
  match bstep tm x0 with inl y => inl (y,Uint63.succ t) | inr y => inr (y,t) end.
Definition bare_cnt tm n := N_iter_until (cstep tm) (inl (BoundedConfig.T0,Uint.uint_0)) n.

(* bare step + counter + the per-step hash of TC_state.upd ((hash (s,m)) ## h0, 3 hash_concat) *)
Definition hstep (tm:TM) (x:BoundedConfig.T*Uint63.int*hash_t) :=
  let '(x0,t,h0):=x in
  let (l,r,s,sgn):=x0 in
  let (m,r0):=ht_r r in
  match tm (s,m) with
  | None => inr x
  | Some (m',sgn',s') =>
    let h := (hash (s,m)) ## h0 in
    if dir_eqb sgn sgn' then inl (Build_T (m'::l) r0 s' sgn', Uint63.succ t, h)
    else inl (Build_T (m'::r0) l s' sgn', Uint63.succ t, h)
  end.
Definition bare_hash tm n := N_iter_until (hstep tm) (inl (BoundedConfig.T0,Uint.uint_0,hv1)) n.

(* same, but hash with the instance inlined (no typeclass dictionary at run time) *)
Definition hstep2 (tm:TM) (x:BoundedConfig.T*Uint63.int*hash_t) :=
  let '(x0,t,h0):=x in
  let (l,r,s,sgn):=x0 in
  let (m,r0):=ht_r r in
  match tm (s,m) with
  | None => inr x
  | Some (m',sgn',s') =>
    let h := (hv1 ## q_hash s ## sym_hash m) ## h0 in
    if dir_eqb sgn sgn' then inl (Build_T (m'::l) r0 s' sgn', Uint63.succ t, h)
    else inl (Build_T (m'::r0) l s' sgn', Uint63.succ t, h)
  end.
Definition bare_hash2 tm n := N_iter_until (hstep2 tm) (inl (BoundedConfig.T0,Uint.uint_0,hv1)) n.

(* loop overhead only *)
Definition loop_only n := N_iter_until (fun t:Uint63.int => @inl _ unit (Uint63.succ t)) (inl Uint.uint_0) n.

Definition out {A B} (f:A->Uint63.int) (x:A+B) := match x with inl a => f a | inr _ => Uint.uint_0 end.
Definition tlen (x:BoundedConfig.T) := (List.length x.(BoundedConfig.l) + List.length x.(BoundedConfig.r))%nat.
