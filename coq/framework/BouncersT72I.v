(* Part of this repository (MIT License, see LICENSE); builds on busycoq verify/TM.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka;
   see LICENSES/busycoq-MIT.txt). Statement of the bouncer checker with Individual72's halts/c0, see coq/framework/README.md. *)
(** * BouncersT72I: the t72 bouncer checker, stated with Individual72's [halts]/[c0]

    [BouncersVMT72.verify_bouncer_t72_correct] concludes [~ halts tm c0]
    for the TM-functor instance inside [BouncersVM72] (via [Bouncers BB72]).
    [Individual72] (the instance used by the public BB(7) proofs and by
    [TM_from_str]) is a different application of the same functor, so its
    [step]/[multistep] are different (non-convertible) inductive types.
    The two are related here by a direct induction ([halts_IV]); the
    final theorem [verify_bouncer_t72i_correct] states non-halting with
    [Individual72]'s [halts] and [c0].  No axioms (Print Assumptions:
    Closed under the global context).

    Batch files that use this checker import [Individual72] last, so the
    statement [~halts (TM_from_str "...") c0] resolves to Individual72's
    names; the proof term only type-checks if that is the case, because
    the conclusion of [verify_bouncer_t72i_correct] mentions [TI.halts]. *)

From BusyCoq Require Import BouncersVMT72.
From BusyCoq Require Import Individual72.

Module TV := BusyCoq.BouncersVM72.BouncersVM72.B.Subtape.DirectedCompute.Flip.Compute.TM.
Module TI := BusyCoq.Individual72.Individual72.Enumerate.Permute.Flip.Compute.TM.

Lemma step_IV : forall tm c c', TI.step tm c c' -> TV.step tm c c'.
Proof. intros tm c c' H. destruct H; [apply TV.step_left | apply TV.step_right]; assumption. Qed.

Lemma multistep_IV : forall tm n c c', TI.multistep tm n c c' -> TV.multistep tm n c c'.
Proof.
  intros tm n c c' H. induction H.
  - apply TV.multistep_0.
  - eapply TV.multistep_S; [apply step_IV; eassumption | assumption].
Qed.

Lemma halts_IV : forall tm c, TI.halts tm c -> TV.halts tm c.
Proof. intros tm c [n [ch [H1 H2]]]. exists n, ch. split; [apply multistep_IV; exact H1 | exact H2]. Qed.

Lemma c0_IV : TI.c0 = TV.c0.
Proof. reflexivity. Qed.

Theorem verify_bouncer_t72i_correct : forall tm d n0 n1 split shifts,
  verify_bouncer_t72 tm d n0 n1 split shifts = true ->
  ~ TI.halts tm TI.c0.
Proof.
  intros tm d n0 n1 split shifts H Hh.
  apply (verify_bouncer_t72_correct tm d n0 n1 split shifts H).
  rewrite <- c0_IV. apply halts_IV. exact Hh.
Qed.
