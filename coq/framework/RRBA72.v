(* Instantiates the RRBA deciders (decide_loop1_spec', decide_loop2_spec') of busycoq verify/RRBA.v
   (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka; see
   LICENSES/busycoq-MIT.txt) for BB72, as busycoq's verify/RRBAv*.v do for BB62 (Module RRBA62 := RRBA BB62). *)
(* busycoq's spec lemmas decide_loop1_spec' / decide_loop2_spec' conclude ~RRBA72.TM.halts tm RRBA72.TM.c0, where
   RRBA72.TM is RRBA's own application of busycoq's TM functor. Individual72 (the instance of every claim of this
   repository and of TM_from_str) is a different application of the same functor, so their step/multistep are
   different (non-convertible) inductive types. halts_IR relates the two through busycoq's halts_halts' (halts' is
   defined by the step function multistep_c, which is convertible across the two instances), and
   rrba72_loop1_correct / rrba72_loop2_correct restate the two spec lemmas with Individual72's halts and c0.
   Proof files import Individual72 after this file, so ~halts (TM_from_str "...") c0 resolves to Individual72's names;
   the proof term only type-checks if that is so. *)
Require Import NArith ZArith.
From BusyCoq Require Import RRBA.
From BusyCoq Require Import BB72.
From BusyCoq Require Import Individual72.

Module RRBA72 := RRBA BB72.

Lemma halts_IR : forall tm, halts tm c0 -> RRBA72.TM.halts tm RRBA72.TM.c0.
Proof. intros tm H. apply RRBA72.TM.halts_halts'. apply halts_halts' in H. exact H. Qed.

Theorem rrba72_loop1_correct : forall tm (min_b : nat * nat) (n_skip k : nat) (maxT : N),
  RRBA72.decide_loop2 tm (RRBA72.nat2int (fst min_b), RRBA72.nat2int (snd min_b)) 1%nat n_skip true
    (Uint63.of_Z (Z.of_nat k)) (Uint63.of_Z (Z.of_N maxT)) = true ->
  ~ halts tm c0.
Proof. intros tm min_b n_skip k maxT H Hh. exact (RRBA72.decide_loop1_spec' tm min_b n_skip k maxT H (halts_IR tm Hh)). Qed.

Theorem rrba72_loop2_correct : forall tm (min_b : nat * nat) (n_skip k : nat) (maxT : N),
  RRBA72.decide_loop2 tm (RRBA72.nat2int (fst min_b), RRBA72.nat2int (snd min_b)) 1%nat n_skip false
    (Uint63.of_Z (Z.of_nat k)) (Uint63.of_Z (Z.of_N maxT)) = true ->
  ~ halts tm c0.
Proof. intros tm min_b n_skip k maxT H Hh. exact (RRBA72.decide_loop2_spec' tm min_b n_skip k maxT H (halts_IR tm Hh)). Qed.
