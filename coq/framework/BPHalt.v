(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/TM.v and TC.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). Halting proofs with chunked macro steps, see coq/framework/README.md. *)
(* BPHalt.v -- halting proofs with the chunked macro-step simulator of BP.v, without primitive integers
   (Print Assumptions bp_HALT_spec: closed under the global context).

   Same tape model as BP.v (chunks of Kn = 10 cells, Chunk.v; the lemmas bcl / exitc / absc / exit_* /
   absc_c0 of BP.v are reused, they do not involve integers), but the table entries and the loop carry no
   counters at all: a halting proof only needs to know where the run stops, not how many steps it took.

   - hent / hmkent: for (state, entry side, chunk), run busycoq's BoundedConfig.step inside the chunk until
     the head leaves it (exact repetition check after FUEL1 steps, as in BP.v); HNone if it does not leave
     (it halts there, or loops inside the chunk).
   - hloop / hiter: one table lookup per macro step, until HNone (or the fuel: p rounds of HKLOOP macro steps).
   - lhalt: from the chunk where the run stopped, step cell by cell; true iff the machine reaches an undefined
     transition while the head is inside the chunk.
   Theorem bp_HALT_spec tm p : bp_HALT tm p = true -> halts tm c0.  It holds for every p; p is only a hint
   (a step bound: p >= steps / 1024 + 1 suffices, since every macro step is at least one TM step). *)
From Coq Require Import List Lia. Import ListNotations.
Require Import NArith ZArith.
From BusyCoq Require Import Individual72 TC72 Chunk.
From BusyCoq Require BP.
Import BP (bcl, exitc, absc, flatL, flatR, exit_R, exit_R0, exit_L, exit_L0, absc_c0, sym_list_eqb,
           sym_list_eqb_spec, FUEL, FUEL1).
Set Default Goal Selector "!".

Fixpoint hrunL (tm:TM) (x:BoundedConfig.T) (n snap:nat) (X:BoundedConfig.T) {struct n}
  : option BoundedConfig.T :=
  match BoundedConfig.r x with
  | [] => Some x
  | _ :: _ =>
    match n with
    | O => None
    | S n' =>
      match BoundedConfig.step tm x with
      | None => None
      | Some (x', _) =>
        match snap with
        | O => if BoundedConfig.T_eqb x' X then None else hrunL tm x' n' O X
        | S O => hrunL tm x' n' O x'
        | S sn => hrunL tm x' n' sn X
        end
      end
    end
  end.

Lemma hrunL_spec tm x n snap X x':
  hrunL tm x n snap X = Some x' ->
  BoundedConfig.r x' = [] /\
  forall l r, BoundedConfig.to_config x l r -[ tm ]->* BoundedConfig.to_config x' l r.
Proof.
  revert x snap X.
  induction n as [|n IH]; intros x snap X H; cbn in H.
  - destruct (BoundedConfig.r x) eqn:Er; [|discriminate].
    inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
  - destruct (BoundedConfig.r x) eqn:Er.
    + inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
    + pose proof (BoundedConfig_step_spec tm x) as Hs.
      destruct (BoundedConfig.step tm x) as [[x1 h]|]; [|discriminate].
      assert (K : forall snap0 X0, hrunL tm x1 n snap0 X0 = Some x' ->
                BoundedConfig.r x' = [] /\
                forall l r, BoundedConfig.to_config x l r -[ tm ]->* BoundedConfig.to_config x' l r).
      { intros snap0 X0 H0. apply IH in H0. destruct H0 as [H1 H2]. split; [exact H1|].
        intros la ra. eapply evstep_step; [apply Hs|apply H2]. }
      destruct snap as [|[|sn]].
      * destruct (BoundedConfig.T_eqb x1 X); [discriminate|]. exact (K _ _ H).
      * exact (K _ _ H).
      * exact (K _ _ H).
Qed.

Inductive hent : Set := HEnt (q:Q) (c:ch) (d:dir) | HNone.

Definition hmkent (tm:TM) (q:Q) (d:dir) (c:ch) : hent :=
  match hrunL tm (bcl q d c) FUEL FUEL1 (bcl q d c) with
  | Some x' =>
    let ys := BoundedConfig.l x' in
    let cl := match BoundedConfig.sgn x' with R => rev ys | L => ys end in
    let c' := enc cl in
    if sym_list_eqb (dec c') cl then HEnt (BoundedConfig.s x') c' (BoundedConfig.sgn x') else HNone
  | None => HNone
  end.

Lemma hmkent_spec tm q d c q' c' d':
  hmkent tm q d c = HEnt q' c' d' ->
  forall l r, BoundedConfig.to_config (bcl q d c) l r -[ tm ]->* BoundedConfig.to_config (exitc q' d' c') l r.
Proof.
  unfold hmkent. intros H.
  destruct (hrunL tm (bcl q d c) _ _ _) as [x'|] eqn:E; [|discriminate].
  apply hrunL_spec in E. destruct E as [E1 E2].
  destruct x' as [l0 r0 s1 sg]; cbn in *. subst r0.
  match type of H with (if ?b then _ else _) = _ => destruct b eqn:Eb end; [|discriminate].
  inversion H; subst; clear H.
  apply sym_list_eqb_spec in Eb.
  intros l r. specialize (E2 l r).
  destruct d'; cbn [exitc].
  - rewrite Eb. exact E2.
  - rewrite Eb, rev_involutive. exact E2.
Qed.

Set Primitive Projections.
Record htabs : Type := mkHTabs {
  hAR : tab hent; hAL : tab hent; hBR : tab hent; hBL : tab hent; hCR : tab hent; hCL : tab hent;
  hDR : tab hent; hDL : tab hent; hER : tab hent; hEL : tab hent; hFR : tab hent; hFL : tab hent;
  hGR : tab hent; hGL : tab hent }.
Unset Primitive Projections.

Definition hget (t:htabs) (q:Q) (d:dir) (c:ch) : hent :=
  lookup (match q, d with
          | A, R => hAR t | A, L => hAL t | B, R => hBR t | B, L => hBL t | C, R => hCR t | C, L => hCL t
          | D, R => hDR t | D, L => hDL t | E, R => hER t | E, L => hEL t | F, R => hFR t | F, L => hFL t
          | G, R => hGR t | G, L => hGL t end) c.

Definition hbuild (tm:TM) : htabs :=
  let g q d := build (hmkent tm q d) in
  mkHTabs (g A R) (g A L) (g B R) (g B L) (g C R) (g C L) (g D R) (g D L) (g E R) (g E L)
          (g F R) (g F L) (g G R) (g G L).

Lemma hget_build tm q d c : hget (hbuild tm) q d c = hmkent tm q d c.
Proof. destruct q, d; apply lookup_build. Qed.

Record HS : Type := mkHS { sq : Q; sd : dir; sc : ch; sL : list ch; sR : list ch }.

Definition absHS (x:HS) : Q * tape := absc (sq x) (sd x) (sc x) (sL x) (sR x).

(* at most [fuel] macro steps; inr: stopped at an HNone entry *)
Fixpoint hloop (tb:htabs) (fuel:nat) (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) {struct fuel} : HS + HS :=
  match fuel with
  | O => inl (mkHS q d c Ls Rs)
  | S f =>
    match hget tb q d c with
    | HNone => inr (mkHS q d c Ls Rs)
    | HEnt q' c' d' =>
      match d' with
      | R =>
        match Rs with
        | [] => hloop tb f q' R czero (c'::Ls) []
        | c2::Rs' => hloop tb f q' R c2 (c'::Ls) Rs'
        end
      | L =>
        match Ls with
        | [] => hloop tb f q' L czero [] (c'::Rs)
        | c2::Ls' => hloop tb f q' L c2 Ls' (c'::Rs)
        end
      end
    end
  end.

Definition hloopI := Eval cbv beta delta [hloop hget lookup] in hloop.
Lemma hloopI_eq : hloopI = hloop.
Proof. reflexivity. Qed.

Definition hrun (tb:htabs) (K:nat) (x:HS + HS) : HS + HS :=
  match x with
  | inl (mkHS q d c Ls Rs) => hloopI tb K q d c Ls Rs
  | inr _ => x
  end.

Fixpoint hiter (tb:htabs) (K:nat) (p:positive) (x:HS + HS) : HS + HS :=
  match p with
  | xH => hrun tb K x
  | xO p' => hiter tb K p' (hiter tb K p' x)
  | xI p' => hiter tb K p' (hiter tb K p' (hrun tb K x))
  end.

Definition hsumv (x:HS + HS) : HS := match x with inl a => a | inr a => a end.

Section Loop.
Variable tm : TM.
Let tb := hbuild tm.
Definition HInv (x:HS) := c0 -[ tm ]->* absHS x.

Lemma hloop_spec fuel q d c Ls Rs :
  c0 -[ tm ]->* absc q d c Ls Rs -> HInv (hsumv (hloop tb fuel q d c Ls Rs)).
Proof.
  revert q d c Ls Rs.
  induction fuel as [|f IH]; intros q d c Ls Rs H; cbn [hloop].
  - exact H.
  - pose proof (hget_build tm q d c) as Eg. fold tb in Eg.
    destruct (hget tb q d c) as [q' c' d'|] eqn:Et; [|exact H].
    pose proof (hmkent_spec tm q d c q' c' d' (eq_sym Eg)) as Hm.
    destruct d'.
    + destruct Ls as [|c2 Ls']; apply IH; eapply evstep_trans; try exact H.
      * rewrite <- exit_L0. unfold absc. apply Hm.
      * rewrite <- exit_L. unfold absc. apply Hm.
    + destruct Rs as [|c2 Rs']; apply IH; eapply evstep_trans; try exact H.
      * rewrite <- exit_R0. unfold absc. apply Hm.
      * rewrite <- exit_R. unfold absc. apply Hm.
Qed.

Lemma hrun_spec K x : HInv (hsumv x) -> HInv (hsumv (hrun tb K x)).
Proof.
  destruct x as [[q d c Ls Rs]|y]; cbn [hrun]; [|tauto].
  rewrite hloopI_eq. apply hloop_spec.
Qed.

Lemma hiter_spec K p x : HInv (hsumv x) -> HInv (hsumv (hiter tb K p x)).
Proof.
  revert x; induction p as [p IH|p IH|]; intros x H; cbn [hiter].
  - apply IH, IH, hrun_spec, H.
  - apply IH, IH, H.
  - apply hrun_spec, H.
Qed.
End Loop.

Fixpoint lhalt (tm:TM) (x:BoundedConfig.T) (n:nat) {struct n} : bool :=
  match BoundedConfig.r x with
  | [] => false
  | _ :: _ =>
    match BoundedConfig.step tm x with
    | None => true
    | Some (x', _) => match n with O => false | S n' => lhalt tm x' n' end
    end
  end.

Lemma lhalt_spec tm x n : lhalt tm x n = true ->
  forall l r, exists ch, BoundedConfig.to_config x l r -[ tm ]->* ch /\ halted tm ch.
Proof.
  revert x; induction n as [|n IH]; intros x H l r; cbn in H;
  destruct (BoundedConfig.r x) as [|m r0] eqn:Er; try discriminate;
  pose proof (BoundedConfig_step_spec tm x) as Hs;
  destruct (BoundedConfig.step tm x) as [[x1 h]|]; try discriminate.
  - destruct Hs as [Hs|Hs]; [congruence|]. exists (BoundedConfig.to_config x l r). split; [apply evstep_refl|apply Hs].
  - destruct (IH x1 H l r) as [ch [H1 H2]]. exists ch. split; [|exact H2].
    eapply evstep_step; [apply Hs|exact H1].
  - destruct Hs as [Hs|Hs]; [congruence|]. exists (BoundedConfig.to_config x l r). split; [apply evstep_refl|apply Hs].
Qed.

Definition HKLOOP : nat := 1024.
Definition HS0 : HS + HS := inl (mkHS A R czero [] []).

(* p: rounds of HKLOOP macro steps; p >= steps / 1024 + 1 suffices *)
Definition bp_HALT (tm:TM) (p:positive) : bool :=
  let x := hsumv (hiter (hbuild tm) HKLOOP p HS0) in
  lhalt tm (bcl (sq x) (sd x) (sc x)) FUEL.

Theorem bp_HALT_spec tm p : bp_HALT tm p = true -> halts tm c0.
Proof.
  unfold bp_HALT. intros H.
  assert (H0 : HInv tm (hsumv HS0)).
  { unfold HInv, absHS, HS0. cbn [hsumv sq sd sc sL sR]. rewrite absc_c0. apply evstep_refl. }
  pose proof (hiter_spec tm HKLOOP p HS0 H0) as HI.
  set (x := hsumv (hiter _ _ _ _)) in *.
  unfold HInv, absHS, absc in HI.
  destruct (lhalt_spec tm _ _ H (flatL (sL x) *> const s0) (flatR (sR x) *> const s0)) as [ch [H1 H2]].
  pose proof (evstep_trans _ _ _ _ HI H1) as H3.
  apply evstep_multistep in H3. destruct H3 as [n Hn].
  exists n, ch. split; assumption.
Qed.
