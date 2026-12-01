(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/TM.v and TC.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). Chunked macro-step simulator, see coq/framework/README.md. *)
(* BP.v -- chunked ("bit-packed") tape simulator with macro steps, proven against busycoq's TM.v
   semantics, and a TC / cycler certificate check on top that reuses busycoq TC.v's proven
   TC_state.upds / TC_state.check_TC / BoundedConfig.find_cycle.

   Tape model: the tape is cut into chunks of Kn cells; a chunk is a constructor of the finite
   inductive type [ch] (Chunk.v, 2^Kn constant constructors), so a table lookup is one VM switch.
   A macro step runs the machine inside the current chunk until the head leaves it
   (busycoq BoundedConfig.step on the chunk's cells); the results for all (state, entry side,
   chunk) are tabulated once per machine ([build_tabs]).

   Soundness does not depend on any counter: the int counters (steps, head chunk, visited
   min/max) only decide WHEN to stop, so that the configuration handed to busycoq's checker is
   the same one that busycoq's own TC_state.upds would reach after T iterations. *)
From Coq Require Import List Lia. Import ListNotations.
Require Import NArith ZArith.
Require Uint63.
From Coq Require Import PrimInt63.
From BusyCoq Require Import Individual72.
From BusyCoq Require Import TC72.
From BusyCoq Require Import HashTable Eqb.
From BusyCoq Require Import Chunk.
Set Default Goal Selector "!".

Local Notation "a +! b" := (PrimInt63.add a b) (at level 50, left associativity).
Local Notation isub := PrimInt63.sub.
Local Notation "a *! b" := (PrimInt63.mul a b) (at level 40, left associativity).
Local Notation "a <! b" := (PrimInt63.ltb a b) (at level 70).
Local Notation int := PrimInt63.int.

Definition KI : int := Eval compute in Uint63.of_Z (Z.of_nat Kn)%Z.

(** ** Local (in-chunk) configurations *)

(* head on the leftmost cell, last move R (d = R) / on the rightmost cell, last move L (d = L) *)
Definition bcl (q:Q) (d:dir) (c:ch) : BoundedConfig.T :=
  match d with
  | R => BoundedConfig.Build_T [] (dec c) q R
  | L => BoundedConfig.Build_T [] (rev (dec c)) q L
  end.

(* after leaving the chunk on side d, holding chunk contents c *)
Definition exitc (q:Q) (d:dir) (c:ch) : BoundedConfig.T :=
  match d with
  | R => BoundedConfig.Build_T (rev (dec c)) [] q R
  | L => BoundedConfig.Build_T (dec c) [] q L
  end.

(* run inside the chunk until the head leaves it; st/pos/lo/hi are bookkeeping only *)
Fixpoint lrun (tm:TM) (x:BoundedConfig.T) (n:nat) (st pos lo hi:int) {struct n}
  : option (BoundedConfig.T * int * int * int) :=
  match BoundedConfig.r x with
  | [] => Some (x, st, lo, hi)
  | _ :: _ =>
    match n with
    | O => None
    | S n' =>
      match BoundedConfig.step tm x with
      | None => None
      | Some (x', _) =>
        let pos' := match BoundedConfig.sgn x' with R => pos +! 1%uint63 | L => isub pos 1%uint63 end in
        match BoundedConfig.r x' with
        | [] => lrun tm x' n' (st +! 1%uint63) pos' lo hi
        | _ :: _ =>
          lrun tm x' n' (st +! 1%uint63) pos' (if pos' <! lo then pos' else lo) (if hi <! pos' then pos' else hi)
        end
      end
    end
  end.

Lemma lrun_spec tm x n st pos lo hi x' st' lo' hi':
  lrun tm x n st pos lo hi = Some (x', st', lo', hi') ->
  BoundedConfig.r x' = [] /\
  forall l r, BoundedConfig.to_config x l r -[ tm ]->* BoundedConfig.to_config x' l r.
Proof.
  revert x st pos lo hi.
  induction n as [|n IH]; intros x st pos lo hi H; cbn in H.
  - destruct (BoundedConfig.r x) eqn:Er; [|discriminate].
    inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
  - destruct (BoundedConfig.r x) eqn:Er.
    + inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
    + pose proof (BoundedConfig_step_spec tm x) as Hs.
      destruct (BoundedConfig.step tm x) as [[x1 h]|]; [|discriminate].
      assert (Hs' : forall l r, BoundedConfig.to_config x l r -[ tm ]-> BoundedConfig.to_config x1 l r)
        by exact Hs.
      clear Hs.
      destruct (BoundedConfig.r x1).
      * apply IH in H. destruct H as [H1 H2]. split; [exact H1|].
        intros la ra. eapply evstep_step; [apply Hs'|apply H2].
      * apply IH in H. destruct H as [H1 H2]. split; [exact H1|].
        intros la ra. eapply evstep_step; [apply Hs'|apply H2].
Qed.

(* the same as lrun, but after [snap] steps it records the configuration X and returns None
   (unknown) as soon as X repeats: then the machine loops inside the chunk forever.
   Only None is affected, so lrunL_spec is the same as lrun_spec. *)
Fixpoint lrunL (tm:TM) (x:BoundedConfig.T) (n snap:nat) (X:BoundedConfig.T) (st pos lo hi:int) {struct n}
  : option (BoundedConfig.T * int * int * int) :=
  match BoundedConfig.r x with
  | [] => Some (x, st, lo, hi)
  | _ :: _ =>
    match n with
    | O => None
    | S n' =>
      match BoundedConfig.step tm x with
      | None => None
      | Some (x', _) =>
        let pos' := match BoundedConfig.sgn x' with R => pos +! 1%uint63 | L => isub pos 1%uint63 end in
        let lo' := match BoundedConfig.r x' with [] => lo | _ => if pos' <! lo then pos' else lo end in
        let hi' := match BoundedConfig.r x' with [] => hi | _ => if hi <! pos' then pos' else hi end in
        match snap with
        | O => if BoundedConfig.T_eqb x' X then None else lrunL tm x' n' O X (st +! 1%uint63) pos' lo' hi'
        | S O => lrunL tm x' n' O x' (st +! 1%uint63) pos' lo' hi'
        | S sn => lrunL tm x' n' sn X (st +! 1%uint63) pos' lo' hi'
        end
      end
    end
  end.

Lemma lrunL_spec tm x n snap X st pos lo hi x' st' lo' hi':
  lrunL tm x n snap X st pos lo hi = Some (x', st', lo', hi') ->
  BoundedConfig.r x' = [] /\
  forall l r, BoundedConfig.to_config x l r -[ tm ]->* BoundedConfig.to_config x' l r.
Proof.
  revert x snap X st pos lo hi.
  induction n as [|n IH]; intros x snap X st pos lo hi H; cbn in H.
  - destruct (BoundedConfig.r x) eqn:Er; [|discriminate].
    inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
  - destruct (BoundedConfig.r x) eqn:Er.
    + inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
    + pose proof (BoundedConfig_step_spec tm x) as Hs.
      destruct (BoundedConfig.step tm x) as [[x1 h]|]; [|discriminate].
      assert (Hs' : forall l r, BoundedConfig.to_config x l r -[ tm ]-> BoundedConfig.to_config x1 l r)
        by exact Hs.
      clear Hs.
      assert (K : forall snap0 X0 st0 pos0 lo0 hi0, lrunL tm x1 n snap0 X0 st0 pos0 lo0 hi0 = Some (x', st', lo', hi') ->
                BoundedConfig.r x' = [] /\
                forall l r, BoundedConfig.to_config x l r -[ tm ]->* BoundedConfig.to_config x' l r).
      { intros snap0 X0 st0 pos0 lo0 hi0 H0. apply IH in H0. destruct H0 as [H1 H2]. split; [exact H1|].
        intros la ra. eapply evstep_step; [apply Hs'|apply H2]. }
      destruct snap as [|[|sn]].
      * destruct (BoundedConfig.T_eqb x1 X); [discriminate|]. exact (K _ _ _ _ _ _ H).
      * exact (K _ _ _ _ _ _ H).
      * exact (K _ _ _ _ _ _ H).
Qed.

Fixpoint sym_list_eqb (a b:list Sym) : bool :=
  match a, b with
  | [], [] => true
  | x::a', y::b' => if sym_eqb x y then sym_list_eqb a' b' else false
  | _, _ => false
  end.

Lemma sym_list_eqb_spec a b : sym_list_eqb a b = true -> a = b.
Proof.
  revert b; induction a as [|x a IH]; intros [|y b]; cbn; try discriminate; auto.
  destruct (sym_eqb_spec x y); [|discriminate].
  intros H; subst; f_equal; auto.
Qed.

Inductive ent : Set :=
| Ent (q:Q) (c:ch) (d:dir) (st lo hi:int)
| ENone.

(* after FUEL1 steps inside a chunk, lrunL starts looking for an exact repetition (a loop) *)
Definition FUEL1 : nat := 256.

Definition mkent (tm:TM) (fuel:nat) (q:Q) (d:dir) (c:ch) : ent :=
  let p0 := match d with R => 0%uint63 | L => isub KI 1%uint63 end in
  match lrunL tm (bcl q d c) fuel FUEL1 (bcl q d c) 0%uint63 p0 p0 p0 with
  | Some (x', st, lo, hi) =>
    let ys := BoundedConfig.l x' in
    let cl := match BoundedConfig.sgn x' with R => rev ys | L => ys end in
    let c' := enc cl in
    if sym_list_eqb (dec c') cl then Ent (BoundedConfig.s x') c' (BoundedConfig.sgn x') st lo hi
    else ENone
  | None => ENone
  end.

Lemma mkent_spec tm fuel q d c q' c' d' st lo hi:
  mkent tm fuel q d c = Ent q' c' d' st lo hi ->
  forall l r, BoundedConfig.to_config (bcl q d c) l r -[ tm ]->* BoundedConfig.to_config (exitc q' d' c') l r.
Proof.
  unfold mkent. intros H.
  destruct (lrunL tm (bcl q d c) fuel FUEL1 (bcl q d c) 0 _ _ _) as [[[[x' st0] lo0] hi0]|] eqn:E; [|discriminate].
  apply lrunL_spec in E. destruct E as [E1 E2].
  destruct x' as [l0 r0 s1 sg]; cbn in *. subst r0.
  match type of H with (if ?b then _ else _) = _ => destruct b eqn:Eb end; [|discriminate].
  inversion H; subst; clear H.
  apply sym_list_eqb_spec in Eb.
  intros l r. specialize (E2 l r).
  destruct d'; cbn [exitc].
  - rewrite Eb. exact E2.
  - rewrite Eb, rev_involutive. exact E2.
Qed.

(** ** Tables *)

Set Primitive Projections.
Record tabs : Type := mkTabs {
  tAR : tab ent; tAL : tab ent; tBR : tab ent; tBL : tab ent; tCR : tab ent; tCL : tab ent;
  tDR : tab ent; tDL : tab ent; tER : tab ent; tEL : tab ent; tFR : tab ent; tFL : tab ent;
  tGR : tab ent; tGL : tab ent }.
Unset Primitive Projections.

Definition tget (t:tabs) (q:Q) (d:dir) (c:ch) : ent :=
  lookup (match q, d with
          | A, R => tAR t | A, L => tAL t | B, R => tBR t | B, L => tBL t | C, R => tCR t | C, L => tCL t
          | D, R => tDR t | D, L => tDL t | E, R => tER t | E, L => tEL t | F, R => tFR t | F, L => tFL t
          | G, R => tGR t | G, L => tGL t end) c.

Definition FUEL : nat := 7 * Kn * Nat.pow 2 Kn + 1.

Definition build_tabs (tm:TM) : tabs :=
  let f := FUEL in
  let g q d := build (mkent tm f q d) in
  mkTabs (g A R) (g A L) (g B R) (g B L) (g C R) (g C L) (g D R) (g D L) (g E R) (g E L)
         (g F R) (g F L) (g G R) (g G L).

Lemma tget_build tm q d c : tget (build_tabs tm) q d c = mkent tm FUEL q d c.
Proof.
  destruct q, d; apply lookup_build.
Qed.

(** ** Abstraction of a chunked configuration *)

Definition flatL (Ls:list ch) : list Sym := flat_map (fun c => rev (dec c)) Ls.
Definition flatR (Rs:list ch) : list Sym := flat_map dec Rs.

Definition absc (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) : Q * tape :=
  BoundedConfig.to_config (bcl q d c) (flatL Ls *> const s0) (flatR Rs *> const s0).

Lemma const_zero_chunk : @Str_app Sym (dec czero) (const s0) = const s0.
Proof. rewrite dec_czero. apply repeat_s0_const_s0. Qed.

Lemma const_zero_chunk_rev : @Str_app Sym (rev (dec czero)) (const s0) = const s0.
Proof. change (rev (dec czero)) with (dec czero). apply const_zero_chunk. Qed.

Lemma exit_R q c c2 Ls Rs' :
  BoundedConfig.to_config (exitc q R c) (flatL Ls *> const s0) (flatR (c2::Rs') *> const s0)
  = absc q R c2 (c::Ls) Rs'.
Proof.
  unfold absc, flatL, flatR. cbn [exitc bcl BoundedConfig.to_config flat_map].
  rewrite !Str_app_assoc. reflexivity.
Qed.

Lemma exit_R0 q c Ls :
  BoundedConfig.to_config (exitc q R c) (flatL Ls *> const s0) (flatR [] *> const s0)
  = absc q R czero (c::Ls) [].
Proof.
  unfold absc, flatL, flatR. cbn [exitc bcl BoundedConfig.to_config flat_map Str_app].
  rewrite !Str_app_assoc, const_zero_chunk. reflexivity.
Qed.

Lemma exit_L q c c2 Ls' Rs :
  BoundedConfig.to_config (exitc q L c) (flatL (c2::Ls') *> const s0) (flatR Rs *> const s0)
  = absc q L c2 Ls' (c::Rs).
Proof.
  unfold absc, flatL, flatR. cbn [exitc bcl BoundedConfig.to_config flat_map].
  rewrite !Str_app_assoc. reflexivity.
Qed.

Lemma exit_L0 q c Rs :
  BoundedConfig.to_config (exitc q L c) (flatL [] *> const s0) (flatR Rs *> const s0)
  = absc q L czero [] (c::Rs).
Proof.
  unfold absc, flatL, flatR. cbn [exitc bcl BoundedConfig.to_config flat_map Str_app].
  rewrite !Str_app_assoc, const_zero_chunk_rev. reflexivity.
Qed.

Lemma absc_c0 : absc A R czero [] [] = c0.
Proof.
  unfold absc, flatL, flatR. cbn [bcl BoundedConfig.to_config flat_map Str_app].
  rewrite const_zero_chunk. reflexivity.
Qed.

(** ** The macro-step loop *)

Record MS : Type := mkMS {
  mq : Q; md : dir; mc : ch; mL : list ch; mR : list ch;
  mns : int;  (* real TM steps so far *)
  mhc : int;  (* index of the head chunk (offset 2^40) *)
  mmn : int; mmx : int  (* visited cells [mmn, mmx] (absolute; empty if mmx < mmn) *)
}.

Definition absMS (x:MS) : Q * tape := absc (mq x) (md x) (mc x) (mL x) (mR x).

Definition width (mn mx:int) : int := if mx <! mn then 0%uint63 else isub mx mn +! 1%uint63.

(* fuel: at most [fuel] macro steps; stops (inr) before a macro step that would take the
   busycoq iteration count  steps + visited cells  beyond lim, or on an unknown table entry. *)
Fixpoint mloop (tb:tabs) (lim:int) (fuel:nat) (q:Q) (d:dir) (c:ch) (Ls Rs:list ch)
  (ns hc mn mx:int) {struct fuel} : MS + MS :=
  match fuel with
  | O => inl (mkMS q d c Ls Rs ns hc mn mx)
  | S f =>
    match tget tb q d c with
    | ENone => inr (mkMS q d c Ls Rs ns hc mn mx)
    | Ent q' c' d' st lo hi =>
      let base := hc *! KI in
      let a := base +! lo in
      let b := base +! hi in
      let mn' := if a <! mn then a else mn in
      let mx' := if mx <! b then b else mx in
      let ns' := ns +! st in
      if lim <! ns' +! (isub mx' mn' +! 1%uint63) then inr (mkMS q d c Ls Rs ns hc mn mx)
      else
        match d' with
        | R =>
          match Rs with
          | [] => mloop tb lim f q' R czero (c'::Ls) [] ns' (hc +! 1%uint63) mn' mx'
          | c2::Rs' => mloop tb lim f q' R c2 (c'::Ls) Rs' ns' (hc +! 1%uint63) mn' mx'
          end
        | L =>
          match Ls with
          | [] => mloop tb lim f q' L czero [] (c'::Rs) ns' (isub hc 1%uint63) mn' mx'
          | c2::Ls' => mloop tb lim f q' L c2 Ls' (c'::Rs) ns' (isub hc 1%uint63) mn' mx'
          end
        end
    end
  end.

(* the same function with the table lookup inlined (no VM function calls in the loop) *)
Definition mloopI := Eval cbv beta delta [mloop tget lookup] in mloop.
Lemma mloopI_eq : mloopI = mloop.
Proof. reflexivity. Qed.

Definition mrun (tb:tabs) (lim:int) (K:nat) (x:MS) : MS + MS :=
  let (q,d,c,Ls,Rs,ns,hc,mn,mx) := x in mloopI tb lim K q d c Ls Rs ns hc mn mx.

Fixpoint piter (tb:tabs) (lim:int) (K:nat) (p:positive) (x:MS) : MS + MS :=
  match p with
  | xH => mrun tb lim K x
  | xO p' =>
    match piter tb lim K p' x with
    | inl y => piter tb lim K p' y
    | inr y => inr y
    end
  | xI p' =>
    match mrun tb lim K x with
    | inl y =>
      match piter tb lim K p' y with
      | inl z => piter tb lim K p' z
      | inr z => inr z
      end
    | inr y => inr y
    end
  end.

Definition sumv {A} (x:A+A) : A := match x with inl a => a | inr a => a end.

Section Loop.
Variable tm : TM.
Let tb := build_tabs tm.
Definition Inv (x:MS) := c0 -[ tm ]->* absMS x.

Lemma mloop_spec lim fuel q d c Ls Rs ns hc mn mx :
  c0 -[ tm ]->* absc q d c Ls Rs ->
  Inv (sumv (mloop tb lim fuel q d c Ls Rs ns hc mn mx)).
Proof.
  revert q d c Ls Rs ns hc mn mx.
  induction fuel as [|f IH]; intros q d c Ls Rs ns hc mn mx H; cbn [mloop].
  - exact H.
  - pose proof (tget_build tm q d c) as Eg. fold tb in Eg.
    destruct (tget tb q d c) as [q' c' d' st lo hi|] eqn:Et; [|exact H].
    pose proof (mkent_spec tm FUEL q d c q' c' d' st lo hi (eq_sym Eg)) as Hm.
    match goal with |- Inv (sumv (if ?b then _ else _)) => destruct b end; [exact H|].
    destruct d'.
    + destruct Ls as [|c2 Ls']; apply IH; eapply evstep_trans; try exact H.
      * rewrite <- exit_L0. unfold absc. apply Hm.
      * rewrite <- exit_L. unfold absc. apply Hm.
    + destruct Rs as [|c2 Rs']; apply IH; eapply evstep_trans; try exact H.
      * rewrite <- exit_R0. unfold absc. apply Hm.
      * rewrite <- exit_R. unfold absc. apply Hm.
Qed.

Lemma mrun_spec lim K x : Inv x -> Inv (sumv (mrun tb lim K x)).
Proof. destruct x; unfold mrun; rewrite mloopI_eq; apply mloop_spec. Qed.

Lemma piter_spec lim K p x : Inv x -> Inv (sumv (piter tb lim K p x)).
Proof.
  revert x; induction p as [p IH|p IH|]; intros x H; cbn [piter].
  - pose proof (mrun_spec lim K x H) as H1.
    destruct (mrun tb lim K x) as [y|y]; [|exact H1].
    pose proof (IH y H1) as H2.
    destruct (piter tb lim K p y) as [z|z]; [|exact H2].
    exact (IH z H2).
  - pose proof (IH x H) as H1.
    destruct (piter tb lim K p x) as [y|y]; [|exact H1].
    exact (IH y H1).
  - exact (mrun_spec lim K x H).
Qed.
End Loop.

(** ** Back to busycoq's list representation *)

Fixpoint allz (xs:list Sym) : bool :=
  match xs with [] => true | S0::t => allz t | S1::_ => false end.

Fixpoint fit (n:nat) (xs:list Sym) : option (list Sym) :=
  match n with
  | O => if allz xs then Some [] else None
  | S n' =>
    match xs with
    | [] => Some (repeat s0 n)
    | x::t => match fit n' t with Some ys => Some (x::ys) | None => None end
    end
  end.

Lemma allz_spec xs : allz xs = true -> xs *> const s0 = const s0.
Proof.
  induction xs as [|x t IH]; cbn; [reflexivity|].
  destruct x; [|discriminate]. intros H. rewrite IH by exact H.
  symmetry. apply const_unfold.
Qed.

Lemma fit_spec n xs ys : fit n xs = Some ys -> ys *> const s0 = xs *> const s0.
Proof.
  revert xs ys; induction n as [|n IH]; intros xs ys H; cbn in H.
  - destruct (allz xs) eqn:E; [|discriminate]. inversion H; subst.
    rewrite (allz_spec xs E). reflexivity.
  - destruct xs as [|x t].
    + inversion H; subst. exact (repeat_s0_const_s0 (S n)).
    + destruct (fit n t) as [ys'|] eqn:E; [|discriminate]. inversion H; subst.
      cbn. f_equal. apply IH. exact E.
Qed.

Definition MAXW : int := 16777216%uint63.

Definition to_nat_int (x:int) : nat := N.to_nat (Uint.to_N x).

Definition to_bc (x:MS) : option BoundedConfig.T :=
  let (q,d,c,Ls,Rs,ns,hc,mn,mx) := x in
  let h := hc *! KI +! (match d with R => 0%uint63 | L => isub KI 1%uint63 end) in
  let '(nl, nr) :=
    if mx <! mn then (0%uint63, 0%uint63)
    else match d with R => (isub h mn, isub mx h +! 1%uint63) | L => (isub mx h, isub h mn +! 1%uint63) end in
  if MAXW <! nl then None else if MAXW <! nr then None else
  match d with
  | R =>
    match fit (to_nat_int nl) (flatL Ls), fit (to_nat_int nr) (dec c ++ flatR Rs) with
    | Some lb, Some ra => Some (BoundedConfig.Build_T lb ra q R)
    | _, _ => None
    end
  | L =>
    match fit (to_nat_int nl) (flatR Rs), fit (to_nat_int nr) (rev (dec c) ++ flatL Ls) with
    | Some lb, Some ra => Some (BoundedConfig.Build_T lb ra q L)
    | _, _ => None
    end
  end.

Lemma to_bc_spec x bc :
  to_bc x = Some bc -> BoundedConfig.to_config bc (const s0) (const s0) = absMS x.
Proof.
  destruct x as [q d c Ls Rs ns hc mn mx]; unfold to_bc, absMS, absc; cbn [mq md mc mL mR].
  match goal with |- (let '(_,_) := ?p in _) = _ -> _ => destruct p as [nl nr] end.
  destruct (MAXW <! nl); [discriminate|]. destruct (MAXW <! nr); [discriminate|].
  destruct d.
  - destruct (fit _ (flatR Rs)) as [lb|] eqn:E1; [|discriminate].
    destruct (fit _ (rev (dec c) ++ flatL Ls)) as [ra|] eqn:E2; [|discriminate].
    intros H; inversion H; subst; clear H.
    apply fit_spec in E1, E2. cbn [bcl BoundedConfig.to_config Str_app].
    rewrite E1, E2, Str_app_assoc. reflexivity.
  - destruct (fit _ (flatL Ls)) as [lb|] eqn:E1; [|discriminate].
    destruct (fit _ (dec c ++ flatR Rs)) as [ra|] eqn:E2; [|discriminate].
    intros H; inversion H; subst; clear H.
    apply fit_spec in E1, E2. cbn [bcl BoundedConfig.to_config Str_app].
    rewrite E1, E2, Str_app_assoc. reflexivity.
Qed.

(** ** Front end: reach busycoq's TC_state after T iterations *)

Fixpoint pos_to_int (p:positive) : int :=
  match p with
  | xH => 1%uint63
  | xO p' => (pos_to_int p') *! 2
  | xI p' => (pos_to_int p') *! 2%uint63 +! 1%uint63
  end.
Definition N_to_int (n:N) : int := match n with N0 => 0%uint63 | Npos p => pos_to_int p end.

Definition HC0 : int := 1099511627776%uint63. (* 2^40 *)
Definition KLOOP : nat := 1024.

Definition MS0 : MS := mkMS A R czero [] [] 0%uint63 HC0 (HC0 *! KI +! 1%uint63) (HC0 *! KI).

(* returns busycoq's TC_state after exactly T iterations of TC_state.upd (if no halt);
   reachG with cap: the list-level remainder is limited to cap(rem) iterations (used for cyclers,
   whose check does not need the exact iteration count) *)
Definition reachG (tm:TM) (T:N) (cap:N -> N) : option TC_state.T :=
  let tb := build_tabs tm in
  let lim := N_to_int T in
  let x := sumv (piter tb lim KLOOP (Pos.of_succ_nat 0 + match T with N0 => 1 | Npos p => p end)%positive MS0) in
  match to_bc x with
  | None => None
  | Some bc =>
    let used := mns x +! width (mmn x) (mmx x) in
    if lim <! used then None else
    match TC_state.upds tm (TC_state.Build_T bc 0%uint63 HashConcat.hv1 []) (cap (Uint.to_N (isub lim used))) with
    | inl y => Some y
    | inr _ => None
    end
  end.

Definition reach (tm:TM) (T:N) : option TC_state.T := reachG tm T (fun n => n).

Lemma reachG_spec tm T cap y : reachG tm T cap = Some y -> exists n, TC_state_WF tm y n.
Proof.
  unfold reachG. cbv zeta.
  set (p := (Pos.of_succ_nat 0 + _)%positive).
  assert (H0 : Inv tm MS0).
  { unfold Inv, absMS, MS0. cbn [mq md mc mL mR]. rewrite absc_c0. apply evstep_refl. }
  pose proof (piter_spec tm (N_to_int T) KLOOP p MS0 H0) as HI.
  set (x := sumv (piter _ _ _ _ _)) in *.
  destruct (to_bc x) as [bc|] eqn:Eb; [|discriminate].
  apply to_bc_spec in Eb. unfold Inv in HI. rewrite <- Eb in HI.
  apply evstep_multistep in HI. destruct HI as [n Hn].
  destruct (_ <! _); [discriminate|].
  pose proof (TC_state_upds_spec tm (TC_state.Build_T bc 0%uint63 HashConcat.hv1 []) n
                (cap (Uint.to_N (isub (N_to_int T) (mns x +! width (mmn x) (mmx x)))))) as Hu.
  destruct (TC_state.upds _ _ _) as [y'|]; [|discriminate].
  intros H; inversion H; subst; clear H.
  destruct Hu as [n' [Hw _]]; [constructor; exact Hn|].
  exists n'. exact Hw.
Qed.

Lemma reach_spec tm T y : reach tm T = Some y -> exists n, TC_state_WF tm y n.
Proof. apply reachG_spec. Qed.

(** ** Translated cycler: busycoq's check_TC with the period list taken from the certificate *)

Definition hs_syn (P:N) (d:nat) (sg:dir) : list (int * dir * HashConcat.hash_t) :=
  let blk := (N_to_int P, sg, HashConcat.hv1) :: repeat (0%uint63, sg, HashConcat.hv1) (Nat.pred d) in
  blk ++ blk.

Definition bp_TC (tm:TM) (T P:N) (d:nat) (sg:dir) : bool :=
  match reach tm T with
  | None => false
  | Some y => TC_state.check_TC tm (TC_state.Build_T (TC_state.bc y) 0%uint63 HashConcat.hv1 (hs_syn P d sg))
  end.

Theorem bp_TC_spec tm T P d sg : bp_TC tm T P d sg = true -> ~halts tm c0.
Proof.
  unfold bp_TC. pose proof (reach_spec tm T) as Hr.
  destruct (reach tm T) as [y|]; [|discriminate].
  destruct (Hr y eq_refl) as [n Hw]. intros H.
  assert (Hw' : TC_state_WF tm (TC_state.Build_T (TC_state.bc y) 0%uint63 HashConcat.hv1 (hs_syn P d sg)) n).
  { inversion Hw; subst. constructor. assumption. }
  pose proof (TC_state_check_TC_spec tm _ n Hw') as Hc.
  rewrite H in Hc. exact Hc.
Qed.

(** ** Cycler: busycoq's find_cycle from the configuration after T iterations *)

Definition bp_CY (tm:TM) (T:N) (n0:nat) : bool :=
  match reach tm T with
  | None => false
  | Some y => BoundedConfig.find_cycle tm (TC_state.bc y) n0
  end.

Theorem bp_CY_spec tm T n0 : bp_CY tm T n0 = true -> ~halts tm c0.
Proof.
  unfold bp_CY. pose proof (reach_spec tm T) as Hr.
  destruct (reach tm T) as [y|]; [|discriminate].
  destruct (Hr y eq_refl) as [n Hw]. intros H.
  pose proof (find_cycle_spec tm (TC_state.bc y) n0) as Hc. rewrite H in Hc.
  inversion Hw; subst.
  eapply multistep_nonhalt; [eapply without_counter; eassumption|].
  apply Hc.
Qed.
