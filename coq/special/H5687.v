(* Halting of 1RB---_1LC1RE_1RG0LD_1RA1LE_1LF0RF_1RG0LB_0RD0RC (345-digit step count).
   The seven windows and their consequences were found by ctpoyo (bbchallenge #bb7, 2026-12-26, 5687/proof.md of
   bb7_batch1_three_more_halters.zip); this is an independent Coq proof. *)
From BusyCoq Require Import Individual72.
From BusyCoq Require Import SubstHalt72.
Require Import String Lia NArith List. Import ListNotations. Open Scope list_scope.

Definition tm := Eval compute in (TM_from_str "1RB---_1LC1RE_1RG0LD_1RA1LE_1LF0RF_1RG0LB_0RD0RC").
Notation "c -->* c'" := (c -[ tm ]->* c') (at level 40).

(* left words are written from the head outwards *)
Definition K : list Sym := [1;1;0;1].                 (* 1011 [A] 0 *)
Definition Q0 : list Sym := [0;1;1;1;1;0;1].          (* 1011110 *)
Definition P : list Sym := [1;1;0;1;0;1;1].
Definition J : list Sym := [1;1;0;1;1;1].             (* [C] 110111 *)
Definition T : list Sym := [1;1;1;0;1].               (* 10111 [C] 110111 *)
Definition X : list Sym := [1;0;1;0;1;1;1].

Lemma w1 l r : (l <* K) {{A}}> (0 >> P *> r) -->* (l <* Q0 <* K) {{A}}> (0 >> r).
Proof. exact (wrun_spec tm 9 (K, A, 0 :: P) (K ++ Q0, A, [0]) l r eq_refl). Qed.
Lemma w2 r : (0inf <* K) {{A}}> (0 >> [1;1;1;1;1] *> r) -->* (0inf <* K) {{A}}> (0 >> P *> r).
Proof.
  pose proof (wrun_spec tm 32 (K ++ [0;0], A, [0;1;1;1;1;1]) (K, A, 0 :: P) 0inf r eq_refl) as H.
  unfold wden in H. rewrite Str_app_assoc in H. cbn [Str_app] in H |- *. rewrite <- !const_unfold in H. exact H.
Qed.
Lemma w3 l r : (l <* Q0 <* K) {{A}}> (0 >> [1;1;1;1;1] *> r) -->* (l <* T) {{C}}> (J *> [1;0;1;0;1;1] *> r).
Proof. exact (wrun_spec tm 26 (K ++ Q0, A, [0;1;1;1;1;1]) (T, C, J ++ [1;0;1;0;1;1]) l r eq_refl). Qed.
Lemma w4 l r : (l <* Q0 <* T) {{C}}> (J *> r) -->* (l <* T) {{C}}> (J *> X *> r).
Proof. exact (wrun_spec tm 21 (T ++ Q0, C, J) (T, C, J ++ X) l r eq_refl). Qed.
Lemma w5 r : (0inf <* T) {{C}}> (J *> r) -->* (0inf <* K) {{A}}> (0 >> 1 >> X *> r).
Proof.
  pose proof (wrun_spec tm 27 (T ++ [0;0], C, J) (K, A, 0 :: 1 :: X) 0inf r eq_refl) as H.
  unfold wden in H. rewrite Str_app_assoc in H. cbn [Str_app] in H |- *. rewrite <- !const_unfold in H. exact H.
Qed.
Lemma w6 l r : (l <* Q0) {{C}}> (J *> r) -->* l {{C}}> (J *> [1]^^7 *> r).
Proof. exact (wrun_spec tm 25 (Q0, C, J) ([], C, J ++ [1]^^7) l r eq_refl). Qed.
Lemma w7 r : 0inf {{C}}> (J *> r) -->* (0inf <* K) {{A}}> (0 >> [1]^^4 *> r).
Proof.
  pose proof (wrun_spec tm 19 ([0;0;0], C, J) (K, A, 0 :: [1]^^4) 0inf r eq_refl) as H.
  unfold wden in H. cbn [Str_app] in H |- *. rewrite <- !const_unfold in H. exact H.
Qed.

Lemma PX n (r : side) : 1 >> X^^n *> r = P^^n *> 1 >> r.
Proof.
  revert r; induction n as [|n IH]; intros; [reflexivity|]. cbn [lpow]. rewrite !Str_app_assoc.
  change (1 >> X *> X^^n *> r) with (P *> 1 >> X^^n *> r). now rewrite IH.
Qed.
Lemma Ks n : forall l r, (l <* K) {{A}}> (0 >> P^^n *> r) -->* (l <* Q0^^n <* K) {{A}}> (0 >> r).
Proof.
  induction n as [|n IH]; intros; [apply evstep_refl|]. cbn [lpow]. rewrite !Str_app_assoc.
  eapply evstep_trans; [apply w1|]. rewrite <- (lpow_shift' _ n Q0 l). apply IH.
Qed.
Lemma Ts n : forall l r, (l <* Q0^^n <* T) {{C}}> (J *> r) -->* (l <* T) {{C}}> (J *> X^^n *> r).
Proof.
  induction n as [|n IH]; intros; [apply evstep_refl|]. cbn [lpow]. rewrite !Str_app_assoc.
  eapply evstep_trans; [apply w4|]. eapply evstep_trans; [apply IH|]. rewrite lpow_shift'. apply evstep_refl.
Qed.
Lemma Js n : forall l r, (l <* Q0^^n) {{C}}> (J *> r) -->* l {{C}}> (J *> [1]^^(n*7) *> r).
Proof.
  induction n as [|n IH]; intros; [apply evstep_refl|]. cbn [lpow]. rewrite !Str_app_assoc.
  eapply evstep_trans; [apply w6|]. eapply evstep_trans; [apply IH|].
  replace (S n * 7)%nat with (n * 7 + 7)%nat by lia. rewrite lpow_add, Str_app_assoc. apply evstep_refl.
Qed.

(* the three consequences *)
Lemma ruleT j r : (0inf <* Q0^^j <* T) {{C}}> (J *> r) -->* (0inf <* Q0^^(S j) <* K) {{A}}> (0 >> 1 >> r).
Proof.
  eapply evstep_trans; [apply Ts|]. eapply evstep_trans; [apply w5|].
  change (X *> X^^j *> r) with (X *> (X^^j *> r)). rewrite <- Str_app_assoc.
  change (X ++ X^^j) with (X^^(S j)). rewrite PX. apply Ks.
Qed.
Lemma ruleJ j r : (0inf <* Q0^^j) {{C}}> (J *> r) -->* (0inf <* K) {{A}}> (0 >> [1]^^(4 + j*7) *> r).
Proof.
  eapply evstep_trans; [apply Js|]. eapply evstep_trans; [apply w7|].
  rewrite lpow_add, Str_app_assoc. apply evstep_refl.
Qed.
Lemma rule5 p r : (0inf <* Q0^^p <* K) {{A}}> (0 >> [1]^^5 *> r) -->* (0inf <* Q0^^(S p) <* K) {{A}}> (0 >> r).
Proof.
  destruct p as [|p].
  - eapply evstep_trans; [apply w2|]. apply (Ks 1).
  - cbn [lpow]. rewrite Str_app_assoc. eapply evstep_trans; [apply w3|].
    eapply evstep_trans; [apply ruleT|].
    change (1 >> [1;0;1;0;1;1] *> r) with (P^^1 *> r). eapply evstep_trans; [apply Ks|].
    apply evstep_refl.
Qed.
Lemma rule5s b : forall p r,
  (0inf <* Q0^^p <* K) {{A}}> (0 >> [1]^^(b*5) *> r) -->* (0inf <* Q0^^(p + b) <* K) {{A}}> (0 >> r).
Proof.
  induction b as [|b IH]; intros.
  - replace (p + 0)%nat with p by lia. apply evstep_refl.
  - change (S b * 5)%nat with (5 + b*5)%nat. rewrite lpow_add, Str_app_assoc.
    eapply evstep_trans; [apply rule5|]. eapply evstep_trans; [apply IH|].
    replace (S p + b)%nat with (p + S b)%nat by lia. apply evstep_refl.
Qed.

(* Ev p n x:  Q^p K 1^n x;   Loc j lb q rb:  Q^j lb [q] rb.  Exponents are binary. *)
Inductive st := Ev (p n : N) (x : list Sym) | Loc (j : N) (lb : list Sym) (q : Q) (rb : list Sym).
Definition den (s : st) : Q * tape :=
  match s with
  | Ev p n x => (0inf <* Q0^^(N.to_nat p) <* K) {{A}}> (0 >> [1]^^(N.to_nat n) *> x *> 0inf)
  | Loc j lb q rb => (0inf <* Q0^^(N.to_nat j) <* lb) {{q}}> (rb *> 0inf)
  end.

Fixpoint ones (n : N) (x : list Sym) : N * list Sym :=
  match x with S1 :: x' => ones (N.succ n) x' | _ => (n, x) end.
Lemma ones_spec x : forall n, [1]^^(N.to_nat (fst (ones n x))) *> snd (ones n x) *> 0inf = [1]^^(N.to_nat n) *> x *> 0inf.
Proof.
  induction x as [|[|] x IH]; intros; [reflexivity|reflexivity|]. cbn [ones]. rewrite IH, N2Nat.inj_succ.
  cbn [lpow Str_app app]. symmetry. apply (lpow_shift' _ (N.to_nat n) [1] (x *> 0inf)).
Qed.
Definition ev (p n : N) (x : list Sym) : st := let (n', x') := ones n x in Ev p n' x'.
Lemma ev_spec p n x : den (ev p n x) = den (Ev p n x).
Proof. unfold ev. pose proof (ones_spec x n) as E. destruct (ones n x). cbn [fst snd] in E. unfold den. now rewrite E. Qed.

Definition pop (j : N) : N * list Sym := match j with N0 => (N0, [0]) | _ => (N.pred j, Q0) end.
Lemma pop_spec j : Q0^^(N.to_nat j) *> 0inf = snd (pop j) *> Q0^^(N.to_nat (fst (pop j))) *> 0inf.
Proof.
  destruct j as [|j]; cbn [pop fst snd]; [cbn; apply const_unfold|].
  rewrite <- (N.succ_pred (N.pos j)) at 1 by discriminate. rewrite N2Nat.inj_succ. cbn [lpow].
  apply Str_app_assoc.
Qed.

Definition jump (s : st) : option st :=
  match s with
  | Ev p n x =>
    if (n <? 5)%N then Some (Loc p K A (0 :: [1]^^(N.to_nat n) ++ x))
    else Some (ev (p + n / 5) (n mod 5) x)
  | Loc j lb C rb =>
    match strip J rb with
    | None => None
    | Some r => match lb with
      | [] => Some (ev 0 (4 + j*7) r)
      | [S1;S1;S1;S0;S1] => Some (ev (N.succ j) 1 r)
      | _ => None end end
  | _ => None end.
Lemma jump_spec s s' : jump s = Some s' -> den s -->* den s'.
Proof.
  destruct s as [p n x|j lb q rb]; cbn [jump].
  - destruct (N.ltb_spec n 5) as [Hn|Hn]; intros E; inversion E; subst; clear E.
    + cbn [den Str_app]. rewrite Str_app_assoc. apply evstep_refl.
    + rewrite ev_spec. unfold den.
      assert (En : N.to_nat n = (N.to_nat (n / 5) * 5 + N.to_nat (n mod 5))%nat).
      { pose proof (N.div_mod n 5 ltac:(discriminate)). lia. }
      rewrite En, lpow_add, Str_app_assoc, N2Nat.inj_add. apply rule5s.
  - destruct q; try discriminate. destruct (strip J rb) as [r|] eqn:Er; [|discriminate].
    apply strip_spec in Er. subst rb. intros E.
    destruct lb as [|[|] [|[|] [|[|] [|[|] [|[|] [|? ?]]]]]]; try discriminate E;
      match type of E with Some ?a = Some ?b => assert (Es : a = b) by congruence; subst b end; clear E;
      rewrite ev_spec; unfold den; rewrite Str_app_assoc.
    + replace (N.to_nat (4 + j*7)) with (4 + N.to_nat j * 7)%nat by lia. apply ruleJ.
    + rewrite N2Nat.inj_succ. apply (ruleT (N.to_nat j) (r *> 0inf)).
Qed.

Fixpoint run (n : nat) (s : st) : bool :=
  match n with
  | O => false
  | S n' =>
    match jump s with
    | Some s' => run n' s'
    | None =>
      match s with
      | Ev _ _ _ => false
      | Loc j [] q rb => let (j', l) := pop j in run n' (Loc j' l q rb)
      | Loc j (y :: lb') q rb =>
        let '(c, rb') := match rb with [] => (S0, []) | c :: r => (c, r) end in
        match tm (q, c) with
        | None => true
        | Some (c', R, q') => run n' (Loc j (c' :: y :: lb') q' rb')
        | Some (c', L, q') => run n' (Loc j lb' q' (y :: c' :: rb'))
        end end end end.
Theorem run_spec n : forall s, run n s = true -> halts tm (den s).
Proof.
  induction n as [|n IH]; intros s E; [discriminate|]. cbn [run] in E.
  destruct (jump s) as [s'|] eqn:Ej. { eapply halts_evstep; [apply IH, E|apply jump_spec, Ej]. }
  destruct s as [p k x|j lb q rb]; [discriminate|]. destruct lb as [|y lb].
  - pose proof (pop_spec j) as Ep. destruct (pop j) as [j' l]. cbn [fst snd] in Ep.
    apply IH in E. unfold den in *. cbn [Str_app]. rewrite Ep. exact E.
  - assert (Eb : exists c rb', match rb with [] => (S0, []) | c :: r => (c, r) end = (c, rb') /\
      rb *> 0inf = c >> rb' *> 0inf).
    { destruct rb as [|c r]; eexists; eexists; (split; [reflexivity|]); [apply const_unfold|reflexivity]. }
    destruct Eb as (c & rb' & E1 & E2). rewrite E1 in E. unfold den. rewrite E2.
    destruct (tm (q, c)) as [[[c' d] q']|] eqn:Et.
    + destruct d; apply IH in E; (eapply halts_evstep; [exact E|]); unfold den; cbn;
        (eapply evstep_step; [first [eapply @step_left; exact Et|eapply @step_right; exact Et]|apply evstep_refl]).
    + apply halted_halts. exact Et.
Qed.

Lemma init : c0 -->* den (Ev 0 5 []).
Proof.
  pose proof (wrun_spec tm 54 (repeat S0 6, A, repeat S0 4) (K, A, 0 :: [1]^^5) 0inf 0inf eq_refl) as H.
  unfold wden in H. cbn [Str_app repeat] in H. rewrite <- !const_unfold in H. exact H.
Qed.

Theorem halt_5687 : halts (TM_from_str "1RB---_1LC1RE_1RG0LD_1RA1LE_1LF0RF_1RG0LB_0RD0RC") c0.
Proof.
  change (halts tm c0). eapply halts_evstep; [|exact init]. apply (run_spec (N.to_nat 400000)). vm_compute. reflexivity.
Qed.
