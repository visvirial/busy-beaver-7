(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/TM.v and verify/Individual62.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). Accelerated bouncer checker, see coq/framework/README.md. *)
(* Verified accelerated bouncer checker for BB(7), on top of the block simulator BlockSim72.

   The tape is a list of runs of equal blocks and of repeaters.  A repeater [Rep s] stands for the word s repeated an
   arbitrary number (at least one) of times.  The head crosses a run in one operation (BlockSim72.chain) and a repeater
   in one operation too, when crossing one copy of s restores the state, the carried block and the blocks tl behind it.

   bounce tm p K N0 ma mb T fl N1 N2 = true -> ~ halts tm c0.   Everything but tm is a hint:
     p, K     block size and cell-by-cell steps per window
     N0       operations from the blank tape to the configuration where the repeaters are marked
     ma, mb   repeaters ahead of / behind the head: (cells to skip, cells of the repeater); blocks may be shorter at
              the borders of repeaters, so p need not divide their lengths
     T, fl    blocks remembered behind the head when crossing a repeater; fuel of the inner loops
     N1, N2   operations up to the reference configuration, and in the cycle that returns to it. *)
From Coq Require Import List Lia PeanoNat PArith NArith FMapPositive Bool. Import ListNotations.
From BusyCoq Require Import Individual72 BlockSim72.

Inductive item := Run (w n:positive) | Rep (s:list run).
Definition side := list item.

Fixpoint wd (l:list run) : list Sym := match l with [] => [] | (w,n) :: t => bits w ^^ Pos.to_nat n ++ wd t end.
Lemma wd_app a b : wd (a ++ b) = wd a ++ wd b.
Proof. induction a as [|[w n] a IH]; cbn; [reflexivity|]. rewrite IH, app_assoc. reflexivity. Qed.

(* the tapes described by a side *)
Fixpoint fits (l:side) (X:Stream Sym) : Prop :=
  match l with
  | [] => X = const s0
  | Run w n :: t => exists Y, fits t Y /\ X = bits w ^^ Pos.to_nat n *> Y
  | Rep s :: t => exists k Y, fits t Y /\ X = wd s ^^ (S k) *> Y
  end.

Lemma pow_add (w:list Sym) a b : w ^^ (a + b) = w ^^ a ++ w ^^ b.
Proof. induction a as [|a IH]; cbn; [reflexivity|]. rewrite IH, app_assoc. reflexivity. Qed.
Lemma pow_split w k n : (k < n)%positive ->
  bits w ^^ Pos.to_nat n = bits w ^^ Pos.to_nat k ++ bits w ^^ Pos.to_nat (n - k).
Proof. intros H. rewrite <- pow_add. f_equal. lia. Qed.
(* (ab)^k a = a (ba)^k *)
Lemma pow_rot (a b:list Sym) k : (a ++ b) ^^ k ++ a = a ++ (b ++ a) ^^ k.
Proof.
  induction k as [|k IH]; cbn [lpow]; [rewrite app_nil_r; reflexivity|].
  rewrite <- app_assoc, IH, <- !app_assoc. reflexivity.
Qed.
Lemma pow_comm (w:list Sym) a k : (w ^^ a) ^^ k ++ w ^^ a = w ^^ a ++ (w ^^ a) ^^ k.
Proof. pose proof (pow_rot (w ^^ a) [] k) as H. rewrite app_nil_r in H. exact H. Qed.

(** * Operations on runs *)
Definition lpush (w n:positive) (v:list run) : list run :=
  match v with (w',n') :: t => if Pos.eqb w w' then (w',Pos.add n n') :: t else (w,n) :: v | [] => [(w,n)] end.
Lemma lpush_spec w n v : wd (lpush w n v) = bits w ^^ Pos.to_nat n ++ wd v.
Proof.
  destruct v as [|[w' n'] t]; [reflexivity|]. cbn [lpush]. destruct (Pos.eqb_spec w w') as [->|]; [|reflexivity].
  cbn [wd]. rewrite Pos2Nat.inj_add, pow_add, app_assoc. reflexivity.
Qed.

Fixpoint lstrip1 (w n:positive) (v:list run) : option (list run) :=
  match v with
  | [] => None
  | (w',m) :: t =>
    if Pos.eqb w w' then
      match Pos.compare n m with Eq => Some t | Lt => Some ((w',Pos.sub m n) :: t) | Gt => lstrip1 w (Pos.sub n m) t end
    else None
  end.
Lemma lstrip1_spec w v : forall n v', lstrip1 w n v = Some v' -> wd v = bits w ^^ Pos.to_nat n ++ wd v'.
Proof.
  induction v as [|[w' m] t IH]; intros n v' H; cbn [lstrip1] in H; [discriminate|].
  destruct (Pos.eqb_spec w w') as [<-|]; [|discriminate].
  destruct (Pos.compare_spec n m) as [->|Hl|Hg].
  - injection H as <-. reflexivity.
  - injection H as <-. cbn [wd]. rewrite app_assoc, <- pow_split by exact Hl. reflexivity.
  - apply IH in H. cbn [wd]. rewrite H, app_assoc, <- pow_split by exact Hg. reflexivity.
Qed.
Fixpoint lstrip (a v:list run) : option (list run) :=
  match a with [] => Some v | (w,n) :: a => match lstrip1 w n v with Some v => lstrip a v | None => None end end.
Lemma lstrip_spec a : forall v v', lstrip a v = Some v' -> wd v = wd a ++ wd v'.
Proof.
  induction a as [|[w n] a IH]; intros v v' H; cbn [lstrip] in H; [injection H as <-; reflexivity|].
  destruct (lstrip1 w n v) as [v1|] eqn:E; [|discriminate]. apply lstrip1_spec in E. apply IH in H.
  rewrite E, H. cbn [wd]. rewrite app_assoc. reflexivity.
Qed.

(** * Operations on sides *)
Definition ipush (z w n:positive) (v:side) : side :=
  match v with
  | [] => if Pos.eqb w z then [] else [Run w n]
  | Run w' n' :: t => if Pos.eqb w w' then Run w' (Pos.add n n') :: t else Run w n :: v
  | _ => Run w n :: v
  end.
Lemma ipush_spec p w n v X : fits v X -> fits (ipush (blank p) w n v) (bits w ^^ Pos.to_nat n *> X).
Proof.
  intros H. destruct v as [|[w' n'|s] t]; cbn [ipush].
  - cbn [fits] in H. subst X. destruct (Pos.eqb_spec w (blank p)) as [->|].
    + apply blank_pow.
    + exists (const s0). split; reflexivity.
  - destruct (Pos.eqb_spec w w') as [->|]; [|exists X; split; [exact H|reflexivity]].
    destruct H as [Y [H ->]]. exists Y. split; [exact H|].
    rewrite Pos2Nat.inj_add, pow_add, Str_app_assoc. reflexivity.
  - exists X; split; [exact H|reflexivity].
Qed.
Fixpoint ipushl (z:positive) (a:list run) (v:side) : side :=
  match a with [] => v | (w,n) :: a => ipush z w n (ipushl z a v) end.
Lemma ipushl_spec p a v X : fits v X -> fits (ipushl (blank p) a v) (wd a *> X).
Proof.
  intros H. induction a as [|[w n] a IH]; [exact H|]. cbn [ipushl wd]. rewrite Str_app_assoc. apply ipush_spec, IH.
Qed.

(* the first n blocks, which must lie in runs *)
Fixpoint take (n:N) (v:side) : option (list run * side) :=
  match n with
  | N0 => Some ([], v)
  | Npos k =>
    match v with
    | Run w m :: t =>
      match Pos.compare k m with
      | Eq => Some ([(w,m)], t)
      | Lt => Some ([(w,k)], Run w (Pos.sub m k) :: t)
      | Gt => match take (Npos (Pos.sub k m)) t with Some (a,r) => Some ((w,m) :: a, r) | None => None end
      end
    | _ => None
    end
  end.
Lemma take_spec v : forall n a r X, take n v = Some (a,r) -> fits v X -> exists Y, fits r Y /\ X = wd a *> Y.
Proof.
  induction v as [|[w m|s] t IH]; intros [|k] a r X H Hv; cbn [take] in H; try discriminate;
    try (injection H as <- <-; exists X; split; [exact Hv|reflexivity]).
  destruct Hv as [Y [Hv ->]]. destruct (Pos.compare_spec k m) as [->|Hl|Hg].
  - injection H as <- <-. exists Y. split; [exact Hv|]. cbn [wd]. rewrite app_nil_r. reflexivity.
  - injection H as <- <-. eexists. split; [exists Y; split; [exact Hv|reflexivity]|].
    cbn [wd]. rewrite app_nil_r, <- Str_app_assoc, <- pow_split by exact Hl. reflexivity.
  - destruct (take _ t) as [[a' r']|] eqn:E; [|discriminate]. injection H as <- <-.
    destruct (IH _ _ _ _ E Hv) as [Z [H1 ->]]. exists Z. split; [exact H1|]. cbn [wd]. rewrite Str_app_assoc. reflexivity.
Qed.

Lemma run_pred w n : n <> xH -> bits w ^^ Pos.to_nat n = bits w ++ bits w ^^ Pos.to_nat (Pos.pred n).
Proof. intros H. replace (Pos.to_nat n) with (S (Pos.to_nat (Pos.pred n))) by lia. reflexivity. Qed.
Lemma run_1 (w:list Sym) : w ^^ Pos.to_nat 1 = w.
Proof. change (Pos.to_nat 1) with 1%nat. cbn. apply app_nil_r. Qed.

Definition itl (w n:positive) (t:side) : side := match n with xH => t | _ => Run w (Pos.pred n) :: t end.
Lemma itl_spec w n t X : fits (Run w n :: t) X -> exists Y, fits (itl w n t) Y /\ X = bits w *> Y.
Proof.
  intros [Y [H ->]]. destruct (Pos.eq_dec n 1) as [->|Hn]; [exists Y; rewrite run_1; auto|].
  exists (bits w ^^ Pos.to_nat (Pos.pred n) *> Y). split; [|rewrite (run_pred w n Hn), Str_app_assoc; reflexivity].
  destruct n; [exists Y; auto|exists Y; auto|congruence].
Qed.

(* recut the near end of a side so that it starts with the block u, when its cells agree with u *)
Fixpoint pre (a b:list Sym) : option (list Sym * list Sym) :=   (* strip the common prefix until one word is over *)
  match a, b with
  | [], _ | _, [] => Some (a, b)
  | S0 :: a, S0 :: b | S1 :: a, S1 :: b => pre a b
  | _, _ => None
  end.
Lemma pre_spec a : forall b ra rb, pre a b = Some (ra, rb) -> exists c, a = c ++ ra /\ b = c ++ rb.
Proof.
  induction a as [|x a IH]; intros b ra rb H.
  - destruct b; injection H as <- <-; exists (@nil Sym); auto.
  - destruct b as [|y b]; [destruct x; injection H as <- <-; exists (@nil Sym); auto|].
    destruct x, y; cbn in H; try discriminate; destruct (IH _ _ _ H) as [c [-> ->]];
      [exists (S0 :: c)|exists (S1 :: c)]; auto.
Qed.
Fixpoint grab (fuel:nat) (u:list Sym) (v:side) : option (list Sym * side) :=
  match fuel, v with
  | S fuel, Run w n :: t =>
    match pre (bits w) u with
    | Some (r, []) => Some (r, itl w n t)
    | Some (_ :: _, _) | None => None
    | Some ([], u') => grab fuel u' (itl w n t)
    end
  | _, _ => None
  end.
Lemma grab_spec fuel : forall u v r v' X, grab fuel u v = Some (r, v') -> fits v X ->
  exists Y, fits v' Y /\ X = u *> r *> Y.
Proof.
  induction fuel as [|fuel IH]; intros u [|[w n|s] t] r v' X H Hv; cbn [grab] in H; try discriminate.
  destruct (pre (bits w) u) as [[ra rb]|] eqn:E; [|discriminate]. apply pre_spec in E as [c [E1 E2]].
  destruct (itl_spec _ _ _ _ Hv) as [Y [H1 ->]].
  destruct rb as [|x rb].
  - assert (E3 : Some (ra, itl w n t) = Some (r, v')) by (destruct ra; exact H). injection E3 as -> <-.
    exists Y. split; [exact H1|]. rewrite app_nil_r in E2. subst c. rewrite E1, Str_app_assoc. reflexivity.
  - destruct ra; [|discriminate]. rewrite app_nil_r in E1. subst c.
    destruct (IH _ _ _ _ _ H H1) as [Z [H2 ->]]. exists Z. split; [exact H2|]. rewrite E2, Str_app_assoc. reflexivity.
Qed.
Definition regrab (z u:positive) (v:side) : option side :=
  match grab (S (length (bits u))) (bits u) v with
  | Some ([], v') => Some (ipush z u 1 v')
  | Some (r, v') => Some (ipush z u 1 (ipush z (ofbits r) 1 v'))
  | None => None
  end.
Lemma regrab_spec p u v v' X : regrab (blank p) u v = Some v' -> fits v X -> fits v' X.
Proof.
  unfold regrab. intros H Hv. destruct (grab _ _ v) as [[r v1]|] eqn:E; [|discriminate].
  destruct (grab_spec _ _ _ _ _ _ E Hv) as [Y [H1 ->]].
  assert (H2 : forall S, bits u *> S = bits u ^^ Pos.to_nat 1 *> S) by (intros; rewrite run_1; reflexivity).
  destruct r as [|r0 r]; injection H as <-; rewrite H2; apply ipush_spec; [exact H1|].
  replace ((r0 :: r) *> Y) with (bits (ofbits (r0 :: r)) ^^ Pos.to_nat 1 *> Y); [apply ipush_spec, H1|].
  rewrite run_1, bits_ofbits. reflexivity.
Qed.

(* [Rep (f ++ rev b)] in front of v, moved away from the head while v continues its period;
   rc : recut v where its blocks are out of phase with the period *)
Definition close (f b:list run) : list run := fold_right (fun x v => lpush (fst x) (snd x) v) (rev b) f.
Lemma close_spec f b : wd (close f b) = wd (f ++ rev b).
Proof.
  unfold close. induction f as [|[w n] f IH]; [reflexivity|]. cbn [fold_right fst snd app wd]. rewrite lpush_spec, IH.
  reflexivity.
Qed.
Definition badd (w n:positive) (b:list run) : list run := lpush w n b.
Lemma wd_rev_badd w n b : wd (rev (badd w n b)) = wd (rev b) ++ bits w ^^ Pos.to_nat n.
Proof.
  unfold badd. destruct b as [|[w' n'] t]; cbn [lpush]; [cbn; apply app_nil_r|].
  destruct (Pos.eqb_spec w w') as [->|]; cbn [rev]; rewrite !wd_app; cbn [wd]; rewrite !app_nil_r; [|reflexivity].
  rewrite Pos.add_comm, Pos2Nat.inj_add, pow_add, app_assoc. reflexivity.
Qed.

Fixpoint align (z:positive) (rc:bool) (fuel:nat) (f b:list run) (v:side) : side :=
  match fuel with
  | O => Rep (close f b) :: v
  | S fuel =>
    match f with
    | [] => match b with [] => v | _ => align z rc fuel (rev b) [] v end
    | (w,n) :: f' =>
      match v with
      | Run w' m :: t =>
        if Pos.eqb w w' then
          match f', b with
          | [], [] => ipush z w m (align z rc fuel f b t)
          | _, _ =>
            match Pos.compare n m with
            | Eq => ipush z w n (align z rc fuel f' (badd w n b) t)
            | Lt => ipush z w n (align z rc fuel f' (badd w n b) (Run w (Pos.sub m n) :: t))
            | Gt => ipush z w m (align z rc fuel ((w,Pos.sub n m) :: f') (badd w m b) t)
            end
          end
        else if rc then match regrab z w v with Some v' => align z rc fuel f b v' | None => Rep (close f b) :: v end
        else Rep (close f b) :: v
      | _ => Rep (close f b) :: v
      end
    end
  end.

Lemma pow_nil k : ([]:list Sym) ^^ k = [].
Proof. induction k as [|k IH]; cbn; auto. Qed.
Lemma pow_mult (w:list Sym) a k : (w ^^ a) ^^ k = w ^^ (a * k).
Proof.
  induction k as [|k IH]; [rewrite Nat.mul_0_r; reflexivity|]. cbn [lpow]. rewrite IH, <- pow_add. f_equal. lia.
Qed.

Lemma align_spec p rc fuel : forall f b v k X, fits v X -> fits (align (blank p) rc fuel f b v) (wd (f ++ rev b) ^^ (S k) *> X).
Proof.
  induction fuel as [|fuel IH]; intros f b v k X Hv.
  { cbn [align]. exists k, X. split; [exact Hv|]. rewrite close_spec. reflexivity. }
  assert (Hd : fits (Rep (close f b) :: v) (wd (f ++ rev b) ^^ (S k) *> X))
    by (exists k, X; split; [exact Hv|]; rewrite close_spec; reflexivity).
  cbn [align]. destruct f as [|[w n] f'].
  { destruct b as [|b0 b1]; [cbn [app rev wd]; rewrite pow_nil; exact Hv|].
    pose proof (IH (rev (b0 :: b1)) [] v k X Hv) as H. cbn [rev] in H. rewrite app_nil_r in H. exact H. }
  destruct v as [|[w' m|s] t]; try exact Hd. destruct (Pos.eqb_spec w w') as [<-|].
  2:{ destruct rc; [|exact Hd]. destruct (regrab _ _ _) as [v'|] eqn:E; [|exact Hd].
      exact (IH _ b v' k X (regrab_spec _ _ _ _ _ E Hv)). }
  destruct Hv as [Y [Hv ->]].
  (* moving a prefix a of the period *)
  assert (Hmv : forall a c Z, wd ((w,n) :: f' ++ rev b) = a ++ c ->
            wd ((w,n) :: f' ++ rev b) ^^ (S k) *> a *> Z = a *> (c ++ a) ^^ (S k) *> Z).
  { intros a c Z E. rewrite E, <- !Str_app_assoc, pow_rot. reflexivity. }
  assert (Hgen : fits (match Pos.compare n m with
            | Eq => ipush (blank p) w n (align (blank p) rc fuel f' (badd w n b) t)
            | Lt => ipush (blank p) w n (align (blank p) rc fuel f' (badd w n b) (Run w (Pos.sub m n) :: t))
            | Gt => ipush (blank p) w m (align (blank p) rc fuel ((w,Pos.sub n m) :: f') (badd w m b) t)
            end) (wd (((w,n) :: f') ++ rev b) ^^ (S k) *> bits w ^^ Pos.to_nat m *> Y)).
  { change (((w,n) :: f') ++ rev b) with ((w,n) :: f' ++ rev b).
    destruct (Pos.compare_spec n m) as [->|Hl|Hg].
    - rewrite (Hmv _ (wd (f' ++ rev b))) by reflexivity. apply ipush_spec.
      pose proof (IH f' (badd w m b) t k Y Hv) as H. rewrite wd_app, wd_rev_badd, app_assoc, <- wd_app in H. exact H.
    - rewrite (pow_split w n m Hl), Str_app_assoc, (Hmv _ (wd (f' ++ rev b))) by reflexivity. apply ipush_spec.
      assert (Hv' : fits (Run w (m - n) :: t) (bits w ^^ Pos.to_nat (m - n) *> Y)) by (exists Y; split; [exact Hv|reflexivity]).
      pose proof (IH f' (badd w n b) _ k _ Hv') as H. rewrite wd_app, wd_rev_badd, app_assoc, <- wd_app in H. exact H.
    - rewrite (Hmv _ (wd ((w,(n-m)%positive) :: f' ++ rev b)))
        by (cbn [wd]; rewrite app_assoc, <- pow_split by exact Hg; reflexivity).
      apply ipush_spec. pose proof (IH ((w,(n-m)%positive) :: f') (badd w m b) t k Y Hv) as H.
      rewrite wd_app, wd_rev_badd, app_assoc, <- wd_app in H. exact H. }
  destruct f' as [|f0 f1]; [|exact Hgen]. destruct b as [|b0 b1]; [|exact Hgen].
  (* one-block period: the whole run commutes *)
  replace (wd ([(w,n)] ++ rev []) ^^ (S k) *> bits w ^^ Pos.to_nat m *> Y)
    with (bits w ^^ Pos.to_nat m *> wd ([(w,n)] ++ rev []) ^^ (S k) *> Y); [apply ipush_spec, IH, Hv|].
  cbn [rev app wd]. rewrite app_nil_r, pow_mult, <- !Str_app_assoc, <- !pow_add. do 2 f_equal. lia.
Qed.

(** * Inclusion of sides *)
Fixpoint istrip1 (w n:positive) (v:side) : option side :=
  match v with
  | Run w' m :: t =>
    if Pos.eqb w w' then
      match Pos.compare n m with Eq => Some t | Lt => Some (Run w' (Pos.sub m n) :: t) | Gt => istrip1 w (Pos.sub n m) t end
    else None
  | _ => None
  end.
Lemma istrip1_spec w v : forall n v' X, istrip1 w n v = Some v' -> fits v X ->
  exists Y, fits v' Y /\ X = bits w ^^ Pos.to_nat n *> Y.
Proof.
  induction v as [|[w' m|s] t IH]; intros n v' X H Hv; cbn [istrip1] in H; try discriminate.
  destruct (Pos.eqb_spec w w') as [<-|]; [|discriminate]. destruct Hv as [Y [Hv ->]].
  destruct (Pos.compare_spec n m) as [->|Hl|Hg].
  - injection H as <-. exists Y. auto.
  - injection H as <-. eexists. split; [exists Y; split; [exact Hv|reflexivity]|].
    rewrite <- Str_app_assoc, <- pow_split by exact Hl. reflexivity.
  - destruct (IH _ _ _ H Hv) as [Z [H1 ->]]. exists Z. split; [exact H1|].
    rewrite <- Str_app_assoc, <- pow_split by exact Hg. reflexivity.
Qed.
Fixpoint istrip (a:list run) (v:side) : option side :=
  match a with [] => Some v | (w,n) :: a => match istrip1 w n v with Some v => istrip a v | None => None end end.
Lemma istrip_spec a : forall v v' X, istrip a v = Some v' -> fits v X -> exists Y, fits v' Y /\ X = wd a *> Y.
Proof.
  induction a as [|[w n] a IH]; intros v v' X H Hv; cbn [istrip] in H; [injection H as <-; exists X; auto|].
  destruct (istrip1 w n v) as [v1|] eqn:E; [|discriminate].
  destruct (istrip1_spec _ _ _ _ _ E Hv) as [Y [H1 ->]]. destruct (IH _ _ _ H H1) as [Z [H2 ->]].
  exists Z. split; [exact H2|]. cbn [wd]. rewrite Str_app_assoc. reflexivity.
Qed.

Fixpoint runs_eqb (a b:list run) : bool :=
  match a, b with
  | [], [] => true
  | (w,n) :: a, (w',n') :: b => (Pos.eqb w w' && Pos.eqb n n' && runs_eqb a b)%bool
  | _, _ => false
  end.
Lemma runs_eqb_eq a : forall b, runs_eqb a b = true -> a = b.
Proof.
  induction a as [|[w n] a IH]; intros [|[w' n'] b] H; cbn in H; try discriminate; [reflexivity|].
  apply andb_true_iff in H as [H H3]. apply andb_true_iff in H as [H1 H2].
  apply Pos.eqb_eq in H1, H2. apply IH in H3. congruence.
Qed.

(* every tape of v is a tape of u; g : the repeater at the head of u already has a copy *)
Fixpoint incl (fuel:nat) (g:bool) (v u:side) : bool :=
  match fuel with
  | O => false
  | S fuel =>
    match u with
    | [] => match v with [] => true | _ => false end
    | Run w n :: u' => match istrip1 w n v with Some v' => incl fuel false v' u' | None => false end
    | Rep s :: u' =>
      let other := match istrip s v with
                   | Some v' => incl fuel true v' u
                   | None => if g then incl fuel false v u' else false
                   end in
      match v with
      | Rep s' :: v' => if runs_eqb s' s then incl fuel true v' u else if g then incl fuel false v u' else false
      | _ => other
      end
    end
  end.
Definition fitsg (g:bool) (u:side) (X:Stream Sym) : Prop :=
  match g, u with true, Rep s :: t => exists k Y, fits t Y /\ X = wd s ^^ k *> Y | _, _ => fits u X end.

Lemma incl_spec fuel : forall g v u X, incl fuel g v u = true -> fits v X -> fitsg g u X.
Proof.
  induction fuel as [|fuel IH]; intros g v u X H Hv; cbn [incl] in H; [discriminate|].
  destruct u as [|[w n|s] u'].
  - destruct v; [|discriminate]. destruct g; exact Hv.
  - destruct (istrip1 w n v) as [v'|] eqn:E; [|discriminate].
    destruct (istrip1_spec _ _ _ _ _ E Hv) as [Y [H1 ->]].
    assert (H2 : fits (Run w n :: u') (bits w ^^ Pos.to_nat n *> Y)) by (exists Y; split; [exact (IH _ _ _ _ H H1)|reflexivity]).
    destruct g; exact H2.
  - (* one or more copies are absorbed, then the same repeater again *)
    assert (Hc : forall k v' Y, incl fuel true v' (Rep s :: u') = true -> fits v' Y ->
              fitsg g (Rep s :: u') (wd s ^^ (S k) *> Y)).
    { intros k v' Y H1 H2. destruct (IH _ _ _ _ H1 H2) as [j [Z [H3 ->]]].
      assert (E : wd s ^^ (S k) *> wd s ^^ j *> Z = wd s ^^ (S (k + j)) *> Z)
        by (rewrite <- Str_app_assoc, <- pow_add; reflexivity).
      rewrite E. destruct g; [exists (S (k+j)), Z|exists (k+j), Z]; auto. }
    assert (He : (if g then incl fuel false v u' else false) = true -> fitsg g (Rep s :: u') X).
    { destruct g; [|discriminate]. intros H1. exists O, X. split; [exact (IH _ _ _ _ H1 Hv)|reflexivity]. }
    assert (Ho : (match istrip s v with
                   | Some v' => incl fuel true v' (Rep s :: u')
                   | None => if g then incl fuel false v u' else false
                   end) = true -> fitsg g (Rep s :: u') X).
    { destruct (istrip s v) as [v'|] eqn:E; [|exact He]. intros H1.
      destruct (istrip_spec _ _ _ _ E Hv) as [Y [H2 ->]]. specialize (Hc O v' Y H1 H2).
      cbn [lpow] in Hc. rewrite app_nil_r in Hc. exact Hc. }
    destruct v as [|[w n|s'] v']; [exact (Ho H)|exact (Ho H)|].
    destruct (runs_eqb s' s) eqn:E; [|exact (He H)]. apply runs_eqb_eq in E. subst s'.
    destruct Hv as [k [Y [Hv ->]]]. exact (Hc k v' Y H Hv).
Qed.

(** * Cells: marking repeaters and comparing configurations at the level of single cells *)
(* cut a word in blocks of p cells; the farthest one may be shorter *)
Fixpoint chunk (p fuel:nat) (l:list Sym) : list run :=
  match l with
  | [] => []
  | _ => match fuel with
         | O => [(ofbits l, xH)]
         | S fuel => lpush (ofbits (firstn p l)) 1 (chunk p fuel (skipn p l))
         end
  end.
Lemma word_1 (w:list Sym) : w ^^ Pos.to_nat 1 = w.
Proof. change (Pos.to_nat 1) with 1%nat. cbn. apply app_nil_r. Qed.
Lemma chunk_spec p fuel : forall l, wd (chunk p fuel l) = l.
Proof.
  induction fuel as [|fuel IH]; intros [|a l]; cbn [chunk]; try reflexivity.
  - cbn [wd]. rewrite word_1, bits_ofbits. apply app_nil_r.
  - rewrite lpush_spec, IH, word_1, bits_ofbits. apply firstn_skipn.
Qed.
Definition chunks (p:nat) (l:list Sym) : list run := chunk p (length l) l.

(* the cells of a side without repeaters *)
Fixpoint cells (v:side) : option (list Sym) :=
  match v with
  | [] => Some []
  | Run w n :: t => match cells t with Some l => Some (Pos.iter (app (bits w)) l n) | None => None end
  | Rep _ :: _ => None
  end.
Lemma iter_app (w l:list Sym) n : Pos.iter (app w) l n = w ^^ Pos.to_nat n ++ l.
Proof.
  rewrite Pos2Nat.inj_iter. induction (Pos.to_nat n) as [|k IH]; [reflexivity|].
  cbn [lpow]. rewrite <- app_assoc, <- IH. reflexivity.
Qed.
Lemma cells_spec v : forall l X, cells v = Some l -> fits v X -> X = l *> const s0.
Proof.
  induction v as [|[w n|s] t IH]; intros l X H Hv; cbn [cells] in H; [injection H as <-; exact Hv| |discriminate].
  destruct (cells t) as [l'|]; [|discriminate]. injection H as <-. destruct Hv as [Y [Hv ->]].
  rewrite (IH l' Y eq_refl Hv), iter_app, Str_app_assoc. reflexivity.
Qed.

(* ms : (cells before the repeater, cells of the repeater); a repeater of 0 cells only forces a cut *)
Fixpoint markc (z:positive) (p fl:nat) (ms:list (N * N)) (l:list Sym) : side :=
  match ms with
  | [] => ipushl z (chunks p l) []
  | (a,b) :: ms =>
    let l1 := skipn (N.to_nat a) l in
    ipushl z (chunks p (firstn (N.to_nat a) l))
      (align z true fl (chunks p (firstn (N.to_nat b) l1)) [] (markc z p fl ms (skipn (N.to_nat b) l1)))
  end.
Lemma markc_spec q p fl ms : forall l, fits (markc (blank q) p fl ms l) (l *> const s0).
Proof.
  induction ms as [|[a b] ms IH]; intros l; cbn [markc].
  - pose proof (ipushl_spec q (chunks p l) [] (const s0) eq_refl) as H. unfold chunks in H at 2.
    rewrite chunk_spec in H. exact H.
  - set (l1 := skipn (N.to_nat a) l).
    pose proof (align_spec q true fl (chunks p (firstn (N.to_nat b) l1)) [] _ O _ (IH (skipn (N.to_nat b) l1))) as H.
    apply (ipushl_spec q (chunks p (firstn (N.to_nat a) l))) in H.
    cbn [rev lpow] in H. rewrite !app_nil_r in H. unfold chunks in H at 3 4. rewrite !chunk_spec in H.
    rewrite <- !Str_app_assoc, <- app_assoc, firstn_skipn in H. unfold l1 in H. rewrite firstn_skipn in H. exact H.
Qed.
Definition mark (z:positive) (p fl:nat) (ms:list (N * N)) (v:side) : option side :=
  match cells v with Some l => Some (markc z p fl ms l) | None => None end.
Lemma mark_spec q p fl ms v v' X : mark (blank q) p fl ms v = Some v' -> fits v X -> fits v' X.
Proof.
  unfold mark. intros H Hv. destruct (cells v) as [l|] eqn:E; [|discriminate]. injection H as <-.
  rewrite (cells_spec _ _ _ E Hv). apply markc_spec.
Qed.

(* the same tapes in blocks of one cell, repeaters as far from the head as possible *)
Fixpoint norm1 (fl:nat) (v:side) : side :=
  match v with
  | [] => []
  | Run w n :: t =>
    match chunks 1 (bits w) with
    | [(c,m)] => ipush (blank 1) c (m * n) (norm1 fl t)
    | r => Pos.iter (ipushl (blank 1) r) (norm1 fl t) n
    end
  | Rep s :: t => align (blank 1) false fl (chunks 1 (wd s)) [] (norm1 fl t)
  end.
Lemma norm1_spec fl v : forall X, fits v X -> fits (norm1 fl v) X.
Proof.
  induction v as [|[w n|s] t IH]; intros X H; [exact H| |].
  - destruct H as [Y [H ->]]. apply IH in H. cbn [norm1].
    pose proof (chunk_spec 1 (length (bits w)) (bits w)) as E. fold (chunks 1 (bits w)) in E.
    assert (Hg : fits (Pos.iter (ipushl (blank 1) (chunks 1 (bits w))) (norm1 fl t) n) (bits w ^^ Pos.to_nat n *> Y)).
    { rewrite Pos2Nat.inj_iter. induction (Pos.to_nat n) as [|k IHk]; [exact H|].
      cbn [lpow]. rewrite Str_app_assoc. apply (ipushl_spec 1 (chunks 1 (bits w))) in IHk. rewrite E in IHk. exact IHk. }
    destruct (chunks 1 (bits w)) as [|[c m] [|r1 r2]]; try exact Hg.
    apply (ipush_spec 1 c (m * n)) in H. cbn [wd] in E. rewrite app_nil_r in E.
    rewrite <- E, pow_mult, <- Pos2Nat.inj_mul. exact H.
  - destruct H as [k [Y [H ->]]]. apply IH in H. cbn [norm1].
    pose proof (align_spec 1 false fl (chunks 1 (wd s)) [] _ k Y H) as H1. cbn [rev] in H1. rewrite app_nil_r in H1.
    unfold chunks in H1 at 2. rewrite chunk_spec in H1. exact H1.
Qed.

(* conversely, normalising does not enlarge the set of tapes *)
Lemma ipush_inv p w n v X : fits (ipush (blank p) w n v) X -> exists Y, fits v Y /\ X = bits w ^^ Pos.to_nat n *> Y.
Proof.
  destruct v as [|[w' n'|s] t]; cbn [ipush].
  - destruct (Pos.eqb_spec w (blank p)) as [->|].
    + intros H. cbn [fits] in H. subst X. exists (const s0). split; [reflexivity|]. symmetry; apply blank_pow.
    + intros [Y [H ->]]. exists Y. auto.
  - destruct (Pos.eqb_spec w w') as [->|]; [|intros H; exact H].
    intros [Y [H ->]]. exists (bits w' ^^ Pos.to_nat n' *> Y). split; [exists Y; auto|].
    rewrite Pos2Nat.inj_add, pow_add, Str_app_assoc. reflexivity.
  - intros H; exact H.
Qed.
Lemma ipushl_inv p a v : forall X, fits (ipushl (blank p) a v) X -> exists Y, fits v Y /\ X = wd a *> Y.
Proof.
  induction a as [|[w n] a IH]; intros X H; [exists X; auto|]. cbn [ipushl] in H.
  apply ipush_inv in H as [Y [H ->]]. destruct (IH _ H) as [Z [H1 ->]]. exists Z. split; [exact H1|].
  cbn [wd]. rewrite Str_app_assoc. reflexivity.
Qed.
Lemma align_inv p fuel : forall f b v X, fits (align (blank p) false fuel f b v) X ->
  exists k Y, fits v Y /\ X = wd (f ++ rev b) ^^ (S k) *> Y.
Proof.
  induction fuel as [|fuel IH]; intros f b v X.
  { intros [k [Y [Hv ->]]]. exists k, Y. rewrite close_spec. auto. }
  assert (Hd : fits (Rep (close f b) :: v) X -> exists k Y, fits v Y /\ X = wd (f ++ rev b) ^^ (S k) *> Y)
    by (intros [k [Y [Hv ->]]]; exists k, Y; rewrite close_spec; auto).
  cbn [align]. destruct f as [|[w n] f'].
  { destruct b as [|b0 b1]; intros H; [exists O, X; split; [exact H|]; cbn [app rev wd]; rewrite pow_nil; reflexivity|].
    destruct (IH _ _ _ _ H) as [k [Y [H1 ->]]]. exists k, Y. split; [exact H1|]. cbn [rev app]. rewrite app_nil_r. reflexivity. }
  destruct v as [|[w' m|s] t]; try exact Hd. destruct (Pos.eqb_spec w w') as [<-|]; [|exact Hd]. clear Hd.
  assert (Hmv : forall a c k Z, wd ((w,n) :: f' ++ rev b) = a ++ c ->
            a *> (c ++ a) ^^ (S k) *> Z = wd ((w,n) :: f' ++ rev b) ^^ (S k) *> a *> Z).
  { intros a c k Z E. rewrite E, <- !Str_app_assoc, pow_rot. reflexivity. }
  assert (Hgen : fits (match Pos.compare n m with
            | Eq => ipush (blank p) w n (align (blank p) false fuel f' (badd w n b) t)
            | Lt => ipush (blank p) w n (align (blank p) false fuel f' (badd w n b) (Run w (Pos.sub m n) :: t))
            | Gt => ipush (blank p) w m (align (blank p) false fuel ((w,Pos.sub n m) :: f') (badd w m b) t)
            end) X -> exists k Y, fits (Run w m :: t) Y /\ X = wd (((w,n) :: f') ++ rev b) ^^ (S k) *> Y).
  { change (((w,n) :: f') ++ rev b) with ((w,n) :: f' ++ rev b).
    destruct (Pos.compare_spec n m) as [->|Hl|Hg]; intros H; apply ipush_inv in H as [Y [H ->]];
      destruct (IH _ _ _ _ H) as [k [Z [H1 ->]]]; rewrite wd_app, wd_rev_badd, app_assoc, <- wd_app.
    - exists k, (bits w ^^ Pos.to_nat m *> Z). split; [exists Z; auto|]. apply Hmv. reflexivity.
    - destruct H1 as [V [H1 ->]]. exists k, (bits w ^^ Pos.to_nat m *> V). split; [exists V; auto|].
      rewrite (Hmv _ (wd (f' ++ rev b))) by reflexivity. rewrite (pow_split w n m Hl), Str_app_assoc. reflexivity.
    - exists k, (bits w ^^ Pos.to_nat m *> Z). split; [exists Z; auto|].
      apply (Hmv _ (wd ((w,(n-m)%positive) :: f' ++ rev b))).
      cbn [wd]. rewrite app_assoc, <- pow_split by exact Hg. reflexivity. }
  destruct f' as [|f0 f1]; [|exact Hgen]. destruct b as [|b0 b1]; [|exact Hgen]. clear Hgen Hmv.
  intros H. apply ipush_inv in H as [Y [H ->]]. destruct (IH _ _ _ _ H) as [k [Z [H1 ->]]].
  exists k, (bits w ^^ Pos.to_nat m *> Z). split; [exists Z; auto|].
  cbn [rev app wd]. rewrite app_nil_r, pow_mult, <- !Str_app_assoc, <- !pow_add. do 2 f_equal. lia.
Qed.
Lemma norm1_inv fl v : forall X, fits (norm1 fl v) X -> fits v X.
Proof.
  induction v as [|[w n|s] t IH]; intros X H; [exact H| |]; cbn [norm1] in H.
  - pose proof (chunk_spec 1 (length (bits w)) (bits w)) as E. fold (chunks 1 (bits w)) in E.
    assert (Hg : forall X, fits (Pos.iter (ipushl (blank 1) (chunks 1 (bits w))) (norm1 fl t) n) X -> fits (Run w n :: t) X).
    { clear X H. intros X H. rewrite Pos2Nat.inj_iter in H. cbn [fits].
      revert X H. induction (Pos.to_nat n) as [|k IHk]; intros X H; [exists X; split; [apply IH, H|reflexivity]|].
      apply ipushl_inv in H as [Y [H ->]]. destruct (IHk _ H) as [Z [H1 ->]]. exists Z. split; [exact H1|].
      rewrite E. cbn [lpow]. rewrite Str_app_assoc. reflexivity. }
    destruct (chunks 1 (bits w)) as [|[c m] [|r1 r2]]; try exact (Hg X H).
    apply ipush_inv in H as [Y [H ->]]. exists Y. split; [apply IH, H|]. cbn [wd] in E. rewrite app_nil_r in E.
    rewrite <- E, pow_mult, <- Pos2Nat.inj_mul. reflexivity.
  - apply align_inv in H as [k [Y [H ->]]]. exists k, Y. split; [apply IH, H|].
    cbn [rev]. rewrite app_nil_r. unfold chunks. rewrite chunk_spec. reflexivity.
Qed.

Section Machine.
Variable tm : TM.
Variable p K : nat.

(** * Window outcomes, memoized *)
Definition gent (m:memo) (q:Q) (d:dir) (bk fr:positive) : ent * memo :=
  let k := qd q d in
  match mget m k bk fr with Some e => (e, m) | None => let e := mkent tm p K q d bk fr in (e, mset m k bk fr e) end.
Lemma gent_spec m q d bk fr : MOK tm m -> entok tm q d bk fr (fst (gent m q d bk fr)) /\ MOK tm (snd (gent m q d bk fr)).
Proof.
  intros H. unfold gent. destruct (mget m (qd q d) bk fr) as [e|] eqn:E; cbn [fst snd].
  - split; [apply H, E|exact H].
  - split; [apply mkent_spec|]. apply MOK_set; [exact H|apply mkent_spec].
Qed.

Lemma chain_plus q d w w1 out :
  (forall F B, conf q d w (w1 *> F) B -[ tm ]->+ conf q d w F (out *> B)) ->
  forall n F B, conf q d w (w1 ^^ (S n) *> F) B -[ tm ]->+ conf q d w F (out ^^ (S n) *> B).
Proof.
  intros H n F B. cbn [lpow]. rewrite Str_app_assoc. eapply progress_evstep_trans; [apply H|].
  eapply evstep_trans; [apply (chain tm q d w w1 out H n)|]. rewrite <- !Str_app_assoc.
  replace (out ^^ n ++ out) with (out ++ out ^^ n); [apply evstep_refl|]. symmetry; apply (lpow_shift out n).
Qed.
Lemma pos_S n : Pos.to_nat n = S (Pos.to_nat n - 1).
Proof. lia. Qed.
(** * Crossing one copy of a repeater: a finite tape *)
Definition lcf (x:st) (X Y:Stream Sym) := conf (sq x) (sd x) (bits (sb x)) (wd (sF x) *> X) (wd (sB x) *> Y).
Definition ltl (w n:positive) (t:list run) : list run := match n with xH => t | _ => (w,Pos.pred n) :: t end.
Lemma ltl_spec w n t : wd ((w,n) :: t) = bits w ++ wd (ltl w n t).
Proof.
  destruct (Pos.eq_dec n 1) as [->|H]; [cbn [wd ltl]; rewrite run_1; reflexivity|].
  cbn [wd]. rewrite (run_pred w n H), <- app_assoc. destruct n; [reflexivity|reflexivity|congruence].
Qed.

Definition lstep (x:st) : option st :=
  match sF x with
  | [] => None
  | (w,n) :: t =>
    let (e,m) := gent (sM x) (sq x) (sd x) (sb x) w in
    match e with
    | EFar q' out bk' =>
      if (q_eqb q' (sq x) && Pos.eqb bk' (sb x))%bool then Some (mkst q' (sd x) bk' t (lpush out n (sB x)) m)
      else Some (mkst q' (sd x) bk' (ltl w n t) (lpush out 1 (sB x)) m)
    | EBack q' out bk' => Some (mkst q' (opp (sd x)) bk' (sB x) (lpush out 1 (ltl w n t)) m)
    | _ => None
    end
  end.
Lemma lstep_spec x x' : MOK tm (sM x) -> lstep x = Some x' -> MOK tm (sM x') /\
  ((sd x' = sd x /\ forall X Y, lcf x X Y -[ tm ]->+ lcf x' X Y) \/
   (sd x' = opp (sd x) /\ forall X Y, lcf x X Y -[ tm ]->+ lcf x' Y X)).
Proof.
  intros Hm H. unfold lstep in H. destruct (sF x) as [|[w n] t] eqn:EF; [discriminate|].
  pose proof (gent_spec (sM x) (sq x) (sd x) (sb x) w Hm) as [He Hm'].
  destruct (gent _ _ _ _ _) as [e m]; cbn [fst snd] in He, Hm'.
  assert (E1 : forall X Y, lcf x X Y = conf (sq x) (sd x) (bits (sb x)) (bits w *> wd (ltl w n t) *> X) (wd (sB x) *> Y))
    by (intros; unfold lcf; rewrite EF, ltl_spec, Str_app_assoc; reflexivity).
  destruct e as [q' out bk'|q' out bk'| | |]; try discriminate.
  - destruct (q_eqb q' (sq x) && Pos.eqb bk' (sb x))%bool eqn:Eq.
    + apply andb_true_iff in Eq as [E2 E3]. apply q_eqb_eq in E2. apply Pos.eqb_eq in E3. subst q' bk'.
      injection H as <-. split; [exact Hm'|]. left. split; [reflexivity|]. intros X Y.
      unfold lcf; cbn [sq sd sb sF sB]. rewrite EF, lpush_spec. cbn [wd]. rewrite !Str_app_assoc, (pos_S n).
      apply chain_plus. intros F B. exact (He F B).
    + injection H as <-. split; [exact Hm'|]. left. split; [reflexivity|]. intros X Y. rewrite E1.
      unfold lcf; cbn [sq sd sb sF sB]. rewrite lpush_spec, run_1, Str_app_assoc. exact (He _ _).
  - injection H as <-. split; [exact Hm'|]. right. split; [reflexivity|]. intros X Y. rewrite E1.
    unfold lcf; cbn [sq sd sb sF sB]. rewrite lpush_spec, run_1, Str_app_assoc. exact (He _ _).
Qed.

Fixpoint lrun (fuel:nat) (x:st) : option st :=
  match sF x with
  | [] => Some x
  | _ => match fuel with O => None | S fuel => match lstep x with Some x => lrun fuel x | None => None end end
  end.
Lemma lrun_spec fuel : forall x x', MOK tm (sM x) -> lrun fuel x = Some x' -> MOK tm (sM x') /\ sF x' = [] /\
  ((sd x' = sd x /\ forall X Y, lcf x X Y -[ tm ]->* lcf x' X Y) \/
   (sd x' = opp (sd x) /\ forall X Y, lcf x X Y -[ tm ]->* lcf x' Y X)).
Proof.
  induction fuel as [|fuel IH]; intros x x' Hm H; cbn [lrun] in H; destruct (sF x) as [|r0 t] eqn:EF;
    try discriminate;
    try (injection H as <-; split; [exact Hm|split; [exact EF|left; split; [reflexivity|intros; apply evstep_refl]]]).
  destruct (lstep x) as [x1|] eqn:E; [|discriminate]. destruct (lstep_spec _ _ Hm E) as [Hm1 H1].
  destruct (IH _ _ Hm1 H) as [Hm2 [HF H2]]. split; [exact Hm2|]. split; [exact HF|].
  destruct H1 as [[D1 H1]|[D1 H1]], H2 as [[D2 H2]|[D2 H2]]; rewrite D1 in D2.
  1: left. 2,3: right. 4: left.
  all: split; [rewrite D2; try (destruct (sd x)); reflexivity|]; intros X Y;
    eapply evstep_trans; [apply progress_evstep, H1|apply H2].
Qed.

(** * The symbolic configuration *)
Record ist := mki { iq : Q; idr : dir; ib : positive; iF : side; iB : side; iM : memo }.
Definition icf (x:ist) (X Y:Stream Sym) := conf (iq x) (idr x) (bits (ib x)) X Y.
Definition In (x:ist) (c:Q * tape) := exists X Y, fits (iF x) X /\ fits (iB x) Y /\ c = icf x X Y.
Definition SR (x x':ist) := forall c, In x c -> exists c', In x' c' /\ c -[ tm ]->+ c'.

(* one window, the front block w being taken from F with F' left *)
Definition single (z:positive) (x:ist) (F':side) (e:ent) (m:memo) : option ist :=
  match e with
  | EFar q' out bk' => Some (mki q' (idr x) bk' F' (ipush z out 1 (iB x)) m)
  | EBack q' out bk' => Some (mki q' (opp (idr x)) bk' (iB x) (ipush z out 1 F') m)
  | _ => None
  end.
Definition istep (z:positive) (T:N) (fl:nat) (x:ist) : option ist :=
  match iF x with
  | [] => let (e,m) := gent (iM x) (iq x) (idr x) (ib x) z in single z x [] e m
  | Run w n :: t =>
    let (e,m) := gent (iM x) (iq x) (idr x) (ib x) w in
    match e with
    | EFar q' out bk' =>
      if (q_eqb q' (iq x) && Pos.eqb bk' (ib x))%bool then Some (mki q' (idr x) bk' t (ipush z out n (iB x)) m)
      else single z x (itl w n t) e m
    | _ => single z x (itl w n t) e m
    end
  | Rep s :: t =>
    match take T (iB x) with
    | Some (tl,B1) =>
      match lrun fl (mkst (iq x) (idr x) (ib x) s tl (iM x)) with
      | Some y =>
        if (q_eqb (sq y) (iq x) && Pos.eqb (sb y) (ib x) && dir_eqb (sd y) (idr x))%bool then
          match s, lstrip tl (sB y) with
          | _ :: _, Some o => Some (mki (iq x) (idr x) (ib x) t (ipushl z tl (align z true fl o [] B1)) (sM y))
          | _, _ => None
          end
        else None
      | None => None
      end
    | None => None
    end
  end.

Lemma single_spec x F' e m x' w : MOK tm m -> entok tm (iq x) (idr x) (ib x) w e ->
  (forall X, fits (iF x) X -> exists Y, fits F' Y /\ X = bits w *> Y) ->
  single (blank p) x F' e m = Some x' -> MOK tm (iM x') /\ SR x x'.
Proof.
  intros Hm He HF H. destruct e as [q' out bk'|q' out bk'| | |]; try discriminate; injection H as <-;
    (split; [exact Hm|]); intros c [X [Y [H1 [H2 ->]]]]; destruct (HF X H1) as [Z [H3 ->]].
  - eexists. split; [eexists _, _; cbn [iF iB]; split; [exact H3|split; [apply ipush_spec, H2|reflexivity]]|].
    rewrite run_1. exact (He Z Y).
  - eexists. split; [eexists _, _; cbn [iF iB]; split; [exact H2|split; [apply ipush_spec, H3|reflexivity]]|].
    rewrite run_1. exact (He Z Y).
Qed.

Lemma lrun_plus fuel x x' : MOK tm (sM x) -> sF x <> [] -> lrun fuel x = Some x' -> sd x' = sd x ->
  forall X Y, lcf x X Y -[ tm ]->+ lcf x' X Y.
Proof.
  intros Hm HF H D X Y. destruct fuel as [|fuel]; cbn [lrun] in H; destruct (sF x) as [|r0 t] eqn:EF; try congruence.
  destruct (lstep x) as [x1|] eqn:E; [|discriminate]. destruct (lstep_spec _ _ Hm E) as [Hm1 H1].
  destruct (lrun_spec _ _ _ Hm1 H) as [_ [_ H2]].
  destruct H1 as [[D1 H1]|[D1 H1]], H2 as [[D2 H2]|[D2 H2]]; rewrite D1, D in D2;
    try (destruct (sd x); discriminate); eapply progress_evstep_trans; [apply H1|apply H2|apply H1|apply H2].
Qed.

Lemma istep_spec T fl x x' : MOK tm (iM x) -> istep (blank p) T fl x = Some x' -> MOK tm (iM x') /\ SR x x'.
Proof.
  intros Hm H. unfold istep in H. destruct (iF x) as [|[w n|s] t] eqn:EF.
  - pose proof (gent_spec (iM x) (iq x) (idr x) (ib x) (blank p) Hm) as [He Hm'].
    destruct (gent _ _ _ _ _) as [e m]; cbn [fst snd] in He, Hm'.
    eapply single_spec; [exact Hm'|exact He| |exact H]. rewrite EF. intros X HX. cbn [fits] in HX. subst X.
    exists (const s0). split; [reflexivity|symmetry; apply blank_const].
  - pose proof (gent_spec (iM x) (iq x) (idr x) (ib x) w Hm) as [He Hm'].
    destruct (gent _ _ _ _ _) as [e m]; cbn [fst snd] in He, Hm'.
    assert (Hs : single (blank p) x (itl w n t) e m = Some x' -> MOK tm (iM x') /\ SR x x').
    { intros H1. eapply single_spec; [exact Hm'|exact He| |exact H1]. rewrite EF. apply itl_spec. }
    destruct e as [q' out bk'|q' out bk'| | |]; try exact (Hs H).
    destruct (q_eqb q' (iq x) && Pos.eqb bk' (ib x))%bool eqn:Eq; [|exact (Hs H)]. clear Hs.
    apply andb_true_iff in Eq as [E2 E3]. apply q_eqb_eq in E2. apply Pos.eqb_eq in E3. subst q' bk'.
    injection H as <-. split; [exact Hm'|]. intros c [X [Y [H1 [H2 ->]]]]. rewrite EF in H1. destruct H1 as [Z [H1 ->]].
    eexists. split; [eexists _, _; cbn [iF iB]; split; [exact H1|split; [apply ipush_spec, H2|reflexivity]]|].
    unfold icf; cbn [iq idr ib]. rewrite (pos_S n). apply chain_plus. intros F B. exact (He F B).
  - destruct (take T (iB x)) as [[tl B1]|] eqn:E1; [|discriminate].
    destruct (lrun _ _) as [y|] eqn:E2; [|discriminate].
    destruct (_ && _ && _)%bool eqn:Eq; [|discriminate].
    apply andb_true_iff in Eq as [Eq E5]. apply andb_true_iff in Eq as [E3 E4].
    apply q_eqb_eq in E3. apply Pos.eqb_eq in E4. apply dir_eqb_eq in E5.
    destruct s as [|s0' s1]; [discriminate|]. destruct (lstrip tl (sB y)) as [o|] eqn:E6; [|discriminate].
    injection H as <-. apply lstrip_spec in E6.
    destruct (lrun_spec _ _ _ (Hm : MOK tm (sM (mkst _ _ _ _ _ _))) E2) as [Hm' [HF _]].
    split; [exact Hm'|]. set (s := s0' :: s1) in *.
    assert (HR : forall X Y, conf (iq x) (idr x) (bits (ib x)) (wd s *> X) (wd tl *> Y) -[ tm ]->+
                        conf (iq x) (idr x) (bits (ib x)) X (wd tl *> wd o *> Y)).
    { intros X Y. pose proof (fun Hne => lrun_plus _ _ _ (Hm : MOK tm (sM (mkst _ _ _ _ _ _))) Hne E2 E5 X Y) as H.
      unfold lcf in H; cbn [sq sd sb sF sB] in H. rewrite HF, E3, E4, E5, E6, Str_app_assoc in H.
      apply H. discriminate. }
    assert (HP : forall k X Y, conf (iq x) (idr x) (bits (ib x)) (wd s ^^ (S k) *> X) (wd tl *> Y) -[ tm ]->+
                        conf (iq x) (idr x) (bits (ib x)) X (wd tl *> wd o ^^ (S k) *> Y)).
    { induction k as [|k IH]; intros X Y.
      - cbn [lpow]. rewrite !app_nil_r. apply HR.
      - change (wd s ^^ S (S k)) with (wd s ++ wd s ^^ (S k)). rewrite Str_app_assoc.
        eapply progress_trans; [apply HR|]. pose proof (IH X (wd o *> Y)) as H.
        rewrite <- (Str_app_assoc (wd o ^^ (S k)) (wd o) Y) in H.
        replace (wd o ^^ (S k) ++ wd o) with (wd o ^^ (S (S k))) in H; [exact H|].
        symmetry. apply (lpow_shift (wd o) (S k)). }
    intros c [X [Y [H1 [H2 ->]]]]. rewrite EF in H1. destruct H1 as [k [Z [H1 ->]]].
    destruct (take_spec _ _ _ _ _ E1 H2) as [W [H3 ->]].
    eexists. split; [|apply HP]. eexists _, _; cbn [iF iB]. split; [exact H1|]. split; [|reflexivity].
    apply ipushl_spec. pose proof (align_spec p true fl o [] B1 k W H3) as H. cbn [rev] in H. rewrite app_nil_r in H. exact H.
Qed.

(** * Iteration and the checker *)
Fixpoint iiter (z:positive) (T:N) (fl:nat) (n:positive) (x:ist) : option ist :=
  match n with
  | xH => istep z T fl x
  | xO n => match iiter z T fl n x with Some x => iiter z T fl n x | None => None end
  | xI n => match istep z T fl x with
            | Some x => match iiter z T fl n x with Some x => iiter z T fl n x | None => None end
            | None => None
            end
  end.
Lemma SR_trans x y z : SR x y -> SR y z -> SR x z.
Proof.
  intros H1 H2 c Hc. destruct (H1 c Hc) as [c1 [Hc1 R1]]. destruct (H2 c1 Hc1) as [c2 [Hc2 R2]].
  exists c2. split; [exact Hc2|]. eapply progress_trans; eassumption.
Qed.
Lemma iiter_spec T fl n : forall x x', MOK tm (iM x) -> iiter (blank p) T fl n x = Some x' -> MOK tm (iM x') /\ SR x x'.
Proof.
  induction n as [n IH|n IH|]; intros x x' Hm H; cbn [iiter] in H; [| |eapply istep_spec; eassumption].
  - destruct (istep _ _ _ x) as [x1|] eqn:E1; [|discriminate]. destruct (iiter _ _ _ n x1) as [x2|] eqn:E2; [|discriminate].
    destruct (istep_spec _ _ _ _ Hm E1) as [M1 S1]. destruct (IH _ _ M1 E2) as [M2 S2]. destruct (IH _ _ M2 H) as [M3 S3].
    split; [exact M3|]. eapply SR_trans; [exact S1|eapply SR_trans; eassumption].
  - destruct (iiter _ _ _ n x) as [x1|] eqn:E1; [|discriminate].
    destruct (IH _ _ Hm E1) as [M1 S1]. destruct (IH _ _ M1 H) as [M2 S2].
    split; [exact M2|]. eapply SR_trans; eassumption.
Qed.
Definition iiterN (z:positive) (T:N) (fl:nat) (n:N) (x:ist) : option ist :=
  match n with N0 => Some x | Npos n => iiter z T fl n x end.

Definition istart (z:positive) : ist := mki A R z [] [] (PM.empty _).

Definition back (fl:nat) (x y:ist) : bool :=   (* every configuration of x is one of y *)
  (q_eqb (iq x) (iq y) && dir_eqb (idr x) (idr y) && Pos.eqb (ib x) (ib y)
   && incl fl false (norm1 fl (iF x)) (norm1 fl (iF y)) && incl fl false (norm1 fl (iB x)) (norm1 fl (iB y)))%bool.
Lemma back_spec fl x y c : back fl x y = true -> In x c -> In y c.
Proof.
  unfold back. intros H [X [Y [H1 [H2 ->]]]].
  apply andb_true_iff in H as [H E5]. apply andb_true_iff in H as [H E4]. apply andb_true_iff in H as [H E3].
  apply andb_true_iff in H as [E1 E2]. apply q_eqb_eq in E1. apply dir_eqb_eq in E2. apply Pos.eqb_eq in E3.
  exists X, Y. unfold icf. rewrite E1, E2, E3.
  split; [exact (norm1_inv _ _ _ (incl_spec _ _ _ _ _ E4 (norm1_spec _ _ _ H1)))|]. split; [exact (norm1_inv _ _ _ (incl_spec _ _ _ _ _ E5 (norm1_spec _ _ _ H2)))|reflexivity].
Qed.

Definition bounce0 (z:positive) (N0:positive) (ma mb:list (N * N)) (T:N) (fl:nat) (N1:N) (N2:positive) : bool :=
  match iiter z T fl N0 (istart z) with
  | Some x0 =>
    match mark z p fl ma (iF x0), mark z p fl mb (iB x0) with
    | Some F1, Some B1 =>
      match iiterN z T fl N1 (mki (iq x0) (idr x0) (ib x0) F1 B1 (iM x0)) with
      | Some x1 => match iiter z T fl N2 x1 with Some x2 => back fl x2 x1 | None => false end
      | None => false
      end
    | _, _ => false
    end
  | None => false
  end.

Lemma bounce0_spec N0 ma mb T fl N1 N2 : bounce0 (blank p) N0 ma mb T fl N1 N2 = true -> ~ halts tm c0.
Proof.
  unfold bounce0. intros H.
  destruct (iiter _ _ _ N0 _) as [x0|] eqn:E0; [|discriminate].
  destruct (mark _ _ _ ma _) as [F1|] eqn:EF; [|discriminate]. destruct (mark _ _ _ mb _) as [B1|] eqn:EB; [|discriminate].
  destruct (iiterN _ _ _ _ _) as [x1|] eqn:E1; [|discriminate]. destruct (iiter _ _ _ N2 _) as [x2|] eqn:E2; [|discriminate].
  destruct (iiter_spec _ _ _ _ _ (MOK_empty tm : MOK tm (iM (istart (blank p)))) E0) as [M0 S0].
  assert (I0 : In (istart (blank p)) c0).
  { exists (const s0), (const s0). split; [reflexivity|]. split; [reflexivity|].
    unfold icf, istart; cbn [iq idr ib conf]. rewrite blank_const. reflexivity. }
  destruct (S0 _ I0) as [ca [Ia Ra]].
  set (x0' := mki (iq x0) (idr x0) (ib x0) F1 B1 (iM x0)) in *.
  assert (Ia' : In x0' ca).
  { destruct Ia as [X [Y [H1 [H2 ->]]]]. exists X, Y.
    split; [exact (mark_spec _ _ _ _ _ _ _ EF H1)|]. split; [exact (mark_spec _ _ _ _ _ _ _ EB H2)|reflexivity]. }
  assert (H1 : MOK tm (iM x1) /\ exists cb, In x1 cb /\ ca -[ tm ]->* cb).
  { destruct N1 as [|N1]; cbn [iiterN] in E1.
    - injection E1 as <-. split; [exact M0|]. exists ca. split; [exact Ia'|apply evstep_refl].
    - destruct (iiter_spec _ _ _ _ _ (M0 : MOK tm (iM x0')) E1) as [M1 S1]. split; [exact M1|].
      destruct (S1 _ Ia') as [cb [Ib Rb]]. exists cb. split; [exact Ib|apply progress_evstep, Rb]. }
  destruct H1 as [M1 [cb [Ib Rb]]]. destruct (iiter_spec _ _ _ _ _ M1 E2) as [_ S2].
  eapply multistep_nonhalt; [eapply evstep_trans; [apply progress_evstep, Ra|exact Rb]|].
  apply (progress_nonhalt tm (In x1)); [|exact Ib].
  intros c Hc. destruct (S2 c Hc) as [c' [H1 H2]]. exists c'. split; [exact (back_spec _ _ _ _ H H1)|exact H2].
Qed.
End Machine.

Definition bounce (tm:TM) (p K:nat) (N0:positive) (ma mb:list (N * N)) (T:N) (fl:nat) (N1:N) (N2:positive) : bool :=
  bounce0 tm p K (blank p) N0 ma mb T fl N1 N2.
Theorem bounce_spec tm p K N0 ma mb T fl N1 N2 : bounce tm p K N0 ma mb T fl N1 N2 = true -> ~ halts tm c0.
Proof. apply bounce0_spec. Qed.
