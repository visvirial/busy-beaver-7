(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/TM.v and TC.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). The mirror lemmas follow busycoq verify/Flip.v. See coq/framework/README.md. *)
(* BPTC.v -- translated-cycler period check with chunked macro steps.

   After [reach] (BP.v) has produced busycoq's configuration bc_T at iteration T, the period check
   of busycoq (TC_state.check_TC: 2P list steps) is replaced by:
     pass 1 (bookkeeping only, unverified): run P steps with macro steps from bc_T and measure m,
            the number of cells to the left of the head that are visited during the period;
     pass 2 (proven): C t := (s, (LLt *> t, h, RR *> const 0)) with LLt = the m cells left of the head
            and t an ARBITRARY stream; run exactly P steps from C t with macro steps, never touching t,
            and check that the result is C (w *> t) for a list w.  Then C t ->+ C (w *> t) for all t,
            so C t0 (the configuration at time T) never halts.
   Only translations to the right are handled directly; translations to the left are reduced to that
   case by mirroring the machine (fflip, proven below without functional extensionality).
   If P is small, or the chunked check fails, busycoq's own check_TC (with the period list taken from
   the certificate) is used as a fallback; the decider is the disjunction of two sound checks. *)
From Coq Require Import List Lia. Import ListNotations.
Require Import NArith ZArith.
Require Uint63.
From Coq Require Import PrimInt63.
From BusyCoq Require Import Individual72.
From BusyCoq Require Import TC72.
From BusyCoq Require Import HashTable Eqb.
From BusyCoq Require Import Chunk BP.
Set Default Goal Selector "!".
Local Open Scope list_scope.

Local Notation "a +! b" := (PrimInt63.add a b) (at level 50, left associativity).
Local Notation isub := PrimInt63.sub.
Local Notation "a *! b" := (PrimInt63.mul a b) (at level 40, left associativity).
Local Notation "a <! b" := (PrimInt63.ltb a b) (at level 70).
Local Notation int := PrimInt63.int.

(** ** Mirroring (for translations to the left) *)

Definition fflip_dir (d : dir) := match d with L => R | R => L end.
Definition fflip (tm : TM) : TM := fun qs =>
  match tm qs with
  | Some (s, d, q) => Some (s, fflip_dir d, q)
  | None => None
  end.
Definition fflip_conf (c : Q * tape) : Q * tape :=
  match c with (q, (l, s, r)) => (q, (r, s, l)) end.

Lemma fflip_step tm c c' : c -[ tm ]-> c' -> fflip_conf c -[ fflip tm ]-> fflip_conf c'.
Proof.
  intros H. inversion H as [q q' s s' l r E|q q' s s' l r E]; subst.
  - apply step_right. unfold fflip. rewrite E. reflexivity.
  - apply step_left. unfold fflip. rewrite E. reflexivity.
Qed.

Lemma fflip_multistep tm n c c' : c -[ tm ]->> n / c' -> fflip_conf c -[ fflip tm ]->> n / fflip_conf c'.
Proof.
  intros H. induction H as [c|n c c1 c2 H1 H2 IH].
  - constructor.
  - econstructor; [apply fflip_step; exact H1|exact IH].
Qed.

Lemma fflip_halts tm : halts tm c0 -> halts (fflip tm) c0.
Proof.
  intros [n [[q [[l s] r]] [Hx Hh]]].
  exists n, (q, (r, s, l)). split.
  - change c0 with (fflip_conf c0). apply (fflip_multistep tm n c0 (q, (l, s, r)) Hx).
  - cbn in *. unfold fflip. rewrite Hh. reflexivity.
Qed.

Lemma fflip_nonhalt tm : ~halts (fflip tm) c0 -> ~halts tm c0.
Proof. intros H Hh. apply H, fflip_halts, Hh. Qed.

(** ** Generic iteration with short-circuit *)

Fixpoint pit {A B} (f:A -> A + B) (p:positive) (x:A) : A + B :=
  match p with
  | xH => f x
  | xO p' => match pit f p' x with inl y => pit f p' y | inr b => inr b end
  | xI p' =>
    match f x with
    | inl y => match pit f p' y with inl z => pit f p' z | inr b => inr b end
    | inr b => inr b
    end
  end.

Lemma pit_spec {A B} (f:A -> A + B) (PA:A -> Prop) (PB:B -> Prop) :
  (forall a, PA a -> match f a with inl a' => PA a' | inr b => PB b end) ->
  forall p x, PA x -> match pit f p x with inl a => PA a | inr b => PB b end.
Proof.
  intros Hf p. induction p as [p IH|p IH|]; intros x Hx; cbn [pit].
  - pose proof (Hf x Hx) as H1. destruct (f x) as [y|b]; [|exact H1].
    pose proof (IH y H1) as H2. destruct (pit f p y) as [z|b]; [|exact H2].
    exact (IH z H2).
  - pose proof (IH x Hx) as H1. destruct (pit f p x) as [y|b]; [|exact H1].
    exact (IH y H1).
  - exact (Hf x Hx).
Qed.

(** ** List helpers *)

Fixpoint take_pad (n:nat) (xs:list Sym) : list Sym :=
  match n with
  | O => []
  | S n' => match xs with [] => s0 :: take_pad n' [] | x::t => x :: take_pad n' t end
  end.

Lemma take_pad_spec n xs : take_pad n xs *> (skipn n xs *> const s0) = xs *> const s0.
Proof.
  revert xs; induction n as [|n IH]; intros [|x t]; cbn [take_pad skipn Str_app]; try reflexivity.
  - specialize (IH []). rewrite skipn_nil in IH. cbn [Str_app] in IH. rewrite IH.
    symmetry. apply const_unfold.
  - f_equal. apply IH.
Qed.



Fixpoint prefix (a b:list Sym) : option (list Sym) :=
  match a, b with
  | [], _ => Some b
  | x::a', y::b' => if sym_eqb x y then prefix a' b' else None
  | _::_, [] => None
  end.

Lemma prefix_spec a b w : prefix a b = Some w -> b = a ++ w.
Proof.
  revert b; induction a as [|x a IH]; intros [|y b] H; cbn in H; try discriminate.
  - inversion H; reflexivity.
  - inversion H; reflexivity.
  - destruct (sym_eqb_spec x y); [|discriminate]. subst. cbn. f_equal. apply IH, H.
Qed.

(* chunks of a left side, nearest cell first, exact (no padding) *)
Fixpoint chunksL (n:nat) (xs:list Sym) : option (list ch) :=
  match xs with
  | [] => Some []
  | _ :: _ =>
    match n with
    | O => None
    | S n' =>
      let b := rev (firstn Kn xs) in
      let c := enc b in
      if sym_list_eqb (dec c) b then
        match chunksL n' (skipn Kn xs) with Some cs => Some (c::cs) | None => None end
      else None
    end
  end.

Lemma chunksL_spec n xs cs : chunksL n xs = Some cs -> flatL cs = xs.
Proof.
  revert xs cs; induction n as [|n IH]; intros xs cs H; destruct xs as [|x xs']; cbn [chunksL] in H;
    try (inversion H; reflexivity); try discriminate.
  match type of H with (if ?b then _ else _) = _ => destruct b eqn:Eb end; [|discriminate].
  apply sym_list_eqb_spec in Eb.
  destruct (chunksL n (skipn Kn (x::xs'))) as [cs'|] eqn:E; [|discriminate].
  inversion H; subst; clear H.
  apply IH in E.
  transitivity (rev (dec (enc (rev (firstn Kn (x::xs'))))) ++ flatL cs'); [reflexivity|].
  rewrite E, Eb, rev_involutive. apply firstn_skipn.
Qed.

(* chunks of a right side, nearest cell first, padded with blanks *)
Fixpoint chunksR (n:nat) (xs:list Sym) : option (list ch) :=
  match xs with
  | [] => Some []
  | _ :: _ =>
    match n with
    | O => None
    | S n' =>
      let b := take_pad Kn xs in
      let c := enc b in
      if sym_list_eqb (dec c) b then
        match chunksR n' (skipn Kn xs) with Some cs => Some (c::cs) | None => None end
      else None
    end
  end.

Lemma chunksR_spec n xs cs : chunksR n xs = Some cs -> flatR cs *> const s0 = xs *> const s0.
Proof.
  revert xs cs; induction n as [|n IH]; intros xs cs H; destruct xs as [|x xs']; cbn [chunksR] in H;
    try (inversion H; reflexivity); try discriminate.
  match type of H with (if ?b then _ else _) = _ => destruct b eqn:Eb end; [|discriminate].
  apply sym_list_eqb_spec in Eb.
  destruct (chunksR n (skipn Kn (x::xs'))) as [cs'|] eqn:E; [|discriminate].
  inversion H; subst; clear H.
  apply IH in E.
  transitivity (@Str_app Sym (dec (enc (take_pad Kn (x::xs'))) ++ flatR cs') (const s0)); [reflexivity|].
  rewrite Str_app_assoc, E, Eb. apply take_pad_spec.
Qed.

(** ** Configurations with an arbitrary left/right remainder *)

Definition absG (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) (XL XR:side) : Q * tape :=
  BoundedConfig.to_config (bcl q d c) (flatL Ls *> XL) (flatR Rs *> XR).

Lemma gexit_R q c c2 Ls Rs' XL XR :
  BoundedConfig.to_config (exitc q R c) (flatL Ls *> XL) (flatR (c2::Rs') *> XR)
  = absG q R c2 (c::Ls) Rs' XL XR.
Proof.
  unfold absG, flatL, flatR. cbn [exitc bcl BoundedConfig.to_config flat_map].
  rewrite !Str_app_assoc. reflexivity.
Qed.

Lemma gexit_R0 q c Ls XL :
  BoundedConfig.to_config (exitc q R c) (flatL Ls *> XL) (flatR [] *> const s0)
  = absG q R czero (c::Ls) [] XL (const s0).
Proof.
  unfold absG, flatL, flatR. cbn [exitc bcl BoundedConfig.to_config flat_map Str_app].
  rewrite !Str_app_assoc, const_zero_chunk. reflexivity.
Qed.

Lemma gexit_L q c c2 Ls' Rs XL XR :
  BoundedConfig.to_config (exitc q L c) (flatL (c2::Ls') *> XL) (flatR Rs *> XR)
  = absG q L c2 Ls' (c::Rs) XL XR.
Proof.
  unfold absG, flatL, flatR. cbn [exitc bcl BoundedConfig.to_config flat_map].
  rewrite !Str_app_assoc. reflexivity.
Qed.

(* the same configuration as a busycoq list configuration *)
Definition to_list (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) : BoundedConfig.T :=
  match d with
  | R => BoundedConfig.Build_T (flatL Ls) (dec c ++ flatR Rs) q R
  | L => BoundedConfig.Build_T (flatR Rs) (rev (dec c) ++ flatL Ls) q L
  end.

Lemma to_list_spec q d c Ls Rs XL XR :
  BoundedConfig.to_config (to_list q d c Ls Rs) XL XR = absG q d c Ls Rs XL XR.
Proof.
  unfold to_list, absG. destruct d; cbn [bcl BoundedConfig.to_config Str_app];
    rewrite !Str_app_assoc; reflexivity.
Qed.

(** ** Pass 2: bounded macro loop (left remainder unknown, right remainder blank) *)

Record BS : Type := mkBS { bq : Q; bd : dir; bcc : ch; bL : list ch; bR : list ch; bns : int }.

(* invariant: ns < P.  Stops (inr (Some _)) before a macro step that would reach P steps. *)
Fixpoint bloop (tb:tabs) (P:int) (fuel:nat) (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) (ns:int)
  {struct fuel} : BS + option BS :=
  match fuel with
  | O => inl (mkBS q d c Ls Rs ns)
  | S f =>
    match tget tb q d c with
    | ENone => inr None
    | Ent q' c' d' st _ _ =>
      let ns' := ns +! st in
      if ns' <! P then
        match d' with
        | R =>
          match Rs with
          | [] => bloop tb P f q' R czero (c'::Ls) [] ns'
          | c2::Rs' => bloop tb P f q' R c2 (c'::Ls) Rs' ns'
          end
        | L =>
          match Ls with
          | [] => inr None
          | c2::Ls' => bloop tb P f q' L c2 Ls' (c'::Rs) ns'
          end
        end
      else inr (Some (mkBS q d c Ls Rs ns))
    end
  end.

Definition bloopI := Eval cbv beta delta [bloop tget lookup] in bloop.
Lemma bloopI_eq : bloopI = bloop.
Proof. reflexivity. Qed.

Definition brun (tb:tabs) (P:int) (K:nat) (x:BS) : BS + option BS :=
  let (q,d,c,Ls,Rs,ns) := x in bloopI tb P K q d c Ls Rs ns.

Section Bounded.
Variable tm : TM.
Variable C : side -> Q * tape.
Let tb := build_tabs tm.
Definition InvB (x:BS) := forall t, C t -[ tm ]->* absG (bq x) (bd x) (bcc x) (bL x) (bR x) t (const s0).
Definition InvBo (x:option BS) := match x with Some y => InvB y | None => True end.

Lemma bloop_spec P fuel q d c Ls Rs ns :
  InvB (mkBS q d c Ls Rs ns) ->
  match bloop tb P fuel q d c Ls Rs ns with inl y => InvB y | inr y => InvBo y end.
Proof.
  revert q d c Ls Rs ns.
  induction fuel as [|f IH]; intros q d c Ls Rs ns H; cbn [bloop]; [exact H|].
  pose proof (tget_build tm q d c) as Eg. fold tb in Eg.
  destruct (tget tb q d c) as [q' c' d' st lo hi|] eqn:Et; [|exact I].
  pose proof (mkent_spec tm FUEL q d c q' c' d' st lo hi (eq_sym Eg)) as Hm.
  match goal with |- match (if ?b then _ else _) with _ => _ end => destruct b end; [|exact H].
  unfold InvB in H; cbn [bq bd bcc bL bR] in H.
  destruct d'.
  - destruct Ls as [|c2 Ls']; [exact I|].
    apply IH. intros t. cbn [bq bd bcc bL bR]. eapply evstep_trans; [apply H|].
    rewrite <- gexit_L. apply Hm.
  - destruct Rs as [|c2 Rs']; apply IH; intros t; cbn [bq bd bcc bL bR];
      eapply evstep_trans; try apply H.
    + rewrite <- gexit_R0. apply Hm.
    + rewrite <- gexit_R. apply Hm.
Qed.

Lemma brun_spec P K x : InvB x -> match brun tb P K x with inl y => InvB y | inr y => InvBo y end.
Proof. destruct x; unfold brun; rewrite bloopI_eq; apply bloop_spec. Qed.
End Bounded.

(** ** Pass 1 (bookkeeping only): leftmost cell visited during P steps *)

Fixpoint dloop (tb:tabs) (P:int) (fuel:nat) (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) (ns hc mn:int)
  {struct fuel} : MS + MS :=
  match fuel with
  | O => inl (mkMS q d c Ls Rs ns hc mn 0)
  | S f =>
    match tget tb q d c with
    | ENone => inr (mkMS q d c Ls Rs ns hc 0 0)
    | Ent q' c' d' st lo _ =>
      let ns' := ns +! st in
      if ns' <! P then
        let a := hc *! KI +! lo in
        let mn' := if a <! mn then a else mn in
        match d' with
        | R =>
          match Rs with
          | [] => dloop tb P f q' R czero (c'::Ls) [] ns' (hc +! 1) mn'
          | c2::Rs' => dloop tb P f q' R c2 (c'::Ls) Rs' ns' (hc +! 1) mn'
          end
        | L =>
          match Ls with
          | [] => dloop tb P f q' L czero [] (c'::Rs) ns' (isub hc 1) mn'
          | c2::Ls' => dloop tb P f q' L c2 Ls' (c'::Rs) ns' (isub hc 1) mn'
          end
        end
      else inr (mkMS q d c Ls Rs ns hc mn 0)
    end
  end.

Definition dloopI := Eval cbv beta delta [dloop tget lookup] in dloop.

Definition drun (tb:tabs) (P:int) (K:nat) (x:MS) : MS + MS :=
  let (q,d,c,Ls,Rs,ns,hc,mn,_) := x in dloopI tb P K q d c Ls Rs ns hc mn.

Fixpoint ltrack (tm:TM) (x:BoundedConfig.T) (n:nat) (pos mn:int) : int :=
  match n with
  | O => mn
  | S n' =>
    match BoundedConfig.step tm x with
    | None => mn
    | Some (x', _) =>
      let pos' := match BoundedConfig.sgn x' with R => pos +! 1 | L => isub pos 1 end in
      ltrack tm x' n' pos' (if pos' <! mn then pos' else mn)
    end
  end.

(* chunk a side without checks (pass 1 only) *)
Fixpoint rawchunks (n:nat) (xs:list Sym) (lft:bool) : list ch :=
  match xs with
  | [] => []
  | _ :: _ =>
    match n with
    | O => []
    | S n' =>
      let b := take_pad Kn xs in
      enc (if lft then rev b else b) :: rawchunks n' (skipn Kn xs) lft
    end
  end.

Definition canon0 (x:BoundedConfig.T) : list Sym * Sym * list Sym :=
  let (l,r,s,sg) := x in
  match sg with
  | R => match r with [] => (l, s0, []) | h::rr => (l, h, rr) end
  | L => match r with [] => ([], s0, l) | h::ll => (ll, h, l) end
  end.

Lemma canon0_spec x LL h RR : canon0 x = (LL, h, RR) ->
  BoundedConfig.to_config x (const s0) (const s0) = (BoundedConfig.s x, (LL *> const s0, h, RR *> const s0)).
Proof.
  destruct x as [l r s sg]. destruct sg, r as [|h' r']; cbn; intros H; inversion H; subst; reflexivity.
Qed.

Definition canonE (x:BoundedConfig.T) : option (list Sym * Sym * list Sym) :=
  let (l,r,s,sg) := x in
  match sg with
  | R => match r with [] => Some (l, s0, []) | h::rr => Some (l, h, rr) end
  | L => match r with [] => None | h::ll => Some (ll, h, l) end
  end.

Lemma canonE_spec x Al h Bl t : canonE x = Some (Al, h, Bl) ->
  BoundedConfig.to_config x t (const s0) = (BoundedConfig.s x, (Al *> t, h, Bl *> const s0)).
Proof.
  destruct x as [l r s sg]. destruct sg, r as [|h' r']; cbn; intros H; inversion H; subst; reflexivity.
Qed.

Definition MAXM : int := 1048576.

Definition pos_of_int (x:int) : positive :=
  match Uint.to_N x with N0 => 1%positive | Npos p => p end.

(* pass 1: number of cells left of the head visited during P steps from (LL, h, RR) *)
Definition depth (tm:TM) (tb:tabs) (s:Q) (LL:list Sym) (h:Sym) (RR:list Sym) (P:int) : int :=
  let hr := h :: RR in
  let c := enc (take_pad Kn hr) in
  let Rs := rawchunks (List.length hr) (skipn Kn hr) false in
  let Ls := rawchunks (List.length LL) LL true in
  let h0 := HC0 *! KI in
  match pit (drun tb P KLOOP) (pos_of_int P) (mkMS s R c Ls Rs 0 HC0 h0 0) with
  | inl _ => MAXM
  | inr (mkMS q d c Ls Rs ns hc mn _) =>
    if mn <! 1 then MAXM else
    let pos := hc *! KI +! (match d with R => 0 | L => isub KI 1 end) in
    let mn' := ltrack tm (to_list q d c Ls Rs) (to_nat_int (isub P ns)) pos (if pos <! mn then pos else mn) in
    isub h0 mn'
  end.

(** ** Pass 2 and the period check *)

Lemma cside_eqb_spec' x y : cside_eqb x y = true -> @Str_app Sym x (const s0) = @Str_app Sym y (const s0).
Proof. apply cside_eqb_spec. Qed.

Definition tcR (tm:TM) (P:int) (bcT:BoundedConfig.T) : bool :=
  let tb := build_tabs tm in
  let s := BoundedConfig.s bcT in
  let '(LL, h, RR) := canon0 bcT in
  let m := depth tm tb s LL h RR P in
  if MAXM <! m then false else
  let mn := to_nat_int m in
  let LLt := take_pad mn LL in
  let o := Nat.modulo mn Kn in
  let x0 := BoundedConfig.Build_T (firstn o LLt) (h :: take_pad (Kn - 1 - o) RR) s R in
  match chunksL mn (skipn o LLt), chunksR (List.length RR) (skipn (Kn - 1 - o) RR) with
  | Some Ls0, Some Rs0 =>
    match lrun tm x0 FUEL 0 0 0 0 with
    | None => false
    | Some (x1, st1, _, _) =>
      if st1 <! P then
        let ys := BoundedConfig.l x1 in
        let q1 := BoundedConfig.s x1 in
        let d1 := BoundedConfig.sgn x1 in
        let cl := match d1 with R => rev ys | L => ys end in
        let c1 := enc cl in
        if sym_list_eqb (dec c1) cl then
          let start :=
            match d1 with
            | R => match Rs0 with
                   | [] => Some (mkBS q1 R czero (c1::Ls0) [] st1)
                   | c2::Rs' => Some (mkBS q1 R c2 (c1::Ls0) Rs' st1)
                   end
            | L => match Ls0 with
                   | [] => None
                   | c2::Ls' => Some (mkBS q1 L c2 Ls' (c1::Rs0) st1)
                   end
            end in
          match start with
          | None => false
          | Some b1 =>
            match pit (brun tb P KLOOP) (pos_of_int P) b1 with
            | inr (Some y) =>
              match BoundedConfig.progress tm (to_list (bq y) (bd y) (bcc y) (bL y) (bR y))
                      (Uint.to_N (isub P (bns y))) with
              | inl x2 =>
                match canonE x2 with
                | Some (Al, h2, Bl) =>
                  if q_eqb (BoundedConfig.s x2) s then
                    if sym_eqb h2 h then
                      match prefix LLt Al with
                      | Some _ => cside_eqb Bl RR
                      | None => false
                      end
                    else false
                  else false
                | None => false
                end
              | inr _ => false
              end
            | _ => false
            end
          end
        else false
      else false
    end
  | _, _ => false
  end.

Lemma tcR_spec tm P bcT :
  tcR tm P bcT = true -> ~halts tm (BoundedConfig.to_config bcT (const s0) (const s0)).
Proof.
  unfold tcR.
  destruct (canon0 bcT) as [[LL h] RR] eqn:Ec.
  apply canon0_spec in Ec. rewrite Ec. clear Ec.
  set (s := BoundedConfig.s bcT). cbv zeta.
  set (m := depth tm (build_tabs tm) s LL h RR P).
  destruct (MAXM <! m); [discriminate|].
  set (mn := to_nat_int m). set (o := Nat.modulo mn Kn).
  set (LLt := take_pad mn LL).
  set (C := fun t:side => (s, (LLt *> t, h, RR *> const s0)) : Q * tape).
  destruct (chunksL mn (skipn o LLt)) as [Ls0|] eqn:E1; [|discriminate].
  destruct (chunksR (List.length RR) (skipn (Kn - 1 - o) RR)) as [Rs0|] eqn:E2; [|discriminate].
  apply chunksL_spec in E1. apply chunksR_spec in E2.
  set (x0 := BoundedConfig.Build_T (firstn o LLt) (h :: take_pad (Kn - 1 - o) RR) s R).
  assert (HC : forall t, BoundedConfig.to_config x0 (flatL Ls0 *> t) (flatR Rs0 *> const s0) = C t).
  { intros t. unfold x0, C. cbn [BoundedConfig.to_config Str_app].
    rewrite E1, E2, take_pad_spec, <- Str_app_assoc, firstn_skipn. reflexivity. }
  destruct (lrun tm x0 FUEL 0 0 0 0) as [[[[x1 st1] lo1] hi1]|] eqn:E3; [|discriminate].
  apply lrun_spec in E3. destruct E3 as [Er1 Hx1].
  destruct (st1 <! P); [|discriminate].
  destruct x1 as [ys r1 q1 d1]. cbn [BoundedConfig.l BoundedConfig.s BoundedConfig.sgn BoundedConfig.r] in *.
  subst r1.
  match goal with |- (if sym_list_eqb (dec ?c) ?l then _ else _) = true -> _ =>
    destruct (sym_list_eqb (dec c) l) eqn:E4; [|discriminate] end.
  apply sym_list_eqb_spec in E4.
  set (c1 := enc (match d1 with R => rev ys | L => ys end)) in *.
  assert (Hx1' : forall XL XR, BoundedConfig.to_config (BoundedConfig.Build_T ys [] q1 d1) XL XR
                               = BoundedConfig.to_config (exitc q1 d1 c1) XL XR).
  { intros XL XR. unfold c1. clear -E4. destruct d1; cbv beta iota in E4 |- *; cbn [exitc];
    rewrite E4; [|rewrite rev_involutive]; reflexivity. }
  match goal with |- match ?st with Some _ => _ | None => _ end = true -> _ =>
    assert (Hst : match st with Some b => InvB tm C b | None => True end) end.
  { destruct d1.
    - destruct Ls0 as [|c2 Ls']; [exact I|].
      intros t. cbn [bq bd bcc bL bR]. rewrite <- HC.
      eapply evstep_trans; [apply Hx1|]. rewrite Hx1', gexit_L. apply evstep_refl.
    - destruct Rs0 as [|c2 Rs']; intros t; cbn [bq bd bcc bL bR]; rewrite <- HC;
        (eapply evstep_trans; [apply Hx1|]); rewrite Hx1'.
      + rewrite gexit_R0. apply evstep_refl.
      + rewrite gexit_R. apply evstep_refl. }
  match goal with |- match ?st with Some _ => _ | None => _ end = true -> _ =>
    destruct st as [b1|]; [|discriminate] end.
  pose proof (pit_spec (brun (build_tabs tm) P KLOOP) (InvB tm C) (InvBo tm C)
                (fun a Ha => brun_spec tm C P KLOOP a Ha) (pos_of_int P) b1 Hst) as Hp.
  destruct (pit (brun (build_tabs tm) P KLOOP) (pos_of_int P) b1) as [|[y|]]; try discriminate.
  cbn [InvBo] in Hp.
  pose proof (BoundedConfig_progress_spec tm (to_list (bq y) (bd y) (bcc y) (bL y) (bR y))
                (Uint.to_N (isub P (bns y)))) as Hg.
  destruct (BoundedConfig.progress _ _ _) as [x2|]; [|discriminate].
  destruct (canonE x2) as [[[Al h2] Bl]|] eqn:E5; [|discriminate].
  destruct (q_eqb_spec (BoundedConfig.s x2) s); [|discriminate].
  destruct (sym_eqb_spec h2 h); [|discriminate].
  destruct (prefix LLt Al) as [w|] eqn:E6; [|discriminate].
  intros E7. apply cside_eqb_spec' in E7. apply prefix_spec in E6. subst h2 Al.
  assert (Hstep : forall t, C t -[ tm ]->+ C (w *> t)).
  { intros t. eapply evstep_progress_trans; [apply (Hp t)|].
    rewrite <- to_list_spec. eapply progress_evstep_trans; [apply Hg|].
    rewrite (canonE_spec x2 _ _ _ t E5), e.
    unfold C. rewrite E7, Str_app_assoc. apply evstep_refl. }
  replace (s, (LL *> const s0, h, RR *> const s0)) with (C (skipn mn LL *> const s0)).
  2:{ unfold C, LLt. rewrite take_pad_spec. reflexivity. }
  apply progress_nonhalt_simple. intros t. exists (w *> t). apply Hstep.
Qed.

(** ** Front end *)

Definition PMIN : int := 4096.

(* fb = false disables busycoq's check_TC as fallback for P > PMIN (used only to measure how often
   the chunked check succeeds on its own); the certificates use fb = true *)
Definition bpRx (tm:TM) (T P:N) (d:nat) (fb:bool) : bool :=
  match reach tm T with
  | None => false
  | Some y =>
    if (if PMIN <! N_to_int P then tcR tm (N_to_int P) (TC_state.bc y) else false) then true
    else if (if PMIN <! N_to_int P then fb else true) then
      TC_state.check_TC tm (TC_state.Build_T (TC_state.bc y) 0 HashConcat.hv1 (hs_syn P d R))
    else false
  end.

Lemma bpRx_spec tm T P d fb : bpRx tm T P d fb = true -> ~halts tm c0.
Proof.
  unfold bpRx. pose proof (reach_spec tm T) as Hr.
  destruct (reach tm T) as [y|]; [|discriminate].
  destruct (Hr y eq_refl) as [n Hw].
  destruct (if PMIN <! N_to_int P then _ else false) eqn:E.
  - intros _. destruct (PMIN <! N_to_int P); [|discriminate].
    apply tcR_spec in E. inversion Hw; subst.
    eapply multistep_nonhalt; [eapply without_counter; eassumption|]. exact E.
  - destruct (if PMIN <! N_to_int P then fb else true); [|discriminate].
    intros H.
    assert (Hw' : TC_state_WF tm (TC_state.Build_T (TC_state.bc y) 0 HashConcat.hv1 (hs_syn P d R)) n).
    { inversion Hw; subst. constructor. assumption. }
    pose proof (TC_state_check_TC_spec tm _ n Hw') as Hc.
    rewrite H in Hc. exact Hc.
Qed.

Definition bp_TC2x (tm:TM) (T P:N) (d:nat) (sg:dir) (fb:bool) : bool :=
  match sg with
  | R => bpRx tm T P d fb
  | L => bpRx (fflip tm) T P d fb
  end.

Theorem bp_TC2x_spec tm T P d sg fb : bp_TC2x tm T P d sg fb = true -> ~halts tm c0.
Proof.
  destruct sg; cbn [bp_TC2x]; intros H.
  - apply fflip_nonhalt. exact (bpRx_spec _ _ _ _ _ H).
  - exact (bpRx_spec _ _ _ _ _ H).
Qed.

Definition bp_TC2 (tm:TM) (T P:N) (d:nat) (sg:dir) : bool := bp_TC2x tm T P d sg true.

Theorem bp_TC2_spec tm T P d sg : bp_TC2 tm T P d sg = true -> ~halts tm c0.
Proof. apply bp_TC2x_spec. Qed.

(** ** Cyclers: the same period check with translation 0, busycoq's find_cycle as fallback *)

Definition CYCAP : N := 100000.

Definition bp_CY2 (tm:TM) (T P n0:N) : bool :=
  match reachG tm T (fun n => N.min n CYCAP) with
  | None => false
  | Some y =>
    if (if PMIN <! N_to_int P then tcR tm (N_to_int P) (TC_state.bc y) else false) then true
    else BoundedConfig.find_cycle tm (TC_state.bc y) (N.to_nat n0)
  end.

Theorem bp_CY2_spec tm T P n0 : bp_CY2 tm T P n0 = true -> ~halts tm c0.
Proof.
  unfold bp_CY2. pose proof (reachG_spec tm T (fun n => N.min n CYCAP)) as Hr.
  destruct (reachG tm T _) as [y|]; [|discriminate].
  destruct (Hr y eq_refl) as [n Hw]. inversion Hw; subst.
  destruct (if PMIN <! N_to_int P then _ else false) eqn:E.
  - intros _. destruct (PMIN <! N_to_int P); [|discriminate].
    apply tcR_spec in E.
    eapply multistep_nonhalt; [eapply without_counter; eassumption|]. exact E.
  - intros Hf.
    pose proof (find_cycle_spec tm bc (N.to_nat n0)) as Hc. cbn [TC_state.bc] in Hf. rewrite Hf in Hc.
    eapply multistep_nonhalt; [eapply without_counter; eassumption|].
    apply Hc.
Qed.
