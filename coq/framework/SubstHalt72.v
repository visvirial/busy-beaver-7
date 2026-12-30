(* Halting proofs by a substitution rule on words of blocks (machines 60345 and 81447 of ctpoyo).
   Left half tape: U^a0 X1 U^a1 ... Xd U^ad, U = 110, each Xi one of two marker words, exponents in N.
   Rule:  W V [D] trig z  -->*  (G W) U H [D] out z,  G adds 2 * 4^(d-i-1) to the exponent i < d.
   The rule follows from finitely many window runs (checked by computation); [run] is a verified simulator that
   makes single steps and applies the rule whenever it matches. *)
From BusyCoq Require Import Individual72.
Require Import Lia NArith List. Import ListNotations.
Open Scope list_scope.

Section Win.
Variable tm : TM.
Notation "c -->* c'" := (c -[ tm ]->* c') (at level 40).

Definition wcfg : Type := list Sym * Q * list Sym.
Definition wstep (c : wcfg) : option wcfg :=
  let '(lb, q, rb) := c in
  match rb with
  | [] => None
  | s :: rb' =>
    match tm (q, s) with
    | None => None
    | Some (s', R, q') => Some (s' :: lb, q', rb')
    | Some (s', L, q') => match lb with [] => None | x :: lb' => Some (lb', q', x :: s' :: rb') end
    end
  end.
Fixpoint wrun (n : nat) (c : wcfg) : option wcfg :=
  match n with O => Some c | S n' => match wstep c with None => None | Some c' => wrun n' c' end end.
Definition wden (l r : side) (c : wcfg) : Q * tape := let '(lb, q, rb) := c in (l <* lb) {{q}}> (rb *> r).

Lemma wstep_spec c c' l r : wstep c = Some c' -> wden l r c -->* wden l r c'.
Proof.
  destruct c as [[lb q] rb]. unfold wstep. destruct rb as [|s rb]; [discriminate|].
  destruct (tm (q, s)) as [[[s' d] q']|] eqn:Et; [|discriminate]. destruct d.
  - destruct lb as [|x lb]; [discriminate|]. intros H; inversion H; subst; clear H.
    cbn. eapply evstep_step; [eapply @step_left; exact Et|]. apply evstep_refl.
  - intros H; inversion H; subst; clear H.
    cbn. eapply evstep_step; [eapply @step_right; exact Et|]. apply evstep_refl.
Qed.
Lemma wrun_spec n : forall c c' l r, wrun n c = Some c' -> wden l r c -->* wden l r c'.
Proof.
  induction n as [|n IH]; intros c c' l r; cbn.
  - intros H; inversion H. apply evstep_refl.
  - destruct (wstep c) as [c1|] eqn:E; [|discriminate]. intros H.
    eapply evstep_trans; [apply wstep_spec, E|apply IH, H].
Qed.
End Win.

Fixpoint strip (p x : list Sym) : option (list Sym) :=
  match p, x with
  | [], _ => Some x
  | a :: p', b :: x' => if sym_eqb a b then strip p' x' else None
  | _, [] => None
  end.
Lemma strip_spec p : forall x y, strip p x = Some y -> x = p ++ y.
Proof.
  induction p as [|a p IH]; intros [|b x] y; cbn; intros H; try discriminate; try (inversion H; reflexivity).
  destruct (sym_eqb_spec a b); [|discriminate]. subst. f_equal. apply IH, H.
Qed.
(* the same with blanks beyond the end of x *)
Fixpoint strip0 (p x : list Sym) : option (list Sym) :=
  match p, x with
  | [], _ => Some x
  | a :: p', b :: x' => if sym_eqb a b then strip0 p' x' else None
  | a :: p', [] => if sym_eqb a S0 then strip0 p' [] else None
  end.
Lemma strip0_spec p : forall x y, strip0 p x = Some y -> x *> const S0 = p *> y *> const S0.
Proof.
  induction p as [|a p IH]; intros [|b x] y; cbn; intros H; try (inversion H; reflexivity).
  - destruct (sym_eqb_spec a S0); [|discriminate]. subst. rewrite <- (IH _ _ H). apply const_unfold.
  - destruct (sym_eqb_spec a b); [|discriminate]. subst. f_equal. apply IH, H.
Qed.

Section Subst.
Variable tm : TM.
Notation "c -->* c'" := (c -[ tm ]->* c') (at level 40).
Definition U : list Sym := [S0; S1; S1].       (* left words are written from the head outwards *)
Variables V H : list Sym.                      (* left words *)
Variables trig out sU : list Sym.              (* right words *)
Variable M : bool -> list Sym.
Variable x : bool -> nat -> list Sym.
Variable z0 : nat.                             (* blanks used by the empty word *)
Variables n0 n1 n2 : nat.
Variable nx : bool -> nat -> nat.
Hypothesis W0 : wrun tm n0 (V ++ repeat S0 z0, D, trig) = Some (H ++ U, D, out).
Hypothesis W1 : wrun tm n1 (V ++ U, D, trig) = Some (V, D, trig ++ sU).
Hypothesis W2 : wrun tm n2 (H, D, out ++ sU) = Some (H ++ U, D, out).
Hypothesis X0 : forall m, wrun tm (nx m 0) (V ++ M m, D, trig) = Some (V, D, trig ++ x m 1).
Hypothesis X1 : forall m, wrun tm (nx m 1) (H ++ U, D, out ++ x m 1) = Some (V, D, trig ++ x m 2).
Hypothesis X2 : forall m, wrun tm (nx m 2) (H ++ U, D, out ++ x m 2) = Some (V, D, trig ++ x m 3).
Hypothesis X3 : forall m, wrun tm (nx m 3) (H ++ U, D, out ++ x m 3) = Some (V, D, trig ++ x m 4).
Hypothesis X4 : forall m, wrun tm (nx m 4) (H ++ U, D, out ++ x m 4) = Some (H ++ U ++ M m ++ U ++ U, D, out).

Inductive word := B0 (b : N) | X (a : N) (m : bool) (w : word).
Fixpoint den (w : word) : side :=
  match w with
  | B0 b => U^^(N.to_nat b) *> const S0
  | X a m w' => U^^(N.to_nat a) *> M m *> den w'
  end.
Fixpoint bump (k : N) (w : word) : word :=
  match w with B0 b => B0 (b + k) | X a m w' => X (a + k) m (bump (4 * k) w') end.
Definition G (w : word) : word := match w with B0 b => B0 b | X a m w' => X a m (bump 2 w') end.
Definition inc (w : word) : word := match w with B0 b => B0 (N.succ b) | X a m w' => X (N.succ a) m w' end.
Fixpoint depth (w : word) : nat := match w with B0 _ => O | X _ _ w' => S (depth w') end.

Lemma depth_bump w : forall k, depth (bump k w) = depth w.
Proof. induction w; intros; cbn; congruence. Qed.
Lemma depth_G w : depth (G w) = depth w.
Proof. destruct w; cbn; [reflexivity|]. now rewrite depth_bump. Qed.
Lemma bump_bump w : forall j k, bump j (bump k w) = bump (k + j) w.
Proof.
  induction w; intros j k; cbn [bump]; [f_equal; lia|]. rewrite IHw.
  replace (4 * k + 4 * j)%N with (4 * (k + j))%N by lia. f_equal. lia.
Qed.
Lemma den_inc w : den (inc w) = U *> den w.
Proof. destruct w; cbn [inc den]; rewrite N2Nat.inj_succ; cbn [lpow]; now rewrite !Str_app_assoc. Qed.
Lemma G4 w : bump 2 w = inc (inc (G (G (G (G w))))).
Proof.
  destruct w as [b|a m w]; cbn [G inc bump]; [f_equal; lia|]. rewrite !bump_bump. cbn [bump inc].
  replace (N.succ (N.succ a)) with (a + 2)%N by lia. reflexivity.
Qed.

Lemma zeros n : repeat S0 n *> const S0 = const S0.
Proof. induction n; [reflexivity|]. cbn [repeat Str_app]. rewrite IHn. symmetry. apply const_unfold. Qed.


Definition Rule (w : word) := forall z,
  (den w <* V) {{D}}> (trig *> z) -->* (den (G w) <* U <* H) {{D}}> (out *> z).

Lemma rule_inc w : Rule w -> G (inc w) = inc (G w) -> Rule (inc w).
Proof.
  intros IH EG z. rewrite EG, !den_inc.
  pose proof (wrun_spec tm _ _ _ (den w) z W1) as P1. unfold wden in P1. rewrite !Str_app_assoc in P1.
  pose proof (wrun_spec tm _ _ _ (U *> den (G w)) z W2) as P2. unfold wden in P2. rewrite !Str_app_assoc in P2.
  eapply evstep_trans; [exact P1|]. eapply evstep_trans; [apply IH|]. exact P2.
Qed.

Lemma rule_mark m w : (forall v, depth v = depth w -> Rule v) -> Rule (X 0 m w).
Proof.
  intros IH z. cbn [G den]. change (N.to_nat 0) with O. cbn [lpow Str_app].
  rewrite G4, !den_inc.
  assert (D1 : depth (G w) = depth w) by apply depth_G.
  assert (D2 : depth (G (G w)) = depth w) by (rewrite depth_G; exact D1).
  assert (D3 : depth (G (G (G w))) = depth w) by (rewrite depth_G; exact D2).
  pose proof (wrun_spec tm _ _ _ (den w) z (X0 m)) as P0. unfold wden in P0. rewrite !Str_app_assoc in P0.
  pose proof (wrun_spec tm _ _ _ (den (G w)) z (X1 m)) as P1. unfold wden in P1. rewrite !Str_app_assoc in P1.
  pose proof (wrun_spec tm _ _ _ (den (G (G w))) z (X2 m)) as P2. unfold wden in P2. rewrite !Str_app_assoc in P2.
  pose proof (wrun_spec tm _ _ _ (den (G (G (G w)))) z (X3 m)) as P3. unfold wden in P3. rewrite !Str_app_assoc in P3.
  pose proof (wrun_spec tm _ _ _ (den (G (G (G (G w))))) z (X4 m)) as P4. unfold wden in P4.
  rewrite !Str_app_assoc in P4.
  eapply evstep_trans; [exact P0|]. eapply evstep_trans; [apply (IH w eq_refl)|].
  eapply evstep_trans; [exact P1|]. eapply evstep_trans; [apply (IH _ D1)|].
  eapply evstep_trans; [exact P2|]. eapply evstep_trans; [apply (IH _ D2)|].
  eapply evstep_trans; [exact P3|]. eapply evstep_trans; [apply (IH _ D3)|]. exact P4.
Qed.

Theorem rule : forall d w, depth w = d -> Rule w.
Proof.
  induction d as [|d IHd]; intros w Hd.
  - destruct w as [b|]; [|discriminate]. clear Hd. induction b as [|b IHb] using N.peano_ind.
    + intros z. pose proof (wrun_spec tm _ _ _ (const S0) z W0) as P. unfold wden in P.
      rewrite !Str_app_assoc, zeros in P. exact P.
    + apply (rule_inc (B0 b) IHb eq_refl).
  - destruct w as [|a m w]; [discriminate|]. cbn in Hd. injection Hd as Hd.
    induction a as [|a IHa] using N.peano_ind.
    + apply rule_mark. intros v Hv. apply IHd. congruence.
    + apply (rule_inc (X a m w) IHa eq_refl).
Qed.

(* reading a word: bits from the outside to the head *)
Fixpoint parse (n : nat) (w : word) (bs : list Sym) : option word :=
  match bs, n with
  | [], _ => Some w
  | _, O => None
  | b :: bs', S n' =>
    match w, b with
    | B0 N0, S0 => parse n' w bs'
    | _, _ =>
      match strip (rev (M true)) bs with
      | Some r => parse n' (X 0 true w) r
      | None => match strip (rev (M false)) bs with
        | Some r => parse n' (X 0 false w) r
        | None => match strip (rev U) bs with Some r => parse n' (inc w) r | None => None end end end end end.
Lemma parse_spec n : forall w bs w', parse n w bs = Some w' -> den w' = rev bs *> den w.
Proof.
  induction n as [|n IH]; intros w bs w' E.
  - destruct bs; [|discriminate]. inversion E. reflexivity.
  - destruct bs as [|b bs]; [inversion E; reflexivity|]. cbn [parse] in E.
    assert (K : match strip (rev (M true)) (b :: bs) with
      | Some r => parse n (X 0 true w) r
      | None => match strip (rev (M false)) (b :: bs) with
        | Some r => parse n (X 0 false w) r
        | None => match strip (rev U) (b :: bs) with Some r => parse n (inc w) r | None => None end end end = Some w'
      -> den w' = rev (b :: bs) *> den w).
    { clear E. intros E.
      destruct (strip (rev (M true)) (b :: bs)) as [r|] eqn:E1.
      { rewrite (strip_spec _ _ _ E1), rev_app_distr, rev_involutive, Str_app_assoc. apply (IH _ _ _ E). }
      destruct (strip (rev (M false)) (b :: bs)) as [r|] eqn:E2.
      { rewrite (strip_spec _ _ _ E2), rev_app_distr, rev_involutive, Str_app_assoc. apply (IH _ _ _ E). }
      destruct (strip (rev U) (b :: bs)) as [r|] eqn:E3; [|discriminate].
      rewrite (strip_spec _ _ _ E3), rev_app_distr, rev_involutive, Str_app_assoc.
      rewrite (IH _ _ _ E), den_inc. reflexivity. }
    destruct w as [[|p]|a m w]; [|exact (K E)|exact (K E)]. destruct b; [|exact (K E)].
    rewrite (IH _ _ _ E). cbn [rev]. rewrite Str_app_assoc. f_equal. cbn. apply const_unfold.
Qed.

Definition pop (w : word) : word * list Sym :=
  match w with
  | B0 N0 => (w, [S0]) | B0 b => (B0 (N.pred b), U)
  | X N0 m w' => (w', M m) | X a m w' => (X (N.pred a) m w', U) end.
Lemma pop_spec w : den w = snd (pop w) *> den (fst (pop w)).
Proof.
  destruct w as [[|p]|[|p] m w]; cbn [pop fst snd].
  - cbn. apply const_unfold.
  - rewrite <- den_inc. cbn [inc]. now rewrite N.succ_pred by discriminate.
  - reflexivity.
  - rewrite <- den_inc. cbn [inc]. now rewrite N.succ_pred by discriminate.
Qed.

Definition st : Type := word * list Sym * Q * list Sym.
Definition sden (s : st) : Q * tape := let '(w, lb, q, rb) := s in (den w <* lb) {{q}}> (rb *> const S0).

Definition jump (s : st) : option st :=
  let '(w, lb, q, rb) := s in
  match q with
  | D => match strip V lb, strip0 trig rb with
    | Some l, Some r => match parse (length l) w (rev l) with
      | Some w' => Some (G w', H ++ U, D, out ++ r) | None => None end
    | _, _ => None end
  | _ => None end.
Lemma jump_spec s s' : jump s = Some s' -> sden s -->* sden s'.
Proof.
  destruct s as [[[w lb] q] rb]. unfold jump. destruct q; try discriminate.
  destruct (strip V lb) as [l|] eqn:E1; [|discriminate]. destruct (strip0 trig rb) as [r|] eqn:E2; [|discriminate].
  destruct (parse (length l) w (rev l)) as [w'|] eqn:E3; [|discriminate]. intros K; inversion K; subst; clear K.
  unfold sden. rewrite (strip0_spec _ _ _ E2), (strip_spec _ _ _ E1), !Str_app_assoc.
  apply parse_spec in E3. rewrite rev_involutive in E3. rewrite <- E3. apply (rule _ w' eq_refl).
Qed.

(* true: a missing transition is reached within n rounds *)
Fixpoint run (n : nat) (s : st) : bool :=
  match n with
  | O => false
  | S n' =>
    match jump s with
    | Some s' => run n' s'
    | None =>
      let '(w, lb, q, rb) := s in
      match lb with
      | [] => let '(w', l) := pop w in match l with [] => false | _ => run n' (w', l, q, rb) end
      | y :: lb' =>
        let '(c, rb') := match rb with [] => (S0, []) | c :: r => (c, r) end in
        match tm (q, c) with
        | None => true
        | Some (c', R, q') => run n' (w, c' :: lb, q', rb')
        | Some (c', L, q') => run n' (w, lb', q', y :: c' :: rb')
        end end end end.

Theorem run_spec n : forall s, run n s = true -> halts tm (sden s).
Proof.
  induction n as [|n IH]; intros s E; [discriminate|]. cbn [run] in E.
  destruct (jump s) as [s'|] eqn:J. { eapply halts_evstep; [apply IH, E|apply jump_spec, J]. }
  destruct s as [[[w lb] q] rb]. destruct lb as [|y lb].
  - pose proof (pop_spec w) as P. destruct (pop w) as [w' l]. cbn [fst snd] in P. destruct l as [|c l]; [discriminate|].
    apply IH in E. unfold sden in *. cbn [Str_app]. rewrite P. exact E.
  - assert (Eb : exists c rb', match rb with [] => (S0, []) | c :: r => (c, r) end = (c, rb') /\
      rb *> const S0 = c >> rb' *> const S0).
    { destruct rb as [|c r]; eexists; eexists; (split; [reflexivity|]); [apply const_unfold|reflexivity]. }
    destruct Eb as (c & rb' & E1 & E2). rewrite E1 in E. unfold sden. rewrite E2.
    destruct (tm (q, c)) as [[[c' d] q']|] eqn:Et.
    + destruct d; apply IH in E; (eapply halts_evstep; [exact E|]); unfold sden; cbn;
        (eapply evstep_step; [first [eapply @step_left; exact Et|eapply @step_right; exact Et]|apply evstep_refl]).
    + apply halted_halts. exact Et.
Qed.
Theorem run_c0 n : run n (B0 0, [], A, []) = true -> halts tm c0.
Proof. intros E. apply run_spec in E. exact E. Qed.
End Subst.
