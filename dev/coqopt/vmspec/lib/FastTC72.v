(* FastTC72: a vm_compute-friendly checker for translated cyclers and cyclers of 7-state, 2-symbol
   machines, built on busycoq's TM.v semantics (via TC72) and its BoundedConfig representation.

   Certificate (T, P, k, d), all N:
     phase 1: run T real steps from c0 on an unbounded tape; result X = (l, r, s, g)
              (sgn-relative lists as in busycoq's BoundedConfig: r = cells from the head cell in the
               facing direction g, l = cells behind the head, both nearest first; nil = all zero).
     phase 2: run P >= 1 steps on the *bounded* configuration (firstn k l, r ++ 0^d, s, g), failing if the
              head ever reads past the front list (TC.v's BoundedConfig.step semantics), and require the
              result to be (l1 ++ l3, r, s, g) where l1 = firstn k l.
   Then  C t := (t <* l1 {{s}}> r *> 0inf)  (mirrored for g = L) satisfies C t -->+ C (l3 *> t), and c0 -->* C _,
   exactly the argument of TC.v's TC_state_check_TC_spec, so the machine does not halt.  A cycler is the
   case d = 0, k = |l|.  Cost: T + P simulated steps, no hashing, two allocations per step. *)
From Coq Require Import List NArith Lia.
Import ListNotations.
From BusyCoq Require Import Individual72.
From BusyCoq Require Import TC72.
Set Default Goal Selector "!".
Open Scope list.

Module FastTC72.

(* transition table, decoded once per check *)
Inductive ftr := FH | FT (w:Sym) (d:dir) (q:Q).

Definition to_ftr (o:option (Sym*dir*Q)) : ftr :=
  match o with None => FH | Some (w,d,q) => FT w d q end.

Record ftbl := mkF {
  fA0:ftr; fA1:ftr; fB0:ftr; fB1:ftr; fC0:ftr; fC1:ftr; fD0:ftr; fD1:ftr;
  fE0:ftr; fE1:ftr; fF0:ftr; fF1:ftr; fG0:ftr; fG1:ftr }.

Definition mk_ftbl (tm:TM) : ftbl :=
  mkF (to_ftr (tm (A,S0))) (to_ftr (tm (A,S1))) (to_ftr (tm (B,S0))) (to_ftr (tm (B,S1)))
      (to_ftr (tm (C,S0))) (to_ftr (tm (C,S1))) (to_ftr (tm (D,S0))) (to_ftr (tm (D,S1)))
      (to_ftr (tm (E,S0))) (to_ftr (tm (E,S1))) (to_ftr (tm (F,S0))) (to_ftr (tm (F,S1)))
      (to_ftr (tm (G,S0))) (to_ftr (tm (G,S1))).

Definition flk (t:ftbl) (s:Q) (m:Sym) : ftr :=
  match s with
  | A => match m with S0 => fA0 t | S1 => fA1 t end
  | B => match m with S0 => fB0 t | S1 => fB1 t end
  | C => match m with S0 => fC0 t | S1 => fC1 t end
  | D => match m with S0 => fD0 t | S1 => fD1 t end
  | E => match m with S0 => fE0 t | S1 => fE1 t end
  | F => match m with S0 => fF0 t | S1 => fF1 t end
  | G => match m with S0 => fG0 t | S1 => fG1 t end
  end.

Lemma flk_spec tm s m : flk (mk_ftbl tm) s m = to_ftr (tm (s,m)).
Proof. destruct s, m; reflexivity. Qed.

Inductive fres := FC (l r:list Sym) (s:Q) (g:dir) | FS.

(* n steps; b = true: bounded (reading past the front list fails), b = false: front nil = zeros *)
Fixpoint frun (t:ftbl) (b:bool) (n:nat) (l r:list Sym) (s:Q) (g:dir) {struct n} : fres :=
  match n with
  | O => FC l r s g
  | S n' =>
    match r with
    | nil =>
      if b then FS else
      match flk t s S0 with
      | FH => FS
      | FT w d q =>
        match g, d with
        | L, L | R, R => frun t b n' (w::l) nil q d
        | _, _ => frun t b n' (w::nil) l q d
        end
      end
    | m :: r0 =>
      match flk t s m with
      | FH => FS
      | FT w d q =>
        match g, d with
        | L, L | R, R => frun t b n' (w::l) r0 q d
        | _, _ => frun t b n' (w::r0) l q d
        end
      end
    end
  end.

Fixpoint fchunks (t:ftbl) (b:bool) (bs:nat) (q:nat) (x:fres) {struct q} : fres :=
  match q with
  | O => x
  | S q' =>
    match x with
    | FS => FS
    | FC l r s g => fchunks t b bs q' (frun t b bs l r s g)
    end
  end.

Definition CH : N := 1048576.

Definition frunN (t:ftbl) (b:bool) (n:N) (l r:list Sym) (s:Q) (g:dir) : fres :=
  match fchunks t b (N.to_nat CH) (N.to_nat (N.div n CH)) (FC l r s g) with
  | FS => FS
  | FC l' r' s' g' => frun t b (N.to_nat (N.modulo n CH)) l' r' s' g'
  end.

Definition fq_eqb (a b:Q) : bool :=
  match a, b with
  | A,A | B,B | C,C | D,D | E,E | F,F | G,G => true
  | _,_ => false
  end.

Definition fs_eqb (a b:Sym) : bool :=
  match a, b with S0,S0 | S1,S1 => true | _,_ => false end.

Definition fd_eqb (a b:dir) : bool :=
  match a, b with L,L | R,R => true | _,_ => false end.

Fixpoint feqb (a b:list Sym) : bool :=
  match a, b with
  | nil, nil => true
  | x::a', y::b' => if fs_eqb x y then feqb a' b' else false
  | _, _ => false
  end.

Fixpoint fprefix (a b:list Sym) : bool :=
  match a, b with
  | nil, _ => true
  | x::a', y::b' => if fs_eqb x y then fprefix a' b' else false
  | _, nil => false
  end.

Definition fcheck (tm:TM) (T P k d:N) : bool :=
  let t := mk_ftbl tm in
  match P with
  | N0 => false
  | Npos _ =>
    match frunN t false T nil nil A R with
    | FS => false
    | FC l r s g =>
      let l1 := firstn (N.to_nat k) l in
      match frunN t true P l1 (r ++ repeat S0 (N.to_nat d)) s g with
      | FS => false
      | FC l2 r2 s2 g2 =>
        if fq_eqb s2 s then if fd_eqb g2 g then if feqb r2 r then fprefix l1 l2
        else false else false else false
      end
    end
  end.

(** * Soundness *)

Definition cfg l r s g l0 r0 := BoundedConfig.to_config (BoundedConfig.Build_T l r s g) l0 r0.

Lemma fq_eqb_spec a b : fq_eqb a b = true -> a = b.
Proof. destruct a, b; cbn; congruence. Qed.

Lemma fd_eqb_spec a b : fd_eqb a b = true -> a = b.
Proof. destruct a, b; cbn; congruence. Qed.

Lemma fs_eqb_spec a b : fs_eqb a b = true -> a = b.
Proof. destruct a, b; cbn; congruence. Qed.

Lemma feqb_spec a b : feqb a b = true -> a = b.
Proof.
  revert b; induction a as [|x a IH]; intros [|y b]; cbn; try congruence.
  destruct (fs_eqb x y) eqn:E; [|congruence].
  apply fs_eqb_spec in E; subst. intros H. f_equal. auto.
Qed.

Lemma fprefix_spec a b : fprefix a b = true -> b = a ++ skipn (List.length a) b.
Proof.
  revert b; induction a as [|x a IH]; intros [|y b]; cbn; try congruence.
  destruct (fs_eqb x y) eqn:E; [|congruence].
  apply fs_eqb_spec in E; subst. intros H. f_equal. auto.
Qed.

Lemma frun_spec tm b n : forall l r s g l' r' s' g' l0 r0,
  frun (mk_ftbl tm) b n l r s g = FC l' r' s' g' ->
  (b = false -> l0 = const s0 /\ r0 = const s0) ->
  cfg l r s g l0 r0 -[ tm ]->> n / cfg l' r' s' g' l0 r0.
Proof.
  induction n as [|n IH]; intros l r s g l' r' s' g' l0 r0 H Hb.
  - cbn in H. inversion H; subst. constructor.
  - cbn [frun] in H. destruct r as [|m r0'].
    + destruct b; [discriminate|].
      destruct (Hb eq_refl) as [-> ->].
      rewrite flk_spec in H.
      match type of H with context [tm ?x] => destruct (tm x) as [[[w d] q]|] eqn:E end; cbn in H; [|discriminate].
      destruct g, d; econstructor; try (eapply IH; [exact H | exact Hb]);
        unfold cfg; cbn; constructor; exact E.
    + rewrite flk_spec in H.
      match type of H with context [tm ?x] => destruct (tm x) as [[[w d] q]|] eqn:E end; cbn in H; [|discriminate].
      destruct g, d; econstructor; try (eapply IH; [exact H | exact Hb]);
        unfold cfg; cbn; constructor; exact E.
Qed.

Lemma fchunks_spec tm b bs q : forall x l' r' s' g' l0 r0,
  fchunks (mk_ftbl tm) b bs q x = FC l' r' s' g' ->
  (b = false -> l0 = const s0 /\ r0 = const s0) ->
  exists l r s g, x = FC l r s g /\
  cfg l r s g l0 r0 -[ tm ]->> (q * bs) / cfg l' r' s' g' l0 r0.
Proof.
  induction q as [|q IH]; intros x l' r' s' g' l0 r0 H Hb.
  - cbn in H. subst x. do 4 eexists. split; [reflexivity|]. constructor.
  - cbn [fchunks] in H. destruct x as [l r s g|].
    2: { destruct q; cbn in H; discriminate. }
    destruct (IH _ _ _ _ _ _ _ H Hb) as (l1 & r1 & s1 & g1 & E & H1).
    do 4 eexists. split; [reflexivity|].
    replace (S q * bs) with (bs + q * bs) by lia.
    eapply multistep_trans; [|exact H1].
    eapply frun_spec; [exact E | exact Hb].
Qed.

Lemma frunN_spec tm b n l r s g l' r' s' g' l0 r0 :
  frunN (mk_ftbl tm) b n l r s g = FC l' r' s' g' ->
  (b = false -> l0 = const s0 /\ r0 = const s0) ->
  cfg l r s g l0 r0 -[ tm ]->> N.to_nat n / cfg l' r' s' g' l0 r0.
Proof.
  unfold frunN. intros H Hb.
  destruct (fchunks (mk_ftbl tm) b (N.to_nat CH) (N.to_nat (n / CH)) (FC l r s g)) as [l1 r1 s1 g1|] eqn:E;
    [|discriminate].
  destruct (fchunks_spec _ _ _ _ _ _ _ _ _ l0 r0 E Hb) as (l2 & r2 & s2 & g2 & E2 & H2).
  inversion E2; subst.
  replace (N.to_nat n) with (N.to_nat (n / CH) * N.to_nat CH + N.to_nat (n mod CH)).
  - eapply multistep_trans; [exact H2|]. eapply frun_spec; [exact H | exact Hb].
  - rewrite <- N2Nat.inj_mul, <- N2Nat.inj_add. f_equal.
    rewrite N.mul_comm. symmetry. apply N.div_mod. unfold CH. discriminate.
Qed.

Theorem fcheck_spec tm T P k d : fcheck tm T P k d = true -> ~ halts tm c0.
Proof.
  unfold fcheck. destruct P as [|p]; [discriminate|].
  destruct (frunN (mk_ftbl tm) false T [] [] A R) as [l r s g|] eqn:E1; [|discriminate].
  set (l1 := firstn (N.to_nat k) l).
  destruct (frunN (mk_ftbl tm) true (N.pos p) l1 (r ++ repeat S0 (N.to_nat d)) s g)
    as [l2 r2 s2 g2|] eqn:E2; [|discriminate].
  destruct (fq_eqb s2 s) eqn:Hs; [|discriminate]. apply fq_eqb_spec in Hs.
  destruct (fd_eqb g2 g) eqn:Hg; [|discriminate]. apply fd_eqb_spec in Hg.
  destruct (feqb r2 r) eqn:Hr; [|discriminate]. apply feqb_spec in Hr.
  intros Hl. apply fprefix_spec in Hl.
  subst s2 g2 r2.
  remember (skipn (List.length l1) l2) as l3.
  pose proof (frunN_spec _ _ _ _ _ _ _ _ _ _ _ (const s0) (const s0) E1 (fun _ => conj eq_refl eq_refl)) as H1.
  assert (H2 : forall l0 r0, cfg l1 (r ++ repeat S0 (N.to_nat d)) s g l0 r0 -[ tm ]->+ cfg l2 r s g l0 r0).
  { intros l0 r0. pose proof (frunN_spec _ _ _ _ _ _ _ _ _ _ _ l0 r0 E2 ltac:(discriminate)) as H.
    assert (Hp : exists n, N.to_nat (N.pos p) = S n) by (exists (Pos.to_nat p - 1); lia).
    destruct Hp as [n Hn]. rewrite Hn in H. eapply multistep_progress. exact H. }
  eapply multistep_nonhalt.
  1: { eapply without_counter. exact H1. }
  rewrite Hl in H2. clear Hl E1 E2.
  unfold cfg in *. cbn in H2 |- *.
  rewrite <- (firstn_skipn (N.to_nat k) l). fold l1.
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

End FastTC72.
Export FastTC72.
