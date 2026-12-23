(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/TM.v and verify/Individual62.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). Accelerated block simulator, see coq/framework/README.md. *)
(* Verified accelerated block simulator for BB(7).

   The tape is a run-length list of blocks of p cells.  The head enters a window made of the block it carries (back) and
   the next block (front); the window is simulated cell by cell until the head leaves it, and the outcome is memoized.
   If a window leaves the state, the direction and the carried block unchanged, the whole run of equal blocks is crossed
   at once.  Verdicts:
     Some true   the machine halts;
     Some false  it does not: either the head cycles inside a window, or it runs off into blank tape repeating itself.

   Theorem accel_spec : accel tm p K N = Some b -> if b then halts tm c0 else ~ halts tm c0.
   p, K, N are only hints: block size, cell-by-cell steps allowed per window, number of window steps (chain operations). *)
From Coq Require Import List Lia PArith FMapPositive Bool. Import ListNotations.
From BusyCoq Require Import Individual72.
Module PM := PositiveMap.

(** * Blocks and tapes *)
(* a block is a positive: its binary digits, the cell nearest to the head first *)
Fixpoint bits (w:positive) : list Sym :=
  match w with xH => [] | xO w => S0 :: bits w | xI w => S1 :: bits w end.
Fixpoint ofbits (l:list Sym) : positive :=
  match l with [] => xH | S0 :: l => xO (ofbits l) | S1 :: l => xI (ofbits l) end.
Lemma bits_ofbits l : bits (ofbits l) = l.
Proof. induction l as [|a l IH]; [reflexivity|]. destruct a; cbn; rewrite IH; reflexivity. Qed.

Notation run := (positive * positive)%type.   (* block, multiplicity *)
Fixpoint flat (l:list run) : Stream Sym :=
  match l with [] => const s0 | (w,n) :: t => bits w ^^ Pos.to_nat n *> flat t end.

(* directed configuration: w = cells just behind the head, F = tape ahead, B = tape behind w *)
Definition conf (q:Q) (d:dir) (w:list Sym) (F B:Stream Sym) : Q * tape :=
  match d with R => (B <* w) {{q}}> F | L => F <{{q}} (w *> B) end.
Definition opp (d:dir) : dir := match d with L => R | R => L end.

(** * One window *)
Import BoundedConfig.
(* x : bounded configuration in a window entered in direction d; F/B = tape beyond the far/near end *)
Definition wcf (d:dir) (x:T) (F B:Stream Sym) : Q * tape :=
  if dir_eqb (sgn x) d then conf (s x) (sgn x) (l x) (r x *> F) B
  else conf (s x) (sgn x) (l x) (r x *> B) F.

Section Machine.
Variable tm : TM.

Lemma wcf_step d x x' F B : step tm x = Some x' -> wcf d x F B -[ tm ]-> wcf d x' F B.
Proof.
  intros H. pose proof (step_spec tm x) as Hs. rewrite H in Hs.
  destruct x as [l1 r1 s1 g1], x' as [l2 r2 s2 g2]. unfold wcf; cbn [sgn s l r].
  destruct d; [specialize (Hs F B)|specialize (Hs B F)]; destruct g1, g2; exact Hs.
Qed.

Lemma wcf_halted d x F B : r x <> [] -> step tm x = None -> halted tm (wcf d x F B).
Proof.
  destruct x as [l1 [|m r1] s1 g1]; cbn; [congruence|]. intros _ H.
  destruct (tm (s1, m)) as [[[m2 g2] s2]|] eqn:E; [destruct (dir_eqb g1 g2); discriminate|].
  unfold wcf, halted; cbn [sgn s l r]. destruct g1, d; cbn; exact E.
Qed.

Inductive wres := WExit (x:T) | WHalt | WOut (x:T).
Fixpoint wrun (n:nat) (x:T) : wres :=
  match r x with
  | [] => WExit x
  | _ :: _ =>
    match step tm x with
    | None => WHalt
    | Some x' => match n with O => WOut x | S n => wrun n x' end
    end
  end.

Definition HaltsFrom (c:Q * tape) := exists ch, c -[ tm ]->* ch /\ halted tm ch.

Lemma wrun_spec d F B n : forall x,
  match wrun n x with
  | WExit x' => r x' = [] /\ wcf d x F B -[ tm ]->* wcf d x' F B
  | WHalt => HaltsFrom (wcf d x F B)
  | WOut x' => wcf d x F B -[ tm ]->* wcf d x' F B
  end.
Proof.
  induction n as [|n IH]; intros x; cbn [wrun]; destruct (r x) as [|m r0] eqn:Er;
    try (split; [exact Er|apply evstep_refl]);
    destruct (step tm x) as [x1|] eqn:E;
    try (exists (wcf d x F B); split; [apply evstep_refl|apply wcf_halted; [congruence|exact E]]).
  - apply evstep_refl.
  - specialize (IH x1). pose proof (wcf_step d x x1 F B E) as H1. destruct (wrun n x1) as [x2| |x2].
    + destruct IH as [H2 H3]. split; [exact H2|]. eapply evstep_step; eassumption.
    + destruct IH as [ch [H2 H3]]. exists ch. split; [|exact H3]. eapply evstep_step; eassumption.
    + eapply evstep_step; eassumption.
Qed.

Fixpoint syms_eqb (a b:list Sym) : bool :=
  match a, b with
  | [], [] => true
  | S0 :: a, S0 :: b | S1 :: a, S1 :: b => syms_eqb a b
  | _, _ => false
  end.
Lemma syms_eqb_eq a : forall b, syms_eqb a b = true -> a = b.
Proof.
  induction a as [|x a IH]; intros [|y b] H; try (destruct x); try (destruct y); cbn in H; try discriminate; f_equal; auto.
Qed.
Definition T_eqb (x y:T) : bool :=
  (q_eqb (s x) (s y) && dir_eqb (sgn x) (sgn y) && syms_eqb (l x) (l y) && syms_eqb (r x) (r y))%bool.
Lemma dir_eqb_eq a b : dir_eqb a b = true -> a = b.
Proof. destruct a, b; cbn; congruence. Qed.
Lemma q_eqb_eq a b : q_eqb a b = true -> a = b.
Proof. destruct a, b; cbn; congruence. Qed.
Lemma T_eqb_eq x y : T_eqb x y = true -> x = y.
Proof.
  destruct x, y; unfold T_eqb; cbn [s sgn l r]. intros H.
  apply andb_true_iff in H as [H H4]. apply andb_true_iff in H as [H H3]. apply andb_true_iff in H as [H1 H2].
  apply q_eqb_eq in H1. apply dir_eqb_eq in H2. apply syms_eqb_eq in H3. apply syms_eqb_eq in H4. congruence.
Qed.

(* does x return to x0 within n+1 steps inside the window? *)
Fixpoint wcyc (n:nat) (x0 x:T) : bool :=
  match step tm x with
  | None => false
  | Some x' => if T_eqb x' x0 then true else match n with O => false | S n => wcyc n x0 x' end
  end.
Lemma wcyc_spec d F B x0 n : forall x, wcyc n x0 x = true -> wcf d x F B -[ tm ]->+ wcf d x0 F B.
Proof.
  induction n as [|n IH]; intros x H; cbn [wcyc] in H; destruct (step tm x) as [x'|] eqn:E; try discriminate;
    pose proof (wcf_step d x x' F B E) as H1; destruct (T_eqb x' x0) eqn:Eq; try discriminate;
    try (apply T_eqb_eq in Eq; subst x'; apply progress_base; exact H1).
  eapply progress_step; [exact H1|apply IH, H].
Qed.

Inductive ent :=
| EFar (q:Q) (out bk:positive)    (* leaves at the far end: out is left behind, bk is carried *)
| EBack (q:Q) (out bk:positive)   (* leaves at the near end *)
| EHalt | ECyc | EFail.

Definition mkent (p K:nat) (q:Q) (d:dir) (bk fr:positive) : ent :=
  match step tm (Build_T (bits bk) (bits fr) q d) with
  | None => match fr with xH => EFail | _ => EHalt end
  | Some x1 =>
    match wrun K x1 with
    | WExit x =>
      let bk' := ofbits (firstn p (l x)) in let out := ofbits (skipn p (l x)) in
      if dir_eqb (sgn x) d then EFar (s x) out bk' else EBack (s x) out bk'
    | WHalt => EHalt
    | WOut x => if wcyc K x x then ECyc else EFail
    end
  end.

Definition entok (q:Q) (d:dir) (bk fr:positive) (e:ent) : Prop :=
  forall F B, let c := conf q d (bits bk) (bits fr *> F) B in
  match e with
  | EFar q' out bk' => c -[ tm ]->+ conf q' d (bits bk') F (bits out *> B)
  | EBack q' out bk' => c -[ tm ]->+ conf q' (opp d) (bits bk') B (bits out *> F)
  | EHalt => HaltsFrom c
  | ECyc => ~ halts tm c
  | EFail => True
  end.

Lemma conf_app q d a b F B : conf q d (a ++ b) F B = conf q d a F (b *> B).
Proof. unfold conf. destruct d; rewrite Str_app_assoc; reflexivity. Qed.

Lemma cycle_nonhalt c c' : c -[ tm ]->* c' -> c' -[ tm ]->+ c' -> ~ halts tm c.
Proof.
  intros H1 H2. eapply multistep_nonhalt; [exact H1|].
  apply (progress_nonhalt tm (fun c => c = c')); [|reflexivity].
  intros c1 ->. exists c'. split; [reflexivity|exact H2].
Qed.

Lemma mkent_spec p K q d bk fr : entok q d bk fr (mkent p K q d bk fr).
Proof.
  unfold entok, mkent. intros F B. set (x := Build_T (bits bk) (bits fr) q d).
  assert (Hx : conf q d (bits bk) (bits fr *> F) B = wcf d x F B) by (unfold wcf, x; cbn; destruct d; reflexivity).
  cbv zeta. rewrite Hx.
  destruct (step tm x) as [x1|] eqn:E.
  - pose proof (wcf_step d x x1 F B E) as H1. pose proof (wrun_spec d F B K x1) as H2.
    destruct (wrun K x1) as [x2| |x2].
    + destruct H2 as [H2 H3].
      assert (H4 : wcf d x F B -[ tm ]->+ wcf d x2 F B) by (eapply progress_intro; eassumption).
      unfold wcf at 2 in H4. rewrite H2 in H4. cbn [Str_app] in H4.
      rewrite <- (firstn_skipn p (l x2)) in H4.
      destruct (dir_eqb (sgn x2) d) eqn:Ed; rewrite conf_app in H4; rewrite !bits_ofbits.
      * apply dir_eqb_eq in Ed. rewrite Ed in H4. exact H4.
      * replace (opp d) with (sgn x2) by (destruct (sgn x2), d; cbn in *; congruence). exact H4.
    + destruct H2 as [ch [H2 H3]]. exists ch. split; [|exact H3]. eapply evstep_step; eassumption.
    + destruct (wcyc K x2 x2) eqn:Ec; [|exact I].
      apply cycle_nonhalt with (c' := wcf d x2 F B); [eapply evstep_step; eassumption|].
      eapply wcyc_spec; exact Ec.
  - destruct fr; try exact I; (exists (wcf d x F B); split; [apply evstep_refl|apply wcf_halted; [discriminate|exact E]]).
Qed.

(** * Memo table *)
Definition memo := PM.t (PM.t (PM.t ent)).
Definition qd (q:Q) (d:dir) : positive :=
  match d, q with
  | L, A => 1 | L, B => 2 | L, C => 3 | L, D => 4 | L, E => 5 | L, F => 6 | L, G => 7
  | R, A => 8 | R, B => 9 | R, C => 10 | R, D => 11 | R, E => 12 | R, F => 13 | R, G => 14
  end%positive.
Lemma qd_inj q d q' d' : qd q d = qd q' d' -> q = q' /\ d = d'.
Proof. destruct d, d', q, q'; cbn; intros H; try discriminate H; split; reflexivity. Qed.

Definition sub {A} (k:positive) (m:PM.t (PM.t A)) : PM.t A :=
  match PM.find k m with Some m => m | None => PM.empty A end.
Definition mget (m:memo) (k a b:positive) : option ent := PM.find b (sub a (sub k m)).
Definition mset (m:memo) (k a b:positive) (e:ent) : memo :=
  let m1 := sub k m in let m2 := sub a m1 in PM.add k (PM.add a (PM.add b e m2) m1) m.

Lemma sub_add {A} k k' (x:PM.t A) m : sub k' (PM.add k x m) = if Pos.eqb k k' then x else sub k' m.
Proof.
  unfold sub. destruct (Pos.eqb_spec k k') as [->|H]; [rewrite PM.gss; reflexivity|].
  rewrite PM.gso by congruence. reflexivity.
Qed.
Lemma mget_mset_inv m k a b e k' a' b' e' : mget (mset m k a b e) k' a' b' = Some e' ->
  (k' = k /\ a' = a /\ b' = b /\ e' = e) \/ mget m k' a' b' = Some e'.
Proof.
  unfold mget, mset. cbv zeta. rewrite sub_add. destruct (Pos.eqb_spec k k') as [<-|]; [|auto].
  rewrite sub_add. destruct (Pos.eqb_spec a a') as [<-|]; [|auto].
  destruct (Pos.eq_dec b' b) as [->|Hb]; [rewrite PM.gss; intros H; injection H as <-; auto|].
  rewrite PM.gso by exact Hb. auto.
Qed.

Definition MOK (m:memo) := forall q d a b e, mget m (qd q d) a b = Some e -> entok q d a b e.
Lemma MOK_empty : MOK (PM.empty _).
Proof. intros q d a b e H. unfold mget, sub in H. rewrite !PM.gempty in H. discriminate. Qed.
Lemma MOK_set m q d a b e : MOK m -> entok q d a b e -> MOK (mset m (qd q d) a b e).
Proof.
  intros Hm He q' d' a' b' e' H. apply mget_mset_inv in H as [[H1 [-> [-> ->]]]|H]; [|exact (Hm _ _ _ _ _ H)].
  apply qd_inj in H1 as [-> ->]. exact He.
Qed.

(** * Run-length tape *)
Variable p K : nat.
Definition blank : positive := ofbits (repeat S0 p).   (* the block of p blank cells *)

Lemma zeros_const n : repeat S0 n *> const s0 = const s0.
Proof. induction n as [|n IH]; cbn; [reflexivity|]. rewrite IH. symmetry. apply const_unfold. Qed.
Lemma blank_const : bits blank *> const s0 = const s0.
Proof. unfold blank. rewrite bits_ofbits. apply zeros_const. Qed.
Lemma blank_pow n : bits blank ^^ n *> const s0 = const s0.
Proof. induction n as [|n IH]; cbn; [reflexivity|]. rewrite Str_app_assoc, IH. apply blank_const. Qed.

Definition push (z w n:positive) (v:list run) : list run :=
  match v with
  | [] => if Pos.eqb w z then [] else [(w,n)]
  | (w',n') :: t => if Pos.eqb w w' then (w',Pos.add n n') :: t else (w,n) :: v
  end.
Lemma push_spec w n v : flat (push blank w n v) = bits w ^^ Pos.to_nat n *> flat v.
Proof.
  unfold push. destruct v as [|[w' n'] t].
  - destruct (Pos.eqb_spec w blank) as [->|]; [cbn [flat]; rewrite blank_pow|]; reflexivity.
  - destruct (Pos.eqb_spec w w') as [->|]; [|reflexivity].
    cbn [flat]. rewrite Pos2Nat.inj_add, lpow_add, Str_app_assoc. reflexivity.
Qed.

Record st := mkst { sq : Q; sd : dir; sb : positive; sF : list run; sB : list run; sM : memo }.
Inductive res := Go (x:st) | Done (b:bool) | Fail.

Definition sconf (x:st) := conf (sq x) (sd x) (bits (sb x)) (flat (sF x)) (flat (sB x)).

(* front block and what is left of the tape ahead after it is entered *)
Definition front (z:positive) (F:list run) : positive * list run :=
  match F with
  | [] => (z, [])
  | (w,n) :: t => (w, match n with xH => t | _ => (w, Pos.pred n) :: t end)
  end.
Lemma pow1 (w:list Sym) S : w ^^ Pos.to_nat 1 *> S = w *> S.
Proof. change (Pos.to_nat 1) with 1%nat. cbn [lpow]. rewrite app_nil_r. reflexivity. Qed.

Lemma front_spec F : flat F = bits (fst (front blank F)) *> flat (snd (front blank F)).
Proof.
  destruct F as [|[w n] t]; cbn [front fst snd]; [cbn [flat]; symmetry; apply blank_const|].
  destruct (Pos.eq_dec n 1) as [->|Hn]; [cbn [flat]; apply pow1|].
  assert (E : flat ((w,n) :: t) = bits w *> flat ((w,Pos.pred n) :: t)).
  { cbn [flat]. replace (Pos.to_nat n) with (S (Pos.to_nat (Pos.pred n))) by lia.
    cbn [lpow]. apply Str_app_assoc. }
  destruct n; [exact E|exact E|congruence].
Qed.

Definition apply_ent (z:positive) (x:st) (m:memo) (F':list run) (e:ent) : res :=
  match e with
  | EFar q' out bk' =>
    if (q_eqb q' (sq x) && Pos.eqb bk' (sb x))%bool then
      match sF x with
      | [] => Done false
      | (w,n) :: t => Go (mkst q' (sd x) bk' t (push z out n (sB x)) m)
      end
    else Go (mkst q' (sd x) bk' F' (push z out 1 (sB x)) m)
  | EBack q' out bk' => Go (mkst q' (opp (sd x)) bk' (sB x) (push z out 1 F') m)
  | EHalt => Done true
  | ECyc => Done false
  | EFail => Fail
  end.

Definition sstep (z:positive) (x:st) : res :=
  let (fr,F') := front z (sF x) in
  let k := qd (sq x) (sd x) in
  match mget (sM x) k (sb x) fr with
  | Some e => apply_ent z x (sM x) F' e
  | None => let e := mkent p K (sq x) (sd x) (sb x) fr in apply_ent z x (mset (sM x) k (sb x) fr e) F' e
  end.

Definition Inv (x:st) := c0 -[ tm ]->* sconf x /\ MOK (sM x).
Definition ResOK (r:res) :=
  match r with Go x => Inv x | Done b => if b then halts tm c0 else ~ halts tm c0 | Fail => True end.

Lemma chain q d w w1 out : (forall F B, conf q d w (w1 *> F) B -[ tm ]->+ conf q d w F (out *> B)) ->
  forall n F B, conf q d w (w1 ^^ n *> F) B -[ tm ]->* conf q d w F (out ^^ n *> B).
Proof.
  intros H n. induction n as [|n IH]; intros F B; [apply evstep_refl|].
  cbn [lpow]. rewrite Str_app_assoc. eapply evstep_trans; [apply progress_evstep, H|].
  eapply evstep_trans; [apply IH|]. rewrite <- !Str_app_assoc.
  replace (out ^^ n ++ out) with (out ++ out ^^ n); [apply evstep_refl|]. symmetry; apply (lpow_shift out n).
Qed.

Lemma evstep_halts c : c0 -[ tm ]->* c -> HaltsFrom c -> halts tm c0.
Proof.
  intros H1 [ch [H2 H3]]. pose proof (evstep_trans _ _ _ _ H1 H2) as H. apply with_counter in H as [n Hn].
  exists n, ch. split; assumption.
Qed.
Lemma evstep_nonhalts c : c0 -[ tm ]->* c -> ~ halts tm c -> ~ halts tm c0.
Proof. intros H1 H2. eapply multistep_nonhalt; eassumption. Qed.


Lemma apply_ent_spec x m e : c0 -[ tm ]->* sconf x -> MOK m ->
  entok (sq x) (sd x) (sb x) (fst (front blank (sF x))) e ->
  ResOK (apply_ent blank x m (snd (front blank (sF x))) e).
Proof.
  intros Hx Hm He. pose proof (He (flat (snd (front blank (sF x)))) (flat (sB x))) as H1. cbv zeta in H1.
  rewrite <- front_spec in H1. fold (sconf x) in H1.
  destruct e as [q' out bk'|q' out bk'| | |]; cbn [apply_ent].
  - destruct (q_eqb q' (sq x) && Pos.eqb bk' (sb x))%bool eqn:Eq.
    + apply andb_true_iff in Eq as [E1 E2]. apply q_eqb_eq in E1. apply Pos.eqb_eq in E2. subst q' bk'.
      destruct (sF x) as [|[w n] t] eqn:EF.
      * cbn [ResOK]. eapply evstep_nonhalts; [exact Hx|]. unfold sconf. rewrite EF.
        apply (progress_nonhalt tm (fun c => exists B, c = conf (sq x) (sd x) (bits (sb x)) (const s0) B));
          [|eexists; reflexivity].
        intros c [B ->]. eexists. split; [eexists; reflexivity|].
        pose proof (He (const s0) B) as H. cbn [front fst] in H. cbv zeta in H. rewrite blank_const in H. exact H.
      * cbn [ResOK]. split; [|exact Hm]. unfold sconf; cbn [sq sd sb sF sB sM]. rewrite push_spec.
        eapply evstep_trans; [exact Hx|]. unfold sconf. rewrite EF. cbn [flat].
        apply chain. intros F B. exact (He F B).
    + cbn [ResOK]. split; [|exact Hm]. unfold sconf at 1; cbn [sq sd sb sF sB sM]. rewrite push_spec, pow1.
      eapply evstep_trans; [exact Hx|]. apply progress_evstep, H1.
  - cbn [ResOK]. split; [|exact Hm]. unfold sconf at 1; cbn [sq sd sb sF sB sM]. rewrite push_spec, pow1.
    eapply evstep_trans; [exact Hx|]. apply progress_evstep, H1.
  - cbn [ResOK]. eapply evstep_halts; eassumption.
  - cbn [ResOK]. eapply evstep_nonhalts; eassumption.
  - exact I.
Qed.

Lemma sstep_spec x : Inv x -> ResOK (sstep blank x).
Proof.
  intros [Hx Hm]. unfold sstep.
  pose proof (fun m e => apply_ent_spec x m e Hx) as H.
  destruct (front blank (sF x)) as [fr F']. cbn [fst snd] in H.
  destruct (mget _ _ _ _) as [e|] eqn:E; cbv zeta.
  - apply H; [exact Hm|]. apply Hm, E.
  - apply H; [|apply mkent_spec]. apply MOK_set; [exact Hm|apply mkent_spec].
Qed.

(** * Main loop *)
Fixpoint iter (z n:positive) (x:st) : res :=
  match n with
  | xH => sstep z x
  | xO n => match iter z n x with Go x => iter z n x | r => r end
  | xI n => match sstep z x with Go x => match iter z n x with Go x => iter z n x | r => r end | r => r end
  end.
Lemma iter_spec n : forall x, Inv x -> ResOK (iter blank n x).
Proof.
  induction n as [n IH|n IH|]; intros x Hx; cbn [iter]; [| |apply sstep_spec, Hx].
  - pose proof (sstep_spec x Hx) as H1. destruct (sstep blank x) as [x1| |]; [|exact H1|exact H1].
    pose proof (IH x1 H1) as H2. destruct (iter blank n x1); [apply IH, H2|exact H2|exact H2].
  - pose proof (IH x Hx) as H2. destruct (iter blank n x); [apply IH, H2|exact H2|exact H2].
Qed.

Definition start : st := mkst A R blank [] [] (PM.empty _).
Lemma start_Inv : Inv start.
Proof.
  split; [|apply MOK_empty]. unfold sconf, start; cbn [sq sd sb sF sB flat conf]. rewrite blank_const. apply evstep_refl.
Qed.
End Machine.

Definition accel (tm:TM) (p K:nat) (N:positive) : option bool :=
  match iter tm p K (blank p) N (start p) with Done b => Some b | _ => None end.

Theorem accel_spec tm p K N b : accel tm p K N = Some b -> if b then halts tm c0 else ~ halts tm c0.
Proof.
  unfold accel. intros H. pose proof (iter_spec tm p K N (start p) (start_Inv tm p)) as Hs.
  destruct (iter _ _ _ _ _ _) as [x|b'|]; try discriminate. injection H as ->. exact Hs.
Qed.
Corollary accel_halts tm p K N : accel tm p K N = Some true -> halts tm c0.
Proof. apply (accel_spec tm p K N true). Qed.
Corollary accel_nonhalts tm p K N : accel tm p K N = Some false -> ~ halts tm c0.
Proof. apply (accel_spec tm p K N false). Qed.
