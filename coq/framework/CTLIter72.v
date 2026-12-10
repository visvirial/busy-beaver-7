(* CTL/FAR deciders of busycoq's CTL.v (instance CTL72.v) with a fuel iterator that keeps the VM memory bounded.
   New file of this repository (not derived from busycoq); see coq/framework/README.md.

   busycoq's FAR_decide_nonhalt runs its closure step FAR_step with Eqb.N_iter_until, which recurses as
   Pos_iter_until f (Pos_iter_until f x T0) T0: every VM frame of that recursion keeps its argument state x alive
   until the inner call returns. The FAR state holds persistent arrays (PArray hash tables); while an old version is
   alive, every later update of the array is kept as a diff, so the memory of vm_compute grows with the total number
   of hash-table updates instead of with the size of the final state (a lemma with maxT 2e8 needed 9.7 GB).
   N_iter_cps below runs the same steps in the same order, but passes the state forward only in tail position
   (continuation-passing), so old versions become garbage. decide_nonhalt_cps computes the same boolean as
   CTL.v's decide_nonhalt for the three FAR constructors and is decide_nonhalt itself for the other ones; its
   soundness lemma decide_nonhalt_cps_spec reuses busycoq's own lemmas (FAR.init_WF, FAR.upd_spec, the inv_map
   lemmas), exactly as CTL.v's decide_nonhalt_spec does. *)
Require Import NArith ZArith Lia.
From BusyCoq Require Import CTL72.
From BusyCoq Require HashTable DHTM.

Open Scope N.

Fixpoint pos_iter_cps{S S':Type}(f:S->S+S')(T:positive)(x:S)(k:S->S+S'):S+S' :=
  match T with
  | xH => match f x with inl y => k y | inr r => inr r end
  | xO T0 => pos_iter_cps f T0 x (fun y => pos_iter_cps f T0 y k)
  | xI T0 => match f x with inl y => pos_iter_cps f T0 y (fun z => pos_iter_cps f T0 z k) | inr r => inr r end
  end.

Definition N_iter_cps{S S':Type}(f:S->S+S')(x:S)(T:N):S+S' :=
  match T with N0 => inl x | Npos T0 => pos_iter_cps f T0 x inl end.

Lemma pos_iter_cps_spec{S S':Type}(f:S->S+S')(P:S->Prop)(P':S'->Prop)
  (Hf: forall s, P s -> match f s with inl y => P y | inr r => P' r end):
  forall T x k (Q:S+S'->Prop), P x -> (forall y, P y -> Q (k y)) -> (forall r, P' r -> Q (inr r)) ->
  Q (pos_iter_cps f T x k).
Proof.
  induction T; intros x k Q Hx Hk Hr; cbn.
  - pose proof (Hf x Hx) as H. destruct (f x) as [y|r]; auto.
    apply IHT with (Q:=Q); auto. intros z Hz. apply IHT with (Q:=Q); auto.
  - apply IHT with (Q:=Q); auto. intros y Hy. apply IHT with (Q:=Q); auto.
  - pose proof (Hf x Hx) as H. destruct (f x) as [y|r]; auto.
Qed.

Lemma N_iter_cps_spec{S S':Type}(f:S->S+S')(P:S->Prop)(P':S'->Prop)
  (Hf: forall s, P s -> match f s with inl y => P y | inr r => P' r end) x T:
  P x -> match N_iter_cps f x T with inl y => P y | inr r => P' r end.
Proof.
  intro Hx. destruct T as [|T]; cbn; auto.
  apply (pos_iter_cps_spec f P P' Hf T x inl (fun v => match v with inl y => P y | inr r => P' r end)); auto.
Qed.

(* CTL.v's FAR_decide_nonhalt with N_iter_cps in place of N_iter_until *)
Module FARIter(K:HashTable.HashableType)(Ctx:DHTM.Ctx)(C:CTLCtx K Ctx).
Module F := FAR K Ctx C.
Definition decide_nonhalt(tm:F.TM.TM)(cfg:C.config_t)(maxS maxT T:N):bool :=
  match N_iter_cps (F.FAR_step tm)
          (F.init (Uint63.of_Z (Z.of_N maxS)) (Uint63.of_Z (Z.of_N maxT)), C.global_state_init cfg) T with
  | inr true => true
  | _ => false
  end.

Lemma decide_nonhalt_spec tm cfg maxS maxT T:
  decide_nonhalt tm cfg maxS maxT T = true -> ~F.TM.halts tm F.TM.c0.
Proof.
  unfold decide_nonhalt.
  assert (Hf: forall s:F.FAR_state_t*C.global_state_t, F.FAR_state_WF tm (fst s) ->
    match F.FAR_step tm s with inl y => F.FAR_state_WF tm (fst y)
    | inr b => if b then ~F.TM.halts tm F.TM.c0 else True end).
  { intros [x gs] Hx. unfold F.FAR_step.
    pose proof (F.upd_spec tm x gs Hx) as I1.
    destruct (F.upd tm x gs) as [[[x' gs']|[]]|]; trivial. }
  pose proof (N_iter_cps_spec (F.FAR_step tm) (fun s => F.FAR_state_WF tm (fst s))
    (fun b:bool => if b then ~F.TM.halts tm F.TM.c0 else True) Hf
    (F.init (Uint63.of_Z (Z.of_N maxS)) (Uint63.of_Z (Z.of_N maxT)), C.global_state_init cfg) T
    (F.init_WF tm _ _)) as H.
  destruct (N_iter_cps _ _ _) as [|[]]; congruence || auto.
Qed.
End FARIter.

Module FARI_RWL_mod := FARIter Ctx_RWL_mod.ListInt3Hash BlockTMFromDHTM.BlockTMCtx Ctx_RWL_mod.CTLCtx.
Module FARI_CPS_LRU := FARIter Ctx_CPS_LRU.List2IntHash BlockTMFromDHTM.BlockTMCtx Ctx_CPS_LRU.CTLCtx.
Module FARI_RNGS_mod_QSym := FARIter Ctx_RNGS_mod_QSym.ListInt113Hash
  TapeHistoryImpl.ListQSymTapeHistoryTMFromDHTM.TapeHistoryTMCtx Ctx_RNGS_mod_QSym.CTLCtx.

(* the FAR branches below are CTL.v's decide_nonhalt with FAR_x.FAR_decide_nonhalt replaced by
   FARI_x.decide_nonhalt (same arguments) *)
Definition decide_nonhalt_cps(tm:DHTMFromTM.TM.TM)(arg:DeciderParameter):bool :=
match arg with
| RWL_mod_FAR maxT maxS bsz bmaxT mnc mod_ len1 len2 =>
    let bsz := N.max 1 bsz in
    let tm1 := (BlockTMFromDHTM.map_TM (N.to_nat bsz) (bmaxT) tm) in
    let cfg :=
      {|
        Ctx_RWL_mod.CTLCtx.mnc := N_to_int mnc;
        Ctx_RWL_mod.CTLCtx.mod_ := N_to_int mod_;
        Ctx_RWL_mod.CTLCtx.len1 := N.to_nat len1;
        Ctx_RWL_mod.CTLCtx.len2 := N.to_nat len2;
        Ctx_RWL_mod.CTLCtx.maxS := N_to_int maxS;
        Ctx_RWL_mod.CTLCtx.is_s0 := fun ls => List.forallb (DHTMFromTM.TMCtx.sym_eqb DHTMFromTM.TMCtx.s0) ls;
      |} in
    FARI_RWL_mod.decide_nonhalt tm1 cfg maxS maxT maxT
| CPS_LRU_FAR maxT maxS bsz bmaxT len1 len2 len3 LRU_n =>
    let bsz := N.max 1 bsz in
    let tm1 := (BlockTMFromDHTM.map_TM (N.to_nat bsz) (bmaxT) tm) in
    let cfg :=
      {|
        Ctx_CPS_LRU.CTLCtx.len1 := N.to_nat len1;
        Ctx_CPS_LRU.CTLCtx.len2 := N.to_nat len2;
        Ctx_CPS_LRU.CTLCtx.len3 := N.to_nat len3;
        Ctx_CPS_LRU.CTLCtx.LRU_n := N.to_nat LRU_n;
        Ctx_CPS_LRU.CTLCtx.maxS := N_to_int maxS;
        Ctx_CPS_LRU.CTLCtx.is_s0 := fun ls => List.forallb (DHTMFromTM.TMCtx.sym_eqb DHTMFromTM.TMCtx.s0) ls;
      |} in
    FARI_CPS_LRU.decide_nonhalt tm1 cfg maxS maxT maxT
| RNGS_mod_QSym_FAR maxT maxS len1 len2 LRU_n mnc mod_ NG_n len_h bs_n =>
    let '(len1,len2,LRU_n):=(N.to_nat len1,N.to_nat len2,N.to_nat LRU_n) in
    let upd := TapeHistoryImpl.QSym_history_upd len1 len2 LRU_n in
    let tm1 := TapeHistoryImpl.ListQSymTapeHistoryTMFromDHTM.map_TM tm upd in
    let cfg :=
      {|
        Ctx_RNGS_mod_QSym.CTLCtx.mnc := N_to_int mnc;
        Ctx_RNGS_mod_QSym.CTLCtx.mod_ := N_to_int mod_;
        Ctx_RNGS_mod_QSym.CTLCtx.NG_n := N.to_nat NG_n;
        Ctx_RNGS_mod_QSym.CTLCtx.len_h := N.to_nat len_h;
        Ctx_RNGS_mod_QSym.CTLCtx.bs_n := N.to_nat bs_n;
        Ctx_RNGS_mod_QSym.CTLCtx.maxS := N_to_int maxS;
        Ctx_RNGS_mod_QSym.CTLCtx.is_s0 := fun ab => let (a,b) := ab in
          andb (DHTMFromTM.TMCtx.sym_eqb DHTMFromTM.TMCtx.s0 a) (Ctx_RNGS_mod_QSym.is_nil b);
      |} in
    FARI_RNGS_mod_QSym.decide_nonhalt tm1 cfg maxS maxT maxT
| _ => decide_nonhalt tm arg
end.

Lemma decide_nonhalt_cps_spec tm arg:
  decide_nonhalt_cps tm arg = true ->
  ~DHTMFromTM.TM.halts' tm DHTMFromTM.TM.c0.
Proof.
  unfold decide_nonhalt_cps.
  intros H.
  destruct arg; try (apply (decide_nonhalt_spec _ _ H)).
  - apply DHTMFromTM.map_nonhalt.
    rewrite <-DHTMFromTM.DHTM.halts_halts'.
    epose proof (FARI_RWL_mod.decide_nonhalt_spec _ _ _ _ _ H) as H1.
    rewrite DHTMFromTM.DHTM.halts_halts'.
    rewrite FARI_RWL_mod.F.TM.halts_halts' in H1.
    eapply BlockTMFromDHTM.inv_map_nonhalt_c0.
    2: apply H1.
    lia.
  - apply DHTMFromTM.map_nonhalt.
    rewrite <-DHTMFromTM.DHTM.halts_halts'.
    epose proof (FARI_CPS_LRU.decide_nonhalt_spec _ _ _ _ _ H) as H1.
    rewrite DHTMFromTM.DHTM.halts_halts'.
    rewrite FARI_CPS_LRU.F.TM.halts_halts' in H1.
    eapply BlockTMFromDHTM.inv_map_nonhalt_c0.
    2: apply H1.
    lia.
  - apply DHTMFromTM.map_nonhalt.
    rewrite <-DHTMFromTM.DHTM.halts_halts'.
    epose proof (FARI_RNGS_mod_QSym.decide_nonhalt_spec _ _ _ _ _ H) as H1.
    rewrite DHTMFromTM.DHTM.halts_halts'.
    rewrite FARI_RNGS_mod_QSym.F.TM.halts_halts' in H1.
    eapply TapeHistoryImpl.ListQSymTapeHistoryTMFromDHTM.inv_map_nonhalt_c0.
    apply H1.
Qed.
