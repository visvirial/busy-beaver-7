(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/TM.v, Compute.v and TC.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt): [lc]/[lc_step] copy TC.v's BoundedConfig. Chunked n0 prefix of the bouncer
   checker (plan A), see coq/framework/README.md. *)
(* ChunkRun.v -- axiom-free chunked macro-step fast-forward for the n0 prefix of the bouncer
   checker (plan A), with correctness proofs.

   This is BP.v's lrunL / mkent / build_tabs / mloop without the PrimInt63 counters (steps,
   head chunk, visited min/max): the loop simply performs exactly [m] macro steps.  The caller
   supplies m (macro steps), nl / nr (ctape list lengths after the m-th macro step) and k
   (remaining single steps, done with the bouncer checker's own [cstep_o]).  Soundness does not
   depend on these numbers: every function here is proven to preserve reachability from [c0]
   in busycoq's TM semantics, and [to_ct] only drops or adds blank cells.  Wrong m/k/nl/nr can
   only make the check fail.

   Everything is stated for the TM-functor instance used by the bouncer checker
   (BouncersVM72, imported through BouncersVMT72).  The in-chunk configuration [lc] is a copy of
   busycoq TC.v's BoundedConfig.T (with its [step] / [to_config]), re-defined here so that this
   file does not depend on TC.v (which requires Uint63).
   Imports: BouncersVMT72 and Chunk only; no BP.v, no PrimInt63 / Uint63. *)
From Coq Require Import List Lia NArith. Import ListNotations.
From Coq Require Import Lists.Streams.
From BusyCoq Require Import BouncersVMT72.
From BusyCoq Require Import Chunk.
Set Default Goal Selector "!".

(** ** In-chunk configurations (copy of busycoq TC.v BoundedConfig) *)

(* [lr]: cells ahead of the head in direction [lsg] (head on its first cell),
   [ll]: cells behind (nearest first) *)
Record lc : Type := mkLc { ll : list Sym; lr : list Sym; lq : Q; lsg : dir }.

Definition lc_cfg (x:lc) (l0 r0:side) : Q * tape :=
  let (l, r, s, sgn) := x in
  match sgn with
  | L => l0 <* r <{{s}} l *> r0
  | R => l0 <* l {{s}}> r *> r0
  end.

Definition lc_step (tm:TM) (x:lc) : option lc :=
  let (l, r, s, sgn) := x in
  match r with
  | [] => None
  | m :: r0 =>
    match tm (s, m) with
    | None => None
    | Some (m', sgn', s') =>
      if dir_eqb sgn sgn' then Some (mkLc (m'::l) r0 s' sgn')
      else Some (mkLc (m'::r0) l s' sgn')
    end
  end.

Lemma lc_step_spec tm x x' : lc_step tm x = Some x' ->
  forall l0 r0, lc_cfg x l0 r0 -[ tm ]-> lc_cfg x' l0 r0.
Proof.
  destruct x as [l [|m r] s sgn]; cbn; [discriminate|].
  destruct (tm (s,m)) as [[[m' sgn'] s']|] eqn:E; [|discriminate].
  destruct sgn, sgn'; cbn; intros H; inversion H; subst; clear H; intros;
    constructor; apply E.
Qed.

Fixpoint syms_eqb (a b:list Sym) : bool :=
  match a, b with
  | [], [] => true
  | x::a', y::b' => if sym_eqb x y then syms_eqb a' b' else false
  | _, _ => false
  end.

Lemma syms_eqb_spec a b : syms_eqb a b = true -> a = b.
Proof.
  revert b; induction a as [|x a IH]; intros [|y b]; cbn; try discriminate; auto.
  destruct (sym_eqb_spec x y); [|discriminate].
  intros H; subst; f_equal; auto.
Qed.

(* only used to detect in-chunk loops (a [true] answer just yields "unknown"),
   so no specification is needed *)
Definition lc_eqb (a b:lc) : bool :=
  let (l1, r1, s1, g1) := a in
  let (l2, r2, s2, g2) := b in
  (q_eqb s1 s2 && dir_eqb g1 g2 && syms_eqb l1 l2 && syms_eqb r1 r2)%bool.

(** ** In-chunk run (copy of BP.lrunL without int bookkeeping) *)

(* head on the leftmost cell, last move R (d = R) / on the rightmost cell, last move L (d = L) *)
Definition bcl0 (q:Q) (d:dir) (c:ch) : lc :=
  match d with
  | R => mkLc [] (dec c) q R
  | L => mkLc [] (rev (dec c)) q L
  end.

(* after leaving the chunk on side d, holding chunk contents c *)
Definition exitc0 (q:Q) (d:dir) (c:ch) : lc :=
  match d with
  | R => mkLc (rev (dec c)) [] q R
  | L => mkLc (dec c) [] q L
  end.

(* run inside the chunk until the head leaves it ([lr] empty); after [snap] steps record the
   configuration X and give up (None) as soon as X repeats (the machine loops in the chunk) *)
Fixpoint lrun0 (tm:TM) (x:lc) (n snap:nat) (X:lc) {struct n} : option lc :=
  match lr x with
  | [] => Some x
  | _ :: _ =>
    match n with
    | O => None
    | S n' =>
      match lc_step tm x with
      | None => None
      | Some x' =>
        match snap with
        | O => if lc_eqb x' X then None else lrun0 tm x' n' O X
        | S O => lrun0 tm x' n' O x'
        | S sn => lrun0 tm x' n' sn X
        end
      end
    end
  end.

Lemma lrun0_spec tm x n snap X x' :
  lrun0 tm x n snap X = Some x' ->
  lr x' = [] /\ forall l r, lc_cfg x l r -[ tm ]->* lc_cfg x' l r.
Proof.
  revert x snap X.
  induction n as [|n IH]; intros x snap X H; cbn in H.
  - destruct (lr x) eqn:Er; [|discriminate].
    inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
  - destruct (lr x) eqn:Er.
    + inversion H; subst. split; [assumption|]. intros. apply evstep_refl.
    + destruct (lc_step tm x) as [x1|] eqn:Es; [|discriminate].
      pose proof (lc_step_spec tm x x1 Es) as Hs.
      assert (K : forall snap0 X0, lrun0 tm x1 n snap0 X0 = Some x' ->
                lr x' = [] /\ forall l r, lc_cfg x l r -[ tm ]->* lc_cfg x' l r).
      { intros snap0 X0 H0. apply IH in H0. destruct H0 as [H1 H2]. split; [exact H1|].
        intros la ra. eapply evstep_step; [apply Hs|apply H2]. }
      destruct snap as [|[|sn]].
      * destruct (lc_eqb x1 X); [discriminate|]. exact (K _ _ H).
      * exact (K _ _ H).
      * exact (K _ _ H).
Qed.

Inductive ent0 : Set :=
| Ent0 (q:Q) (c:ch) (d:dir)
| ENone0.

(* after FUEL1_0 steps inside a chunk, lrun0 starts looking for an exact repetition *)
Definition FUEL1_0 : nat := 256.
Definition FUEL0 : nat := 7 * Kn * Nat.pow 2 Kn + 1.

Definition mkent0 (tm:TM) (fuel:nat) (q:Q) (d:dir) (c:ch) : ent0 :=
  match lrun0 tm (bcl0 q d c) fuel FUEL1_0 (bcl0 q d c) with
  | Some x' =>
    let ys := ll x' in
    let cl := match lsg x' with R => rev ys | L => ys end in
    let c' := enc cl in
    if syms_eqb (dec c') cl then Ent0 (lq x') c' (lsg x')
    else ENone0
  | None => ENone0
  end.

Lemma mkent0_spec tm fuel q d c q' c' d' :
  mkent0 tm fuel q d c = Ent0 q' c' d' ->
  forall l r, lc_cfg (bcl0 q d c) l r -[ tm ]->* lc_cfg (exitc0 q' d' c') l r.
Proof.
  unfold mkent0. intros H.
  destruct (lrun0 tm (bcl0 q d c) fuel FUEL1_0 (bcl0 q d c)) as [x'|] eqn:E; [|discriminate].
  apply lrun0_spec in E. destruct E as [E1 E2].
  destruct x' as [l0 r0 s1 sg]; cbn in *. subst r0.
  match type of H with (if ?b then _ else _) = _ => destruct b eqn:Eb end; [|discriminate].
  inversion H; subst; clear H.
  apply syms_eqb_spec in Eb.
  intros l r. specialize (E2 l r).
  destruct d'; cbn [exitc0].
  - rewrite Eb. exact E2.
  - rewrite Eb, rev_involutive. exact E2.
Qed.

(** ** Tables *)

Set Primitive Projections.
Record tabs0 : Type := mkTabs0 {
  uAR : tab ent0; uAL : tab ent0; uBR : tab ent0; uBL : tab ent0; uCR : tab ent0; uCL : tab ent0;
  uDR : tab ent0; uDL : tab ent0; uER : tab ent0; uEL : tab ent0; uFR : tab ent0; uFL : tab ent0;
  uGR : tab ent0; uGL : tab ent0 }.
Unset Primitive Projections.

Definition tget0 (t:tabs0) (q:Q) (d:dir) (c:ch) : ent0 :=
  lookup (match q, d with
          | A, R => uAR t | A, L => uAL t | B, R => uBR t | B, L => uBL t | C, R => uCR t | C, L => uCL t
          | D, R => uDR t | D, L => uDL t | E, R => uER t | E, L => uEL t | F, R => uFR t | F, L => uFL t
          | G, R => uGR t | G, L => uGL t end) c.

Definition build_tabs0 (tm:TM) : tabs0 :=
  let f := FUEL0 in
  let g q d := build (mkent0 tm f q d) in
  mkTabs0 (g A R) (g A L) (g B R) (g B L) (g C R) (g C L) (g D R) (g D L) (g E R) (g E L)
          (g F R) (g F L) (g G R) (g G L).

Lemma tget0_build tm q d c : tget0 (build_tabs0 tm) q d c = mkent0 tm FUEL0 q d c.
Proof. destruct q, d; apply lookup_build. Qed.

(** ** Abstraction of a chunked configuration *)

Definition flatL0 (Ls:list ch) : list Sym := flat_map (fun c => rev (dec c)) Ls.
Definition flatR0 (Rs:list ch) : list Sym := flat_map dec Rs.

Definition absc0 (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) : Q * tape :=
  lc_cfg (bcl0 q d c) (flatL0 Ls *> const s0) (flatR0 Rs *> const s0).

Lemma repeat_s0_const n : repeat s0 n *> const s0 = const s0.
Proof.
  induction n as [|n IH]; [reflexivity|].
  cbn. rewrite IH. symmetry. apply const_unfold.
Qed.

Lemma const_zero_chunk0 : @Str_app Sym (dec czero) (const s0) = const s0.
Proof. rewrite dec_czero. apply repeat_s0_const. Qed.

Lemma const_zero_chunk0_rev : @Str_app Sym (rev (dec czero)) (const s0) = const s0.
Proof. change (rev (dec czero)) with (dec czero). apply const_zero_chunk0. Qed.

Lemma exit0_R q c c2 Ls Rs' :
  lc_cfg (exitc0 q R c) (flatL0 Ls *> const s0) (flatR0 (c2::Rs') *> const s0)
  = absc0 q R c2 (c::Ls) Rs'.
Proof.
  unfold absc0, flatL0, flatR0. cbn [exitc0 bcl0 lc_cfg flat_map].
  rewrite !Str_app_assoc. reflexivity.
Qed.

Lemma exit0_R0 q c Ls :
  lc_cfg (exitc0 q R c) (flatL0 Ls *> const s0) (flatR0 [] *> const s0)
  = absc0 q R czero (c::Ls) [].
Proof.
  unfold absc0, flatL0, flatR0. cbn [exitc0 bcl0 lc_cfg flat_map Str_app].
  rewrite !Str_app_assoc, const_zero_chunk0. reflexivity.
Qed.

Lemma exit0_L q c c2 Ls' Rs :
  lc_cfg (exitc0 q L c) (flatL0 (c2::Ls') *> const s0) (flatR0 Rs *> const s0)
  = absc0 q L c2 Ls' (c::Rs).
Proof.
  unfold absc0, flatL0, flatR0. cbn [exitc0 bcl0 lc_cfg flat_map].
  rewrite !Str_app_assoc. reflexivity.
Qed.

Lemma exit0_L0 q c Rs :
  lc_cfg (exitc0 q L c) (flatL0 [] *> const s0) (flatR0 Rs *> const s0)
  = absc0 q L czero [] (c::Rs).
Proof.
  unfold absc0, flatL0, flatR0. cbn [exitc0 bcl0 lc_cfg flat_map Str_app].
  rewrite !Str_app_assoc, const_zero_chunk0_rev. reflexivity.
Qed.

(** ** Macro-step loop: exactly [fuel] macro steps, no counters *)

Record MS0 : Type := mkMS0 { nq : Q; nd : dir; nc : ch; nL : list ch; nR : list ch }.

Definition absMS0 (x:MS0) : Q * tape := absc0 (nq x) (nd x) (nc x) (nL x) (nR x).

Fixpoint mloop0 (tb:tabs0) (fuel:nat) (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) {struct fuel}
  : option MS0 :=
  match fuel with
  | O => Some (mkMS0 q d c Ls Rs)
  | S f =>
    match tget0 tb q d c with
    | ENone0 => None
    | Ent0 q' c' d' =>
      match d' with
      | R =>
        match Rs with
        | [] => mloop0 tb f q' R czero (c'::Ls) []
        | c2::Rs' => mloop0 tb f q' R c2 (c'::Ls) Rs'
        end
      | L =>
        match Ls with
        | [] => mloop0 tb f q' L czero [] (c'::Rs)
        | c2::Ls' => mloop0 tb f q' L c2 Ls' (c'::Rs)
        end
      end
    end
  end.

(* the same function with the table lookup inlined (as BP.mloopI) *)
Definition mloop0I := Eval cbv beta delta [mloop0 tget0 lookup] in mloop0.
Lemma mloop0I_eq : mloop0I = mloop0.
Proof. reflexivity. Qed.

Definition KB0 : nat := 1024.

Definition mstep0 (tb:tabs0) (x:MS0) : option MS0 :=
  let (q,d,c,Ls,Rs) := x in mloop0I tb KB0 q d c Ls Rs.

(* m macro steps = (m / 1024) blocks of 1024 (binary iteration) + (m mod 1024) *)
Definition mrun0 (tb:tabs0) (m:N) (x:MS0) : option MS0 :=
  let (a, b) := N.div_eucl m 1024 in
  match iter_N (mstep0 tb) a x with
  | Some y => let (q,d,c,Ls,Rs) := y in mloop0I tb (N.to_nat b) q d c Ls Rs
  | None => None
  end.

Definition MS0_start : MS0 := mkMS0 q0 R czero [] [].

Lemma absMS0_start : absMS0 MS0_start = c0.
Proof.
  unfold absMS0, MS0_start, absc0, flatL0, flatR0. cbn [nq nd nc nL nR bcl0 lc_cfg flat_map Str_app].
  rewrite const_zero_chunk0. reflexivity.
Qed.

Lemma iter_nat_inv {X} (f:X -> option X) (P:X -> Prop) :
  (forall a b, P a -> f a = Some b -> P b) ->
  forall n a b, P a -> iter_nat f n a = Some b -> P b.
Proof.
  intros Hf n. induction n as [|n IH]; intros a b Ha H; cbn in H.
  - inversion H; subst; exact Ha.
  - destruct (f a) as [a1|] eqn:E; [|discriminate].
    exact (IH a1 b (Hf a a1 Ha E) H).
Qed.

Lemma iter_N_inv {X} (f:X -> option X) (P:X -> Prop) :
  (forall a b, P a -> f a = Some b -> P b) ->
  forall n a b, P a -> iter_N f n a = Some b -> P b.
Proof. intros Hf n a b Ha H. rewrite iter_N_nat in H. exact (iter_nat_inv f P Hf _ a b Ha H). Qed.

Section Loop.
Variable tm : TM.
Variable c00 : Q * tape.  (* any starting configuration *)
Let tb := build_tabs0 tm.
Definition Inv0 (x:MS0) := c00 -[ tm ]->* absMS0 x.

Lemma mloop0_spec fuel q d c Ls Rs y :
  c00 -[ tm ]->* absc0 q d c Ls Rs ->
  mloop0 tb fuel q d c Ls Rs = Some y -> Inv0 y.
Proof.
  revert q d c Ls Rs.
  induction fuel as [|f IH]; intros q d c Ls Rs H E; cbn [mloop0] in E.
  - inversion E; subst. exact H.
  - pose proof (tget0_build tm q d c) as Eg. fold tb in Eg.
    destruct (tget0 tb q d c) as [q' c' d'|] eqn:Et; [|discriminate].
    pose proof (mkent0_spec tm FUEL0 q d c q' c' d' (eq_sym Eg)) as Hm.
    destruct d'.
    + destruct Ls as [|c2 Ls']; cbn beta iota in E; (eapply IH; [|exact E]); eapply evstep_trans; try exact H.
      * rewrite <- exit0_L0. unfold absc0. apply Hm.
      * rewrite <- exit0_L. unfold absc0. apply Hm.
    + destruct Rs as [|c2 Rs']; cbn beta iota in E; (eapply IH; [|exact E]); eapply evstep_trans; try exact H.
      * rewrite <- exit0_R0. unfold absc0. apply Hm.
      * rewrite <- exit0_R. unfold absc0. apply Hm.
Qed.

Lemma mstep0_spec x y : Inv0 x -> mstep0 tb x = Some y -> Inv0 y.
Proof.
  destruct x as [q d c Ls Rs]; unfold mstep0; rewrite mloop0I_eq.
  apply mloop0_spec.
Qed.

Lemma mrun0_spec m x y : Inv0 x -> mrun0 tb m x = Some y -> Inv0 y.
Proof.
  unfold mrun0. destruct (N.div_eucl m 1024) as [a b]. intros Hx E.
  destruct (iter_N (mstep0 tb) a x) as [z|] eqn:Ez; [|discriminate].
  pose proof (iter_N_inv (mstep0 tb) Inv0 mstep0_spec a x z Hx Ez) as Hz.
  destruct z as [q d c Ls Rs]. rewrite mloop0I_eq in E.
  exact (mloop0_spec _ _ _ _ _ _ _ Hz E).
Qed.
End Loop.

(** ** Back to a busycoq ctape *)

Fixpoint allz0 (xs:list Sym) : bool :=
  match xs with [] => true | S0::t => allz0 t | S1::_ => false end.

(* exactly n cells: drop only blank cells, pad with blanks (tail recursive) *)
Fixpoint fit0 (n:nat) (xs acc:list Sym) : option (list Sym) :=
  match n with
  | O => if allz0 xs then Some (rev_append acc []) else None
  | S n' =>
    match xs with
    | [] => fit0 n' [] (s0::acc)
    | x::xs' => fit0 n' xs' (x::acc)
    end
  end.

Definition to_ct (x:MS0) (nl nr:N) : option (Q * ctape) :=
  let (q,d,c,Ls,Rs) := x in
  let lr := match d with
            | R => match dec c with s::r0 => Some (flatL0 Ls, s, app r0 (flatR0 Rs)) | [] => None end
            | L => match rev (dec c) with s::l0 => Some (app l0 (flatL0 Ls), s, flatR0 Rs) | [] => None end
            end in
  match lr with
  | Some (l, s, r) =>
    match fit0 (N.to_nat nl) l [], fit0 (N.to_nat nr) r [] with
    | Some l', Some r' => Some (q, (l', s, r'))
    | _, _ => None
    end
  | None => None
  end.

Lemma allz0_spec xs : allz0 xs = true -> xs *> const s0 = const s0.
Proof.
  induction xs as [|x t IH]; cbn; [reflexivity|].
  destruct x; [|discriminate]. intros H. rewrite IH by exact H.
  symmetry. apply const_unfold.
Qed.

Lemma fit0_spec n xs acc ys :
  fit0 n xs acc = Some ys -> ys *> const s0 = rev acc *> xs *> const s0.
Proof.
  revert xs acc ys; induction n as [|n IH]; intros xs acc ys H; cbn in H.
  - destruct (allz0 xs) eqn:E; [|discriminate]. inversion H; subst.
    rewrite (allz0_spec xs E), rev_append_rev, app_nil_r. reflexivity.
  - destruct xs as [|x t].
    + apply IH in H. rewrite H. cbn [rev]. rewrite Str_app_assoc. cbn [Str_app].
      rewrite <- const_unfold. reflexivity.
    + apply IH in H. rewrite H. cbn [rev]. rewrite Str_app_assoc. reflexivity.
Qed.

Lemma lift_side_app xs : lift_side xs = xs *> const s0.
Proof. induction xs as [|x t IH]; cbn; [reflexivity|]. rewrite IH. reflexivity. Qed.

(* to_ct only adds / drops blank cells: the lifted configuration is the abstract one *)
Lemma to_ct_spec x nl nr c : to_ct x nl nr = Some c -> lift c = absMS0 x.
Proof.
  destruct x as [q d c' Ls Rs]; unfold to_ct, absMS0, absc0; cbn [nq nd nc nL nR].
  destruct d; cbn [bcl0 lc_cfg].
  - destruct (rev (dec c')) as [|s l0] eqn:Ed; [discriminate|].
    destruct (fit0 _ (l0 ++ flatL0 Ls) []) as [l'|] eqn:E1; [|discriminate].
    destruct (fit0 _ (flatR0 Rs) []) as [r'|] eqn:E2; [|discriminate].
    intros H; inversion H; subst; clear H.
    apply fit0_spec in E1, E2. cbn [lift lift_tape]. rewrite !lift_side_app, E1, E2.
    cbn [rev Str_app hd tl]. rewrite Str_app_assoc. reflexivity.
  - destruct (dec c') as [|s r0] eqn:Ed; [discriminate|].
    destruct (fit0 _ (flatL0 Ls) []) as [l'|] eqn:E1; [|discriminate].
    destruct (fit0 _ (r0 ++ flatR0 Rs) []) as [r'|] eqn:E2; [|discriminate].
    intros H; inversion H; subst; clear H.
    apply fit0_spec in E1, E2. cbn [lift lift_tape]. rewrite !lift_side_app, E1, E2.
    cbn [rev Str_app hd tl]. rewrite Str_app_assoc. reflexivity.
Qed.

(** ** The fast prefix *)

Definition prefix0 (tm:TM) (m k nl nr:N) : option (Q * ctape) :=
  match mrun0 (build_tabs0 tm) m MS0_start with
  | Some x =>
    match to_ct x nl nr with
    | Some c => iter_N (cstep_o tm) k c
    | None => None
    end
  | None => None
  end.

(* whatever m/k/nl/nr are, a configuration returned by prefix0 is reachable from c0 *)
Theorem prefix0_spec tm m k nl nr c :
  prefix0 tm m k nl nr = Some c -> exists n, c0 -[ tm ]->> n / lift c.
Proof.
  unfold prefix0. intros H.
  destruct (mrun0 (build_tabs0 tm) m MS0_start) as [x|] eqn:Ex; [|discriminate].
  assert (Hs : Inv0 tm c0 MS0_start)
    by (unfold Inv0; rewrite absMS0_start; apply evstep_refl).
  pose proof (mrun0_spec tm c0 m MS0_start x Hs Ex) as Hx. unfold Inv0 in Hx.
  destruct (to_ct x nl nr) as [c1|] eqn:Ec; [|discriminate].
  apply to_ct_spec in Ec. rewrite <- Ec in Hx.
  rewrite iter_N_nat in H. apply iter_cstep_spec in H.
  apply evstep_multistep. eapply evstep_trans; [exact Hx|].
  eapply without_counter. exact H.
Qed.
