(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/RRBA.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). RRBA decider with a faster loop search, see coq/framework/README.md. *)
(* busycoq's decide_loop2 runs the rule simulator (run0), searches the list of rules for loops (find_all_loop1,
   find_loop2) and then checks the loops it found (check_loop2', solve_rule4, rule4_check_sigma_score). Its soundness
   proof uses nothing about the search, so the search may be replaced by any function: decide_with takes it as an
   argument, and decide_with_spec holds for all of them.

   fsearch below finds the same loops as busycoq's search unless two linear hashes collide. It first tabulates, per
   rule, one key (states and directions) and linear hashes of the segment lengths and of the two links, and then
   compares single integers where find_all_loop1 recomputes and compares the lengths of eight lists for every pair
   (rule, period).
   A wrong answer of fsearch could only make the check fail. *)
From BusyCoq Require Import RRBA72.
From BusyCoq Require Import Individual72.
Require Import NArith ZArith List Bool.

Module RRBAFast.
Import RRBA72.

Definition decide_with (tm:TM) (search:State -> option (list (list loop1_t))) (k maxT:PrimInt63.int):bool :=
match run0 tm maxT maxT with
| Some (_,st) =>
  match search st with
  | Some ctx =>
    match check_loop2' st ctx k with
    | Some ls =>
      let (loop2,loop2r):=split ls in
      match solve_rule4 st ctx k loop2 loop2r with
      | Some _ => rule4_check_sigma_score loop2
      | None => false
      end
    | None => false
    end
  | None => false
  end
| None => false
end.

Lemma decide_with_spec tm search k maxT:
  decide_with tm search k maxT = true -> ~RRBA72.TM.halts tm RRBA72.TM.c0.
Proof.
  unfold decide_with. intros H.
  pose proof (run0_spec tm maxT maxT) as H0. destruct (run0 tm maxT maxT) as [[u st]|]; [|discriminate].
  destruct (search st) as [ctx|]; [|discriminate].
  destruct (check_loop2' st ctx k) as [ls|]; [|discriminate].
  destruct (split ls) as [l1 l2].
  pose proof (fun a => solve_rule4_spec st ctx k tm a l1 l2) as Hr4.
  destruct (solve_rule4 st ctx k l1 l2); [|discriminate].
  pose proof (rule4_check_sigma_score_spec tm l1) as H2. rewrite H in H2.
  apply H2, Hr4. inversion H0. assumption.
Qed.

(* per rule: one key (states, directions) and linear hashes of the segment lengths and of the two links *)
Local Notation int := PrimInt63.int.
Local Notation "a +! b" := (PrimInt63.add a b) (at level 50, left associativity).
Local Notation "a -! b" := (PrimInt63.sub a b) (at level 50, left associativity).
Local Notation "a *! b" := (PrimInt63.mul a b) (at level 40, left associativity).
Local Notation "a =! b" := (PrimInt63.eqb a b) (at level 70).
Local Notation "a .[! i ]" := (PArray.get a i) (at level 2, left associativity).
Definition i0 : int := Eval compute in Uint63.of_Z 0.
Definition i1:int := Eval compute in Uint63.of_Z 1.
Definition i2:int := Eval compute in Uint63.of_Z 2.
Definition i4:int := Eval compute in Uint63.of_Z 4.
Definition i16:int := Eval compute in Uint63.of_Z 16.
Definition r1:int := Eval compute in Uint63.of_Z 2654435761987654321.
Fixpoint len63 {A} (l:list A) (n:int):int := match l with nil => n | cons _ t => len63 t (n +! i1) end.
Definition qi (q:BB72.Q):int := Eval compute in match q with BB72.A => Uint63.of_Z 0 | BB72.B => Uint63.of_Z 1
  | BB72.C => Uint63.of_Z 2 | BB72.D => Uint63.of_Z 3 | BB72.E => Uint63.of_Z 4 | BB72.F => Uint63.of_Z 5
  | BB72.G => Uint63.of_Z 6 end.
Definition cx (c:Config0.T) (k h:int):int*int :=
  let '(l,r,s,sgn) := c in
  (k *! i16 +! (qi s *! i2 +! match sgn with L => i0 | R => i1 end), (h *! r1 +! len63 l i0) *! r1 +! len63 r i0).
Fixpoint fill (info:PArray.array (option Rule0.info_t)) (K H Z:PArray.array int) (i:int) (n:nat) :=
  match n with
  | O => (K,H,Z)
  | S n =>
    if PrimInt63.leb (PArray.length info) i then (K,H,Z) else
    match info.[!i] with
    | None => fill info (PArray.set K i (i0 -! i -! i1)) H Z (i +! i1) n
    | Some (x,(a,b,c,d),(z0,z1)) =>
      let '(k,h) := cx (fst x) i0 i0 in let '(k,h) := cx (snd x) k h in
      let h := (((h *! r1 +! len63 a i0) *! r1 +! len63 b i0) *! r1 +! len63 c i0) *! r1 +! len63 d i0 in
      fill info (PArray.set K i k) (PArray.set H i h) (PArray.set Z i (z0 *! r1 +! z1)) (i +! i1) n
    end
  end.
Section S.
Variables K H Z:PArray.array int.
Definition at1 (i d:int):bool :=
  let k := K.[!i] in let j1 := i -! d in
  if k =! K.[!j1] then
    let j2 := j1 -! d in
    if k =! K.[!j2] then
      let j3 := j2 -! d in
      if k =! K.[!j3] then
        let h1 := H.[!j1] in let h2 := H.[!j2] in let e := h1 -! h2 in
        if (H.[!i] -! h1) =! e then if (h2 -! H.[!j3]) =! e then
          let z1 := Z.[!j1] in let z2 := Z.[!j2] in let f := z1 -! z2 in
          ((Z.[!i] -! z1) -! f) =! (f -! (z2 -! Z.[!j3]))
        else false else false
      else false
    else false
  else false.
Fixpoint ck (i d:int) (n:nat):bool := match n with O => true | S n => if at1 i d then ck (i -! i1) d n else false end.
Fixpoint expand (i d:int) (d':nat) (n:nat):int :=
  match n with O => i | S n => if ck (i +! d) d d' then expand (i +! d) d d' n else i end.
Fixpoint find1 (i d p:int) (d':nat) (n:nat):option (int*nat) :=
  if PrimInt63.ltsb (i -! d *! i4) p then None else
  match n with O => None | S n => if ck i d d' then Some (d,d') else find1 i (d +! i1) p (S d') n end.
Fixpoint all0 (mb:int*int) (len i p:int) (n:nat) (ls:list loop1_t):list loop1_t :=
  if PrimInt63.leb len i then ls else
  match n with
  | O => ls
  | S n =>
    match find1 i i1 p 1 n with
    | Some (d,d') =>
      let j0 := i -! d *! i4 in let j1 := expand i d d' n in let b := PrimInt63.div (j1 -! j0) d in
      if (PrimInt63.ltsb b (fst mb) && PrimInt63.ltsb d (snd mb))%bool then all0 mb len (d +! j1) p n ls
      else all0 mb len (j1 +! i1) j1 n ((p,j0 -! p,d,b)::ls)
    | None => all0 mb len (i +! i1) p n ls
    end
  end.
End S.
Definition find_all (st:State) (mb:int*int):list loop1_t :=
  let info := st.(rule0_info) in let len := PArray.length info in
  let mk := fun _:unit => PArray.make len i0 in
  let '(K,H,Z) := fill info (mk tt) (mk tt) (mk tt) i0 BusyCoq.RRBA.MAXT in
  all0 K H Z mb len i1 i0 BusyCoq.RRBA.MAXT nil.
Definition fsearch (mb:int*int) (n_skip:nat) (l1:bool) (st:State) := find_loop2 1%nat n_skip l1 (find_all st mb).
End RRBAFast.

(* the counterparts of rrba72_loop1_correct and rrba72_loop2_correct, with the same arguments *)
Theorem rrba72_fast1_correct : forall tm (min_b : nat * nat) (n_skip k : nat) (maxT : N),
  RRBAFast.decide_with tm
    (RRBAFast.fsearch (RRBA72.nat2int (fst min_b), RRBA72.nat2int (snd min_b)) n_skip true)
    (Uint63.of_Z (Z.of_nat k)) (Uint63.of_Z (Z.of_N maxT)) = true ->
  ~ halts tm c0.
Proof. intros tm min_b n_skip k maxT H Hh. exact (RRBAFast.decide_with_spec tm _ _ _ H (halts_IR tm Hh)). Qed.

Theorem rrba72_fast2_correct : forall tm (min_b : nat * nat) (n_skip k : nat) (maxT : N),
  RRBAFast.decide_with tm
    (RRBAFast.fsearch (RRBA72.nat2int (fst min_b), RRBA72.nat2int (snd min_b)) n_skip false)
    (Uint63.of_Z (Z.of_nat k)) (Uint63.of_Z (Z.of_N maxT)) = true ->
  ~ halts tm c0.
Proof. intros tm min_b n_skip k maxT H Hh. exact (RRBAFast.decide_with_spec tm _ _ _ H (halts_IR tm Hh)). Qed.
