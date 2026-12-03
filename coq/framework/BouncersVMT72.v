(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/Bouncers.v and TM.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). Tabulated 7-state bouncer checker, see coq/framework/README.md. *)
(** * BouncersVMT72: BouncersVM72 with precomputed transition tables

    [BouncersVM.verify_bouncer_v] evaluates the R direction on [flip tm],
    a closure that calls [tm] and rebuilds the result on every step, and
    the symbolic step uses [flip tm] (L direction) or [flip (flip tm)]
    (R direction) for every rightward shift-rule substep.

    Here both the machine and its mirror image are tabulated once
    ([tab72], 14 entries) before the run, so every step is one table
    lookup in either direction.  Soundness: the new checker is proven
    equal to [verify_bouncer_lv] on a pointwise-equal machine, and
    halting is invariant under pointwise equality of transition
    functions (proved by induction, no functional extensionality).
    No new axioms. *)

From Coq Require Import Lists.List. Import ListNotations.
From Coq Require Import PArith.PArith NArith.NArith.
From BusyCoq Require Export BouncersVM72.
Set Default Goal Selector "!".

(** ** Pointwise extensionality of the iterators (no funext) *)

Lemma iter_pos_ext : forall {A} (f g : A -> option A),
  (forall a, f a = g a) -> forall p a, iter_pos f p a = iter_pos g p a.
Proof.
  intros A f g H p. induction p as [p IH | p IH |]; intros a; simpl.
  - rewrite H. destruct (g a) as [a1 |]; [| reflexivity].
    rewrite IH. destruct (iter_pos g p a1) as [a2 |]; [| reflexivity].
    apply IH.
  - rewrite IH. destruct (iter_pos g p a) as [a2 |]; [| reflexivity].
    apply IH.
  - apply H.
Qed.

Lemma iter_N_ext : forall {A} (f g : A -> option A),
  (forall a, f a = g a) -> forall n a, iter_N f n a = iter_N g n a.
Proof.
  intros A f g H [| p] a; simpl; [reflexivity | apply iter_pos_ext; exact H].
Qed.

Definition tm_eq (tm1 tm2 : TM) : Prop := forall qs, tm1 qs = tm2 qs.

Lemma substep_ext : forall tm1 tm2, tm_eq tm1 tm2 ->
  forall c, substep tm1 c = substep tm2 c.
Proof.
  intros tm1 tm2 H [q [[[] l] r]]; unfold substep;
    [destruct l | destruct r]; try reflexivity;
    unfold substep_at; rewrite H; reflexivity.
Qed.

Lemma try_shift_rule_o_ext : forall tm1 tm2, tm_eq tm1 tm2 ->
  forall q s r k n,
  try_shift_rule_o tm1 q s r k n = try_shift_rule_o tm2 q s r k n.
Proof.
  intros tm1 tm2 H q s r k n. unfold try_shift_rule_o.
  destruct (grab_tail_o r k) as [[tail rest] |]; [| reflexivity].
  rewrite (iter_N_ext _ _ (substep_ext _ _ H)). reflexivity.
Qed.

(** ** Symbolic step with an explicit mirror table [ftm] *)

Definition step_t (tm ftm : TM) (q : Q) (st : stape) (shifts : list (N * N))
    : option (Q * stape * list (N * N)) :=
  match st with
  | (L, Repeat s :: l, r) =>
    match shifts with
    | (k, n) :: shifts =>
      match try_shift_rule_o tm q s r (N.to_nat k) n with
      | Some r => Some (q, (L, l, r), shifts)
      | None => None
      end
    | [] => None
    end
  | (L, Symbol s :: l, r) =>
    match simple_step tm q s l r with
    | Some (q', st') => Some (q', st', shifts) | None => None end
  | (L, [], r) =>
    match simple_step tm q s0 [] r with
    | Some (q', st') => Some (q', st', shifts) | None => None end
  | (R, l, Repeat s :: r) =>
    match shifts with
    | (k, n) :: shifts =>
      match try_shift_rule_o ftm q s l (N.to_nat k) n with
      | Some l => Some (q, (R, l, r), shifts)
      | None => None
      end
    | [] => None
    end
  | (R, l, Symbol s :: r) =>
    match simple_step tm q s l r with
    | Some (q', st') => Some (q', st', shifts) | None => None end
  | (R, l, []) =>
    match simple_step tm q s0 l [] with
    | Some (q', st') => Some (q', st', shifts) | None => None end
  end.

Lemma step_t_eq : forall tm ftm, tm_eq ftm (flip tm) ->
  forall q st sh, step_t tm ftm q st sh = step_o tm q st sh.
Proof.
  intros tm ftm H q [[[] l] r] sh; unfold step_t, step_o.
  - reflexivity.
  - destruct r as [| [s | s] r]; try reflexivity.
    destruct sh as [| [k n] sh]; [reflexivity |].
    rewrite (try_shift_rule_o_ext _ _ H). reflexivity.
Qed.

Definition sstep_t (tm ftm : TM) (x : Q * stape * list (N * N))
    : option (Q * stape * list (N * N)) :=
  let '(q, st, sh) := x in step_t tm ftm q st sh.

Lemma sstep_t_eq : forall tm ftm, tm_eq ftm (flip tm) ->
  forall x, sstep_t tm ftm x = sstep tm x.
Proof.
  intros tm ftm H [[q st] sh]. unfold sstep_t, sstep. apply step_t_eq, H.
Qed.

Definition verify_bouncer_t (tm ftm : TM) (n0 n1 : N)
    (split : list (N * N)) (shifts : list (N * N)) : bool :=
  match iter_N (cstep_o tm) n0 starting with
  | Some (q, ([], s, r)) =>
    if eqb_sym s s0 then
      let t0 := split_tape_o (np split) r in
      match iter_N (sstep_t tm ftm) n1 (q, (L, [], t0), shifts) with
      | Some (q', (L, [], t1), _) =>
        if eqb_q q q' then
          if subsumes_o (S (length t1 + length t0)) t1 t0 then
            match n1 with
            | N0 => false
            | Npos _ => true
            end
          else false
        else false
      | _ => false
      end
    else false
  | _ => false
  end.

Lemma verify_bouncer_t_eq : forall tm ftm, tm_eq ftm (flip tm) ->
  forall n0 n1 split shifts,
  verify_bouncer_t tm ftm n0 n1 split shifts =
    verify_bouncer_lv tm n0 n1 split shifts.
Proof.
  intros tm ftm H n0 n1 split shifts.
  unfold verify_bouncer_t, verify_bouncer_lv.
  destruct (iter_N (cstep_o tm) n0 starting) as [[q [[[| x l] s] r]] |];
    try reflexivity.
  destruct (eqb_sym s s0); [| reflexivity].
  rewrite (iter_N_ext _ _ (sstep_t_eq _ _ H)). reflexivity.
Qed.

(** ** Halting is invariant under pointwise equality *)

Lemma step_ext : forall tm1 tm2, tm_eq tm1 tm2 ->
  forall c c', c -[ tm1 ]-> c' -> c -[ tm2 ]-> c'.
Proof.
  intros tm1 tm2 H c c' Hs. inversion Hs as [? ? ? ? ? ? E | ? ? ? ? ? ? E];
    subst; rewrite H in E; [apply step_left | apply step_right]; exact E.
Qed.

Lemma multistep_ext : forall tm1 tm2, tm_eq tm1 tm2 ->
  forall n c c', c -[ tm1 ]->> n / c' -> c -[ tm2 ]->> n / c'.
Proof.
  intros tm1 tm2 H n c c' Hs. induction Hs.
  - constructor.
  - econstructor; [eapply step_ext; eassumption | assumption].
Qed.

Lemma halts_ext : forall tm1 tm2, tm_eq tm1 tm2 ->
  forall c, halts tm1 c -> halts tm2 c.
Proof.
  intros tm1 tm2 H c [n [ch [Hrun Hh]]]. exists n, ch. split.
  - eapply multistep_ext; eassumption.
  - destruct ch as [q [[l s] r]]. simpl in *. rewrite <- H. exact Hh.
Qed.

(** ** Tabulation for 7 states x 2 symbols *)

Definition tab72 (tm : TM) : TM :=
  let a0 := tm (A, S0) in let a1 := tm (A, S1) in
  let b0 := tm (B, S0) in let b1 := tm (B, S1) in
  let c0' := tm (C, S0) in let c1' := tm (C, S1) in
  let d0 := tm (D, S0) in let d1 := tm (D, S1) in
  let e0 := tm (E, S0) in let e1 := tm (E, S1) in
  let f0 := tm (F, S0) in let f1 := tm (F, S1) in
  let g0 := tm (G, S0) in let g1 := tm (G, S1) in
  fun qs =>
  match qs with
  | (A, S0) => a0  | (A, S1) => a1
  | (B, S0) => b0  | (B, S1) => b1
  | (C, S0) => c0' | (C, S1) => c1'
  | (D, S0) => d0  | (D, S1) => d1
  | (E, S0) => e0  | (E, S1) => e1
  | (F, S0) => f0  | (F, S1) => f1
  | (G, S0) => g0  | (G, S1) => g1
  end.

Lemma tab72_spec : forall tm, tm_eq (tab72 tm) tm.
Proof. intros tm [[] []]; reflexivity. Qed.

Lemma tm_eq_sym : forall tm1 tm2, tm_eq tm1 tm2 -> tm_eq tm2 tm1.
Proof. intros tm1 tm2 H qs. symmetry. apply H. Qed.

(** The checker: [t] is the tabulated machine in the working direction,
    [tab72 (flip t)] its tabulated mirror image. *)
Definition verify_bouncer_t72 (tm : TM) (d : dir) (n0 n1 : N)
    (split : list (N * N)) (shifts : list (N * N)) : bool :=
  let t := match d with L => tab72 tm | R => tab72 (flip tm) end in
  verify_bouncer_t t (tab72 (flip t)) n0 n1 split shifts.

Theorem verify_bouncer_t72_correct : forall tm d n0 n1 split shifts,
  verify_bouncer_t72 tm d n0 n1 split shifts = true ->
  ~ halts tm c0.
Proof.
  intros tm d n0 n1 split shifts H. unfold verify_bouncer_t72 in H.
  rewrite verify_bouncer_t_eq in H by apply tab72_spec.
  apply verify_bouncer_lv_correct in H.
  destruct d; intro Hh.
  - apply H. eapply halts_ext; [apply tm_eq_sym, tab72_spec | exact Hh].
  - apply H. eapply halts_ext; [apply tm_eq_sym, tab72_spec |].
    apply flip_halts in Hh. exact Hh.
Qed.
