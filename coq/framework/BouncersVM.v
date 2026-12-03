(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/Bouncers.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt): same certificate semantics, proofs follow Bouncers.v. See coq/framework/README.md. *)
(** * BouncersVM: a vm_compute-friendly checker for bouncer certificates

    Same certificate semantics as meithecatte's [Bouncers.verify_bouncer]
    (busycoq/verify/Bouncers.v), but every function that is evaluated is a
    plain (structural) Fixpoint returning [option]/[bool]: no [Program],
    no sig types, no well-founded recursion.  Step counts are binary [N]
    and are iterated with a positive-indexed loop, so the n0 prefix runs at
    vm speed.  Soundness is proven by relating each new function to the
    original one (or to the original lemmas), reusing the proof structure
    of Bouncers.v. *)

From Coq Require Import Bool.Bool.
From Coq Require Import Arith.Arith.
From Coq Require Import Lia.
From Coq Require Import Lists.List. Import ListNotations.
From Coq Require Import PArith.PArith NArith.NArith.
From BusyCoq Require Export Bouncers.
Set Default Goal Selector "!".

(** Generic binary-indexed iteration of a partial function. *)
Section Iter.
  Context {A : Type} (f : A -> option A).

  Fixpoint iter_nat (n : nat) (a : A) : option A :=
    match n with
    | 0 => Some a
    | S n => match f a with Some a' => iter_nat n a' | None => None end
    end.

  Fixpoint iter_pos (p : positive) (a : A) : option A :=
    match p with
    | xH => f a
    | xO p =>
      match iter_pos p a with Some a' => iter_pos p a' | None => None end
    | xI p =>
      match f a with
      | Some a1 =>
        match iter_pos p a1 with Some a' => iter_pos p a' | None => None end
      | None => None
      end
    end.

  Definition iter_N (n : N) (a : A) : option A :=
    match n with
    | N0 => Some a
    | Npos p => iter_pos p a
    end.

  Lemma iter_nat_add : forall m n a,
    iter_nat (m + n) a =
      match iter_nat m a with Some a' => iter_nat n a' | None => None end.
  Proof.
    induction m; intros; simpl.
    - reflexivity.
    - destruct (f a); auto.
  Qed.

  Lemma iter_pos_nat : forall p a, iter_pos p a = iter_nat (Pos.to_nat p) a.
  Proof.
    induction p; intros a.
    - rewrite Pos2Nat.inj_xI. cbn [iter_pos iter_nat].
      destruct (f a) as [a1 |]; auto.
      replace (2 * Pos.to_nat p) with (Pos.to_nat p + Pos.to_nat p) by lia.
      rewrite iter_nat_add, IHp.
      destruct (iter_nat (Pos.to_nat p) a1); auto.
    - rewrite Pos2Nat.inj_xO. cbn [iter_pos].
      replace (2 * Pos.to_nat p) with (Pos.to_nat p + Pos.to_nat p) by lia.
      rewrite iter_nat_add, IHp.
      destruct (iter_nat (Pos.to_nat p) a); auto.
    - rewrite Pos2Nat.inj_1. cbn [iter_pos iter_nat]. destruct (f a); auto.
  Qed.

  Lemma iter_N_nat : forall n a, iter_N n a = iter_nat (N.to_nat n) a.
  Proof.
    intros [| p] a; simpl.
    - reflexivity.
    - apply iter_pos_nat.
  Qed.
End Iter.

Module BouncersVM (Ctx : Ctx).
  Module B := Bouncers Ctx. Export B.

Local Hint Constructors matches : core.
Local Hint Resolve match_map match_map_firstn match_repeat_firstn
  match_repeat_more repeat_empty match_map_app : core.

(** ** The concrete prefix (n0 steps) *)

Definition cstep_o (tm : TM) (c : Q * ctape) : option (Q * ctape) :=
  match c with
  | (q, (l, s, r)) =>
    match tm (q, s) with
    | Some (s', L, q') => Some (q', left (l, s', r))
    | Some (s', R, q') => Some (q', right (l, s', r))
    | None => None
    end
  end.

Lemma cstep_o_spec : forall tm c c',
  cstep_o tm c = Some c' -> lift c -[ tm ]-> lift c'.
Proof.
  intros tm [q [[l s] r]] c' H. simpl in H.
  destruct (tm (q, s)) as [[[s' []] q'] |] eqn:E; inverts H.
  - apply step_left_lift. assumption.
  - apply step_right_lift. assumption.
Qed.

Lemma iter_cstep_spec : forall tm n c c',
  iter_nat (cstep_o tm) n c = Some c' -> lift c -[ tm ]->> n / lift c'.
Proof.
  induction n; intros c c' H; simpl in H.
  - inverts H. constructor.
  - destruct (cstep_o tm c) as [c1 |] eqn:E; try discriminate.
    econstructor.
    + apply cstep_o_spec. exact E.
    + apply IHn. exact H.
Qed.

(** ** Splitting *)

Fixpoint split_tape_o (xs : list (nat * nat)) (t : list Sym) : list segment :=
  match xs with
  | [] => map Symbol t
  | (nt, nr) :: xs =>
    map Symbol (firstn nt t) ++
      Repeat (firstn nr (skipn nt t)) :: split_tape_o xs (skipn nr (skipn nt t))
  end.

Lemma split_tape_o_spec : forall xs t, split_tape_o xs t ~ t.
Proof.
  induction xs as [| [nt nr] xs IH]; intros t; simpl.
  - apply match_map.
  - apply match_map_firstn. apply match_repeat_firstn. apply IH.
Qed.

(** ** Alignment, with the cycle as a plain pair *)

Definition pc_hd (c : list Sym * list Sym) : Sym :=
  match c with
  | (x :: _, _) => x
  | ([], x :: _) => x
  | ([], []) => s0
  end.

Definition pc_get (c : list Sym * list Sym) : list Sym :=
  let (xs, ys) := c in firstn (length ys) (xs ++ ys).

Definition pc_next (c : list Sym * list Sym) : list Sym * list Sym :=
  match c with
  | ([], x :: ys) => (ys, x :: ys)
  | ([], []) => ([], [])
  | (x :: xs, ys) => (xs, ys)
  end.

Fixpoint palign' (c : list Sym * list Sym) (s : list segment) : list segment :=
  match s with
  | Symbol x :: s' =>
    if eqb_sym x (pc_hd c) then
      Symbol x :: palign' (pc_next c) s'
    else
      Repeat (pc_get c) :: s
  | _ => Repeat (pc_get c) :: s
  end.

Definition palign (xs : list Sym) (s : list segment) : list segment :=
  match xs with
  | [] => s
  | _ => palign' (xs, xs) s
  end.

Lemma pc_hd_eq : forall cyc : Cycle, pc_hd (proj1_sig cyc) = cyc_hd cyc.
Proof.
  intros [[xs ys] [H1 H2]]. destruct xs, ys; try contradiction; reflexivity.
Qed.

Lemma pc_get_eq : forall cyc : Cycle, pc_get (proj1_sig cyc) = cyc_get cyc.
Proof. intros [[xs ys] H]. reflexivity. Qed.

Lemma pc_next_eq : forall cyc : Cycle,
  pc_next (proj1_sig cyc) = proj1_sig (cyc_next cyc).
Proof.
  intros [[xs ys] [H1 H2]]. destruct xs, ys; try contradiction; reflexivity.
Qed.

Lemma palign'_eq : forall s cyc, palign' (proj1_sig cyc) s = align' cyc s.
Proof.
  induction s as [| x s IH]; intros cyc; simpl.
  - rewrite pc_get_eq. reflexivity.
  - destruct x as [ys | y].
    + rewrite pc_get_eq. reflexivity.
    + rewrite pc_hd_eq.
      destruct (eqb_sym y (cyc_hd cyc)).
      * rewrite pc_next_eq, IH. reflexivity.
      * rewrite pc_get_eq. reflexivity.
Qed.

Lemma palign_correct : forall s t xs,
  Repeat xs :: s ~ t -> palign xs s ~ t.
Proof.
  intros s t xs H. destruct xs as [| x xs].
  - simpl. apply repeat_empty_destruct. exact H.
  - unfold palign.
    assert (Hne : x :: xs <> []) by discriminate.
    change (x :: xs, x :: xs) with (proj1_sig (@cycle (x :: xs) Hne)).
    rewrite palign'_eq.
    apply align'_correct. rewrite cyc_get_cycle. exact H.
Qed.

(** ** Plain prefix stripping *)

Fixpoint strip_prefix_o (xs ys : list Sym) : option (list Sym) :=
  match xs, ys with
  | [], ys => Some ys
  | _, [] => None
  | x :: xs, y :: ys =>
    if eqb_sym x y then strip_prefix_o xs ys else None
  end.

Lemma strip_prefix_o_spec : forall xs ys zs,
  strip_prefix_o xs ys = Some zs -> ys = xs ++ zs.
Proof.
  induction xs as [| x xs IH]; intros ys zs H; simpl in H.
  - inverts H. reflexivity.
  - destruct ys as [| y ys]; try discriminate.
    destruct (eqb_sym x y); try discriminate. subst y.
    simpl. f_equal. apply IH. exact H.
Qed.

Fixpoint grab_tail_o (s : list segment) (k : nat) {struct k}
    : option (list Sym * list segment) :=
  match k with
  | 0 => Some ([], s)
  | S k =>
    match s with
    | Symbol x :: s =>
      match grab_tail_o s k with
      | Some (tail, rest) => Some (x :: tail, rest)
      | None => None
      end
    | _ => None
    end
  end.

Lemma grab_tail_o_spec : forall k s tail rest,
  grab_tail_o s k = Some (tail, rest) -> map Symbol tail ++ rest = s.
Proof.
  induction k; intros s tail rest H; simpl in H.
  - inverts H. reflexivity.
  - destruct s as [| [ys | x] s]; try discriminate.
    destruct (grab_tail_o s k) as [[tail' rest'] |] eqn:E; try discriminate.
    inverts H. simpl. f_equal. apply IHk. exact E.
Qed.

Fixpoint strip_sym_prefix_o (s : list Sym) (u : list segment)
    : option (list segment) :=
  match s with
  | [] => Some u
  | x :: s =>
    match u with
    | Symbol x' :: u =>
      if eqb_sym x x' then strip_sym_prefix_o s u else None
    | _ => None
    end
  end.

Lemma strip_sym_prefix_o_spec : forall s u u',
  strip_sym_prefix_o s u = Some u' -> u = map Symbol s ++ u'.
Proof.
  induction s as [| x s IH]; intros u u' H; simpl in H.
  - inverts H. reflexivity.
  - destruct u as [| [ys | x'] u]; try discriminate.
    destruct (eqb_sym x x'); try discriminate. subst x'.
    simpl. f_equal. apply IH. exact H.
Qed.

(** ** Shift rules *)

Lemma submultistep_iter : forall tm n c,
  submultistep tm n c = iter_nat (substep tm) n c.
Proof.
  induction n; intros c; simpl.
  - reflexivity.
  - destruct (substep tm c); auto.
Qed.

Definition try_shift_rule_o (tm : TM) (q : Q) (s : list Sym) (r : list segment)
    (k : nat) (n : N) : option (list segment) :=
  match grab_tail_o r k with
  | Some (tail, rest) =>
    match iter_N (substep tm) n (q, (L, s, tail)) with
    | Some (q', (L, [], r')) =>
      if eqb_q q q' then
        match strip_prefix_o tail r' with
        | Some s' =>
          match n with
          | N0 => None
          | Npos _ => Some (map Symbol tail ++ palign s' rest)
          end
        | None => None
        end
      else
        None
    | _ => None
    end
  | None => None
  end.

Lemma try_shift_rule_o_some : forall tm q s l r r' k n t,
  try_shift_rule_o tm q s r k n = Some r' ->
  (L, Repeat s :: l, r) ~~ t ->
  exists t', (L, l, r') ~~ t' /\
    lift (q;; undir t) -[ tm ]->+ lift (q;; undir t').
Proof.
  introv H Hmatch. unfold try_shift_rule_o in H.
  destruct (grab_tail_o r k) as [[tail rest] |] eqn:Hgrab; try discriminate.
  apply grab_tail_o_spec in Hgrab. subst r.
  rewrite iter_N_nat, <- submultistep_iter in H.
  destruct (submultistep tm (N.to_nat n) (q, (L, s, tail)))
    as [[q'' [[[] []] r'']] |] eqn:Hstep; try discriminate.
  destruct (eqb_q q q'') as [E |]; try discriminate. subst q''.
  destruct (strip_prefix_o tail r'') as [s' |] eqn:Hs; try discriminate.
  apply strip_prefix_o_spec in Hs. subst r''.
  destruct n as [| p]; try discriminate. inverts H.
  assert (Hn : exists m, N.to_nat (Npos p) = S m)
    by (exists (pred (Pos.to_nat p)); simpl; lia).
  destruct Hn as [m Hm]. rewrite Hm in Hstep.
  eapply shiftrule_left in Hstep; try eassumption.
  destruct Hstep as [[[d l'] r'] [[E [Hl Hr]] Hrun]]. subst d.
  apply match_map_destruct in Hr. destruct Hr as [r1 [Er Hr]]. subst r'.
  exists (L, l', tail ++ r1). split; [| exact Hrun].
  split; [reflexivity |]. split; [exact Hl |].
  apply match_map_app. apply palign_correct. exact Hr.
Qed.

(** ** Symbolic steps *)

Definition step_o (tm : TM) (q : Q) (st : stape) (shifts : list (N * N))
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
      match try_shift_rule_o (flip tm) q s l (N.to_nat k) n with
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

(** Axiom-free replacement of [unflip_progress] (which goes through
    [flip_involutive] and therefore functional extensionality). *)
Lemma unflip_some : forall tm q s s' d q',
  flip tm (q, s) = Some (s', d, q') -> tm (q, s) = Some (s', flip_dir d, q').
Proof.
  introv H. unfold flip in H.
  destruct (tm (q, s)) as [[[s1 d1] q1] |]; inverts H.
  destruct d1; reflexivity.
Qed.

Lemma unflip_step_nf : forall tm c c',
  c -[ flip tm ]-> c' -> flip_conf c -[ tm ]-> flip_conf c'.
Proof.
  introv H. inverts H as E; apply unflip_some in E;
    [apply step_right | apply step_left]; exact E.
Qed.

Lemma unflip_progress_nf : forall tm c c',
  c -[ flip tm ]->+ c' -> flip_conf c -[ tm ]->+ flip_conf c'.
Proof.
  introv H. induction H.
  - apply progress_base. apply unflip_step_nf. assumption.
  - eapply progress_step; [apply unflip_step_nf; eassumption | assumption].
Qed.

Lemma step_o_some : forall tm q q' st st' shifts shifts' t,
  step_o tm q st shifts = Some (q', st', shifts') ->
  st ~~ t ->
  exists t', st' ~~ t' /\
    lift (q;; undir t) -[ tm ]->+ lift (q';; undir t').
Proof.
  introv H Hmatch.
  destruct st as [[[] l] r]; simpl in H.
  - (* L *)
    destruct l as [| [s | s] l].
    + destruct t as [[d lt] rt]; destruct Hmatch as [E [Hl Hr]]; subst d.
      destruct (simple_step tm q s0 [] r) as [[qq stt] |] eqn:Hs; inverts H.
      inverts Hl.
      eapply simple_step_some in Hs; eauto.
    + destruct shifts as [| [k n] shifts]; try discriminate.
      destruct (try_shift_rule_o tm q s r (N.to_nat k) n) as [r' |] eqn:E;
        inverts H.
      eapply try_shift_rule_o_some in E; eassumption.
    + destruct t as [[d lt] rt]; destruct Hmatch as [E [Hl Hr]]; subst d.
      destruct (simple_step tm q s l r) as [[qq stt] |] eqn:Hs; inverts H.
      inverts Hl as Hl.
      eapply simple_step_some in Hs; eauto.
  - (* R *)
    destruct r as [| [s | s] r]; destruct t as [[d lt] rt].
    + destruct Hmatch as [E [Hl Hr]]; subst d.
      destruct (simple_step tm q s0 l []) as [[qq stt] |] eqn:Hs; inverts H.
      inverts Hr.
      eapply simple_step_some in Hs; eauto.
    + destruct shifts as [| [k n] shifts]; try discriminate.
      destruct (try_shift_rule_o (flip tm) q s l (N.to_nat k) n) eqn:E;
        inverts H.
      destruct Hmatch as [Hmatch [Hl Hr]]. subst d.
      assert (Hm : (L, Repeat s :: r, l) ~~ (L, rt, lt)) by (simpl; auto).
      eapply try_shift_rule_o_some in E; [| exact Hm].
      destruct E as [[[d rt'] lt'] [[Ed [Hr' Hl']] Hrun]]. subst d.
      apply unflip_progress_nf in Hrun.
      repeat rewrite flip_undir in Hrun. simpl flip_dir in Hrun.
      exists (R, lt', rt'). split; [simpl; auto | exact Hrun].
    + destruct Hmatch as [E [Hl Hr]]; subst d.
      destruct (simple_step tm q s l r) as [[qq stt] |] eqn:Hs; inverts H.
      inverts Hr as Hr.
      eapply simple_step_some in Hs; eauto.
Qed.

Definition sstep (tm : TM) (x : Q * stape * list (N * N))
    : option (Q * stape * list (N * N)) :=
  let '(q, st, sh) := x in step_o tm q st sh.

Lemma iter_sstep_some : forall tm n q q' st st' sh sh' t,
  iter_nat (sstep tm) (S n) (q, st, sh) = Some (q', st', sh') ->
  st ~~ t ->
  exists t', st' ~~ t' /\
    lift (q;; undir t) -[ tm ]->+ lift (q';; undir t').
Proof.
  induction n; introv E Hmatch; simpl in E;
    destruct (step_o tm q st sh) as [[[qq tt] shh] |] eqn:E1;
      try discriminate;
      eapply step_o_some in E1; try eassumption.
  - inverts E. assumption.
  - destruct E1 as [t' [Htt Hstep]].
    eapply IHn in E; try eassumption.
    destruct E as [t'' [Hst' Hsteps]].
    eauto using progress_trans.
Qed.

(** ** Subsumption, fuel-based *)

Fixpoint subsumes_o (fuel : nat) (t u : list segment) : bool :=
  match fuel with
  | 0 => false
  | S fuel =>
    match u with
    | [] => match t with [] => true | _ => false end
    | Symbol x' :: u' =>
      match t with
      | Symbol x :: t' => if eqb_sym x x' then subsumes_o fuel t' u' else false
      | _ => false
      end
    | Repeat s' :: u' =>
      match t with
      | Repeat s :: t' =>
        if list_eq_dec eqb_sym s s' then subsumes_o fuel t' u' else false
      | _ =>
        match s' with
        | [] => subsumes_o fuel t u'
        | _ =>
          match strip_sym_prefix_o s' t with
          | Some t' => subsumes_o fuel t' u
          | None => false
          end
        end
      end
    end
  end.

Lemma subsumes_o_spec : forall fuel t u,
  subsumes_o fuel t u = true -> forall xs, t ~ xs -> u ~ xs.
Proof.
  induction fuel as [| fuel IH]; intros t u H xs Hm; simpl in H;
    try discriminate.
  destruct u as [| [s' | x'] u'].
  - destruct t; try discriminate. exact Hm.
  - assert (Hgen : forall t0, match s' with
        | [] => subsumes_o fuel t0 u'
        | _ :: _ => match strip_sym_prefix_o s' t0 with
                    | Some t' => subsumes_o fuel t' (Repeat s' :: u')
                    | None => false end end = true ->
        forall xs, t0 ~ xs -> Repeat s' :: u' ~ xs).
    { intros t0 H0 xs0 Hm0. destruct s' as [| y ys].
      - apply repeat_empty. eapply IH; eassumption.
      - destruct (strip_sym_prefix_o (y :: ys) t0) as [t' |] eqn:Es;
          try discriminate.
        apply strip_sym_prefix_o_spec in Es. subst t0.
        apply match_map_destruct in Hm0. destruct Hm0 as [xs' [Exs Hm']].
        subst xs0. apply match_repeat_more. eapply IH; eassumption. }
    destruct t as [| [s | x] t'].
    + eapply Hgen; eassumption.
    + destruct (list_eq_dec eqb_sym s s') as [E |]; try discriminate.
      subst s'. eapply transfer_repeat; [| exact Hm].
      intros. eapply IH; eassumption.
    + eapply Hgen; eassumption.
  - destruct t as [| [s | x] t']; try discriminate.
    destruct (eqb_sym x x') as [E |]; try discriminate. subst x'.
    eapply transfer_symbol; [| exact Hm].
    intros. eapply IH; eassumption.
Qed.

(** ** The checker *)

Definition np (l : list (N * N)) : list (nat * nat) :=
  map (fun '(a, b) => (N.to_nat a, N.to_nat b)) l.

Definition verify_bouncer_lv (tm : TM) (n0 n1 : N)
    (split : list (N * N)) (shifts : list (N * N)) : bool :=
  match iter_N (cstep_o tm) n0 starting with
  | Some (q, ([], s, r)) =>
    if eqb_sym s s0 then
      let t0 := split_tape_o (np split) r in
      match iter_N (sstep tm) n1 (q, (L, [], t0), shifts) with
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

Definition verify_bouncer_v (tm : TM) (d : dir) (n0 n1 : N)
    (split : list (N * N)) (shifts : list (N * N)) : bool :=
  match d with
  | L => verify_bouncer_lv tm n0 n1 split shifts
  | R => verify_bouncer_lv (flip tm) n0 n1 split shifts
  end.

Lemma verify_bouncer_lv_correct : forall tm n0 n1 split shifts,
  verify_bouncer_lv tm n0 n1 split shifts = true ->
  ~ halts tm c0.
Proof.
  introv H. unfold verify_bouncer_lv in H.
  rewrite iter_N_nat in H.
  destruct (iter_nat (cstep_o tm) (N.to_nat n0) starting)
    as [c' |] eqn:Hc'; try discriminate.
  apply iter_cstep_spec in Hc'.
  destruct c' as [q [[[] s] r]]; try discriminate.
  destruct (eqb_sym s s0); try discriminate. subst s.
  pose proof (split_tape_o_spec (np split) r) as Ht0.
  set (t0 := split_tape_o (np split) r) in *.
  rewrite iter_N_nat in H.
  destruct (iter_nat (sstep tm) (N.to_nat n1) (q, (L, [], t0), shifts))
    as [[[q' [[[] []] t1]] sh'] |] eqn:E; try discriminate.
  destruct (eqb_q q q'); try discriminate. subst q'.
  destruct (subsumes_o (S (length t1 + length t0)) t1 t0) eqn:Hsub;
    try discriminate.
  pose proof (subsumes_o_spec _ _ _ Hsub) as Ht1.
  destruct n1 as [| p]; try discriminate.
  assert (Hn : exists m, N.to_nat (Npos p) = S m)
    by (exists (pred (Pos.to_nat p)); simpl; lia).
  destruct Hn as [m Hm]. rewrite Hm in E.

  rewrite lift_starting in Hc'.
  eapply skip_halts with (n := N.to_nat n0); [exact Hc' |].
  apply progress_nonhalt_cond with
    (C := fun r => lift (q;; undir (L, [], r)))
    (P := fun r => t0 ~ r).
  - intros r' Hr'.
    eapply iter_sstep_some with (t := (L, [], r')) in E;
      [| repeat split; auto].
    destruct E as [[[d l] r''] [[E [Hl Hr]] Hrun]]. subst d. inverts Hl.
    eauto.
  - exact Ht0.
Qed.

Theorem verify_bouncer_v_correct : forall tm d n0 n1 split shifts,
  verify_bouncer_v tm d n0 n1 split shifts = true ->
  ~ halts tm c0.
Proof.
  introv H.
  destruct d; apply verify_bouncer_lv_correct in H.
  - exact H.
  - intro Hh. apply H. apply flip_halts in Hh. exact Hh.
Qed.

End BouncersVM.
