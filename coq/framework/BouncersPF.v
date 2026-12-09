(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/Bouncers.v and TM.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). Bouncer checker with the chunked n0 prefix, see coq/framework/README.md. *)
(* BouncersPF.v -- the tabulated 7-state bouncer checker (BouncersVMT72.verify_bouncer_t72) with
   its concrete n0 prefix replaced by the chunked fast-forward of ChunkRun.v (plan A).

   [verify_bouncer_pf] is [verify_bouncer_t] where [iter_N (cstep_o tm) n0 starting] is replaced
   by [prefix0 tm m k nl nr]: m chunk macro steps, conversion to a ctape with exactly nl / nr
   cells left / right of the head, then k ordinary [cstep_o] steps.  The rest of the check
   (split, symbolic run of n1 steps with shift rules, subsumption) is unchanged.

   Soundness: [verify_bouncer_lv_correct] uses the prefix only through
   [lift starting -[ tm ]->> N.to_nat n0 / lift c'] (the [skip_halts] step); [prefix0_spec]
   provides [c0 -[ tm ]->> n / lift c'] for some n, whatever m/k/nl/nr are, so the proof below
   is that proof with this fact plugged in.  The final statement uses Individual72's
   [halts]/[c0] like [BouncersT72I.verify_bouncer_t72i_correct].
   No axioms (Print Assumptions: Closed under the global context). *)
From Coq Require Import Lists.List. Import ListNotations.
From Coq Require Import Lia PArith.PArith NArith.NArith.
From BusyCoq Require Import BouncersVMT72.
From BusyCoq Require Import ChunkRun.
From BusyCoq Require BouncersT72I.
Set Default Goal Selector "!".

Local Hint Constructors matches : core.
Local Hint Resolve match_map match_map_firstn match_repeat_firstn
  match_repeat_more repeat_empty match_map_app : core.

Definition verify_bouncer_pf (tm ftm : TM) (m k nl nr n1 : N)
    (split : list (N * N)) (shifts : list (N * N)) : bool :=
  match prefix0 tm m k nl nr with
  | Some (q, ([], s, r)) =>
    if eqb_sym s s0 then
      let t0 := split_tape_o (np split) r in
      match iter_N (sstep_t tm ftm) n1 (q, (L, [], t0), shifts) with
      | Some (q', (L, [], t1), _) =>
        if eqb_q q q' then
          if subsumes_o (S (length t1 + length t0)) t1 t0 then
            match n1 with
            | N0 => false
            | Npos _ => true
            end
          else false
        else false
      | _ => false
      end
    else false
  | _ => false
  end.

Lemma verify_bouncer_pf_correct : forall tm ftm, tm_eq ftm (flip tm) ->
  forall m k nl nr n1 split shifts,
  verify_bouncer_pf tm ftm m k nl nr n1 split shifts = true ->
  ~ halts tm c0.
Proof.
  introv Hf H. unfold verify_bouncer_pf in H.
  destruct (prefix0 tm m k nl nr) as [c' |] eqn:Hc'; try discriminate.
  apply prefix0_spec in Hc'. destruct Hc' as [n0 Hc'].
  destruct c' as [q [[[] s] r]]; try discriminate.
  destruct (eqb_sym s s0); try discriminate. subst s.
  rewrite (iter_N_ext _ _ (sstep_t_eq _ _ Hf)) in H.
  pose proof (split_tape_o_spec (np split) r) as Ht0.
  set (t0 := split_tape_o (np split) r) in *.
  rewrite iter_N_nat in H.
  destruct (iter_nat (sstep tm) (N.to_nat n1) (q, (L, [], t0), shifts))
    as [[[q' [[[] []] t1]] sh'] |] eqn:E; try discriminate.
  destruct (eqb_q q q'); try discriminate. subst q'.
  destruct (subsumes_o (S (length t1 + length t0)) t1 t0) eqn:Hsub;
    try discriminate.
  pose proof (subsumes_o_spec _ _ _ Hsub) as Ht1.
  destruct n1 as [| p]; try discriminate.
  assert (Hn : exists m', N.to_nat (Npos p) = S m')
    by (exists (pred (Pos.to_nat p)); simpl; lia).
  destruct Hn as [m' Hm]. rewrite Hm in E.

  eapply skip_halts with (n := n0); [exact Hc' |].
  apply progress_nonhalt_cond with
    (C := fun r => lift (q;; undir (L, [], r)))
    (P := fun r => t0 ~ r).
  - intros r' Hr'.
    eapply iter_sstep_some with (t := (L, [], r')) in E;
      [| repeat split; auto].
    destruct E as [[[d l] r''] [[E [Hl Hr]] Hrun]]. subst d. inverts Hl.
    eauto.
  - exact Ht0.
Qed.

(** The checker: [t] is the tabulated machine in the working direction,
    [tab72 (flip t)] its tabulated mirror image (as [verify_bouncer_t72]). *)
Definition verify_bouncer_pf72 (tm : TM) (d : dir) (m k nl nr n1 : N)
    (split : list (N * N)) (shifts : list (N * N)) : bool :=
  let t := match d with L => tab72 tm | R => tab72 (flip tm) end in
  verify_bouncer_pf t (tab72 (flip t)) m k nl nr n1 split shifts.

Theorem verify_bouncer_pf72_correct : forall tm d m k nl nr n1 split shifts,
  verify_bouncer_pf72 tm d m k nl nr n1 split shifts = true ->
  ~ halts tm c0.
Proof.
  intros tm d m k nl nr n1 split shifts H. unfold verify_bouncer_pf72 in H.
  apply (verify_bouncer_pf_correct _ _ (tab72_spec _)) in H.
  destruct d; intro Hh.
  - apply H. eapply halts_ext; [apply tm_eq_sym, tab72_spec | exact Hh].
  - apply H. eapply halts_ext; [apply tm_eq_sym, tab72_spec |].
    apply flip_halts in Hh. exact Hh.
Qed.

(** Stated with Individual72's [halts]/[c0] (see BouncersT72I.v).  Batch files import
    [Individual72] last, so [~halts (TM_from_str "...") c0] resolves to these names. *)
Theorem verify_bouncer_pf72i_correct : forall tm d m k nl nr n1 split shifts,
  verify_bouncer_pf72 tm d m k nl nr n1 split shifts = true ->
  ~ BouncersT72I.TI.halts tm BouncersT72I.TI.c0.
Proof.
  intros tm d m k nl nr n1 split shifts H Hh.
  apply (verify_bouncer_pf72_correct tm d m k nl nr n1 split shifts H).
  rewrite <- BouncersT72I.c0_IV. apply BouncersT72I.halts_IV. exact Hh.
Qed.

