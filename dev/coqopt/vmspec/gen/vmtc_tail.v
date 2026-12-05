
(** * Chunked driver (the step count is a nat of at most 2^20 per chunk) *)
Fixpoint chunks (f:nat -> tp -> tp -> sd -> option (tp*tp*sd)) (bs q:nat) (l r:tp) (x:sd) {struct q}
  : option (tp*tp*sd) :=
  match q with
  | O => Some (l, r, x)
  | S q' =>
    match f bs l r x with
    | None => None
    | Some (l1, r1, x1) => chunks f bs q' l1 r1 x1
    end
  end.

Definition runN (f:nat -> tp -> tp -> sd -> option (tp*tp*sd)) (n:N) (l r:tp) (x:sd) : option (tp*tp*sd) :=
  match chunks f (N.to_nat CH) (N.to_nat (N.div n CH)) l r x with
  | None => None
  | Some (l1, r1, x1) => f (N.to_nat (N.modulo n CH)) l1 r1 x1
  end.

(** * Tape helpers *)
Fixpoint tfirstn (k:nat) (t:tp) : tp :=
  match k, t with
  | O, _ => TN
  | S _, TN => TN
  | S k', T0 t' => T0 (tfirstn k' t')
  | S k', T1 t' => T1 (tfirstn k' t')
  end.

Fixpoint zeros (d:nat) : tp := match d with O => TN | S d' => T0 (zeros d') end.

Fixpoint tapp (a b:tp) : tp :=
  match a with TN => b | T0 a' => T0 (tapp a' b) | T1 a' => T1 (tapp a' b) end.

Fixpoint tp_eqb (a b:tp) : bool :=
  match a, b with
  | TN, TN => true
  | T0 a', T0 b' => tp_eqb a' b'
  | T1 a', T1 b' => tp_eqb a' b'
  | _, _ => false
  end.

Fixpoint tprefix (a b:tp) : bool :=
  match a, b with
  | TN, _ => true
  | T0 a', T0 b' => tprefix a' b'
  | T1 a', T1 b' => tprefix a' b'
  | _, _ => false
  end.

Definition vcheck (tm:TM) (T P k d:N) : bool :=
  let t := mk_tbl tm in
  match P with
  | N0 => false
  | Npos _ =>
    match runN (fuU t) T TN TN xAR with
    | None => false
    | Some (l, r, x) =>
      let l1 := tfirstn (N.to_nat k) l in
      match runN (fuB t) P l1 (tapp r (zeros (N.to_nat d))) x with
      | None => false
      | Some (l2, r2, x2) =>
        if sd_eqb x2 x then if tp_eqb r2 r then tprefix l1 l2 else false else false
      end
    end
  end.

(** * Soundness *)

Lemma tl_tfirstn k t : tl (tfirstn k t) = firstn k (tl t).
Proof. revert t; induction k; intros [|t|t]; cbn; f_equal; auto. Qed.

Lemma tl_zeros d : tl (zeros d) = repeat S0 d.
Proof. induction d; cbn; f_equal; auto. Qed.

Lemma tl_tapp a b : tl (tapp a b) = tl a ++ tl b.
Proof. induction a; cbn; f_equal; auto. Qed.

Lemma tp_eqb_spec a b : tp_eqb a b = true -> a = b.
Proof. revert b; induction a; intros [| |]; cbn; try congruence; intros E; f_equal; auto. Qed.

Lemma tprefix_spec a b : tprefix a b = true -> tl b = tl a ++ skipn (List.length (tl a)) (tl b).
Proof.
  revert b; induction a; intros [|b|b]; cbn; try congruence; intros E; f_equal; auto.
Qed.

Definition cfgx (l r:tp) (x:sd) l0 r0 := cfg (tl l) (tl r) (sq x) (sg x) l0 r0.

Lemma fuU_spec tm n : forall l r x l' r' x',
  fuU (mk_tbl tm) n l r x = Some (l', r', x') ->
  cfgx l r x (const s0) (const s0) -[ tm ]->> n / cfgx l' r' x' (const s0) (const s0).
Proof.
  induction n as [|n IH]; intros l r x l' r' x' H.
  - cbn in H. inversion H; subst. constructor.
  - cbn [fuU] in H.
    destruct r as [|r0|r0]; [rewrite lk0_spec in H | rewrite lk0_spec in H | rewrite lk1_spec in H];
      (match type of H with context [tm ?y] => destruct (tm y) as [[[w d] q]|] eqn:E end;
       [|discriminate]);
      revert H; unfold cfgx; destruct (sg x) eqn:Eg, d, w; cbn [cv]; intros H;
      (econstructor; [|eapply IH; exact H]);
      unfold cfgx, cfg; rewrite ?sq_mksd, ?sg_mksd; cbn; constructor; exact E.
Qed.

Lemma fuB_spec tm n : forall l r x l' r' x',
  fuB (mk_tbl tm) n l r x = Some (l', r', x') ->
  forall l0 r0, cfgx l r x l0 r0 -[ tm ]->> n / cfgx l' r' x' l0 r0.
Proof.
  induction n as [|n IH]; intros l r x l' r' x' H l0 r0.
  - cbn in H. inversion H; subst. constructor.
  - cbn [fuB] in H.
    destruct r as [|r0'|r0']; [discriminate | rewrite lk0_spec in H | rewrite lk1_spec in H];
      (match type of H with context [tm ?y] => destruct (tm y) as [[[w d] q]|] eqn:E end;
       [|discriminate]);
      revert H; unfold cfgx; destruct (sg x) eqn:Eg, d, w; cbn [cv]; intros H;
      (econstructor; [|eapply IH; exact H]);
      unfold cfgx, cfg; rewrite ?sq_mksd, ?sg_mksd; cbn; constructor; exact E.
Qed.

Definition run_ok (tm:TM) (f:nat -> tp -> tp -> sd -> option (tp*tp*sd)) (P0:side -> side -> Prop) :=
  forall n l r x l' r' x', f n l r x = Some (l', r', x') ->
  forall l0 r0, P0 l0 r0 -> cfgx l r x l0 r0 -[ tm ]->> n / cfgx l' r' x' l0 r0.

Lemma chunks_ok tm f P0 bs q : run_ok tm f P0 -> forall l r x l' r' x',
  chunks f bs q l r x = Some (l', r', x') ->
  forall l0 r0, P0 l0 r0 -> cfgx l r x l0 r0 -[ tm ]->> (q * bs) / cfgx l' r' x' l0 r0.
Proof.
  intros Hf. induction q as [|q IH]; intros l r x l' r' x' H l0 r0 HP.
  - cbn in H. inversion H; subst. constructor.
  - cbn [chunks] in H.
    destruct (f bs l r x) as [[[l1 r1] x1]|] eqn:E; [|discriminate].
    replace (S q * bs) with (bs + q * bs) by lia.
    eapply multistep_trans; [eapply Hf; [exact E | exact HP] | eapply IH; [exact H | exact HP]].
Qed.

Lemma runN_ok tm f P0 n : run_ok tm f P0 -> forall l r x l' r' x',
  runN f n l r x = Some (l', r', x') ->
  forall l0 r0, P0 l0 r0 -> cfgx l r x l0 r0 -[ tm ]->> N.to_nat n / cfgx l' r' x' l0 r0.
Proof.
  intros Hf l r x l' r' x' H l0 r0 HP. unfold runN in H.
  destruct (chunks f (N.to_nat CH) (N.to_nat (n / CH)) l r x) as [[[l1 r1] x1]|] eqn:E; [|discriminate].
  replace (N.to_nat n) with (N.to_nat (n / CH) * N.to_nat CH + N.to_nat (n mod CH)).
  - eapply multistep_trans; [eapply chunks_ok; [exact Hf | exact E | exact HP] | eapply Hf; [exact H | exact HP]].
  - rewrite <- N2Nat.inj_mul, <- N2Nat.inj_add. f_equal.
    rewrite N.mul_comm. symmetry. apply N.div_mod. unfold CH. discriminate.
Qed.

(* The translated-cycler argument of TC.v (TC_state_check_TC_spec), stated on lists. *)
Lemma tc_core tm l r s g k d L3 :
  c0 -[ tm ]->* cfg l r s g (const s0) (const s0) ->
  (forall l0 r0, cfg (firstn k l) (r ++ repeat S0 d) s g l0 r0 -[ tm ]->+ cfg (firstn k l ++ L3) r s g l0 r0) ->
  ~ halts tm c0.
Proof.
  intros H1 H2.
  eapply multistep_nonhalt; [exact H1|].
  set (l1 := firstn k l) in H2.
  unfold cfg in *. cbn in H2 |- *.
  rewrite <- (firstn_skipn k l). fold l1.
  destruct g.
  - repeat rewrite Str_app_assoc.
    eapply progress_nonhalt_simple with (C:=fun t => const s0 <* r <{{s}} l1 *> t).
    intros t. eexists.
    specialize (H2 (const s0) t).
    repeat rewrite Str_app_assoc in H2.
    rewrite repeat_s0_const_s0 in H2.
    apply H2.
  - repeat rewrite Str_app_assoc.
    eapply progress_nonhalt_simple with (C:=fun t => t <* l1 {{s}}> r *> const s0).
    intros t. eexists.
    specialize (H2 t (const s0)).
    repeat rewrite Str_app_assoc in H2.
    rewrite repeat_s0_const_s0 in H2.
    apply H2.
Qed.

Theorem vcheck_spec tm T P k d : vcheck tm T P k d = true -> ~ halts tm c0.
Proof.
  unfold vcheck. destruct P as [|p]; [discriminate|].
  destruct (runN (fuU (mk_tbl tm)) T TN TN xAR) as [[[l r] x]|] eqn:E1; [|discriminate].
  destruct (runN (fuB (mk_tbl tm)) (N.pos p) (tfirstn (N.to_nat k) l) (tapp r (zeros (N.to_nat d))) x)
    as [[[l2 r2] x2]|] eqn:E2; [|discriminate].
  destruct (sd_eqb x2 x) eqn:Hx; [|discriminate]. apply sd_eqb_spec in Hx.
  destruct (tp_eqb r2 r) eqn:Hr; [|discriminate]. apply tp_eqb_spec in Hr.
  intros Hl. apply tprefix_spec in Hl. subst x2 r2.
  assert (HU : run_ok tm (fuU (mk_tbl tm)) (fun l0 r0 => l0 = const s0 /\ r0 = const s0)).
  { intros n a b y a' b' y' H l0 r0 [-> ->]. eapply fuU_spec. exact H. }
  assert (HB : run_ok tm (fuB (mk_tbl tm)) (fun _ _ => True)).
  { intros n a b y a' b' y' H l0 r0 _. eapply fuB_spec. exact H. }
  pose proof (runN_ok _ _ _ _ HU _ _ _ _ _ _ E1 (const s0) (const s0) (conj eq_refl eq_refl)) as H1.
  apply (tc_core tm (tl l) (tl r) (sq x) (sg x) (N.to_nat k) (N.to_nat d)
           (skipn (List.length (tl (tfirstn (N.to_nat k) l))) (tl l2))).
  - eapply without_counter. exact H1.
  - intros l0 r0.
    pose proof (runN_ok _ _ _ _ HB _ _ _ _ _ _ E2 l0 r0 I) as H.
    unfold cfgx in H. rewrite tl_tapp, tl_zeros, Hl, tl_tfirstn in H.
    assert (Hp : exists n, N.to_nat (N.pos p) = S n) by (exists (Pos.to_nat p - 1); lia).
    destruct Hp as [n Hn]. rewrite Hn in H. eapply multistep_progress.
    rewrite tl_tfirstn. exact H.
Qed.

End VMTC72.
Export VMTC72.
