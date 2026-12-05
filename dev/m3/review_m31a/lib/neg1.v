From BusyCoq Require Import Individual72 BouncersVMT72.
Require Import String NArith List. Import ListNotations. Open Scope string.

Module TV := BusyCoq.BouncersVM72.BouncersVM72.B.Subtape.DirectedCompute.Flip.Compute.TM.
Module TI := BusyCoq.Individual72.Individual72.Enumerate.Permute.Flip.Compute.TM.
Lemma step_IV : forall tm c c', TI.step tm c c' -> TV.step tm c c'.
Proof. intros tm c c' H. destruct H; [apply TV.step_left | apply TV.step_right]; assumption. Qed.
Lemma multistep_IV : forall tm n c c', TI.multistep tm n c c' -> TV.multistep tm n c c'.
Proof. intros tm n c c' H. induction H; [apply TV.multistep_0 | eapply TV.multistep_S; [apply step_IV; eassumption | assumption]]. Qed.
Lemma halts_IV : forall tm c, TI.halts tm c -> TV.halts tm c.
Proof. intros tm c [n [ch [H1 H2]]]. exists n, ch. split; [apply multistep_IV; exact H1 | exact H2]. Qed.

Definition sp0 : list (N * N) := [(88, 62); (14, 40)]%N.
Definition sh0 : list (N * N) := [(13, 340); (14, 212); (9, 316); (6, 424); (3, 472); (14, 212); (5, 316); (6, 492); (13, 340); (14, 212); (9, 316); (8, 424); (3, 472); (14, 212); (5, 316); (6, 492)]%N.
Lemma r0 : ~ halts (TM_from_str "1RB---_1LC0RD_1RD1LD_0LE1RF_0LC1LC_0LF0RG_1RC0RA") c0.
Proof. apply (verify_bouncer_t72_correct _ R 20062%N 13533%N sp0 sh0). vm_cast_no_check (eq_refl true). Time Qed.
Lemma r0_ind : ~ Individual72.Enumerate.Permute.Flip.Compute.TM.halts (TM_from_str "1RB---_1LC0RD_1RD1LD_0LE1RF_0LC1LC_0LF0RG_1RC0RA") Individual72.Enumerate.Permute.Flip.Compute.TM.c0.
Proof. intro H. apply r0. apply halts_IV. exact H. Qed.
Print Assumptions r0_ind.

