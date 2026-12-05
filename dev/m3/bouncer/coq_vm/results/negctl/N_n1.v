(** 1RB---_1RC1LF_0RD0RF_1RE0LG_1LB0RA_1RD0LB_0LF1RB does not halt: bouncer certificate (bouncer7), checked by BouncersVM72 (vm_compute).
    dir=L n0=4465 n1=3170 |split|=2 |shifts|=34 *)
From BusyCoq Require Import Individual72 BouncersVM72.
Require Import String NArith List. Import ListNotations. Open Scope string.

Definition split_cert : list (N * N) := [(17, 4); (24, 38)]%N.
Definition shift_cert : list (N * N) := [(4, 22); (0, 122); (0, 62); (0, 4); (4, 22); (0, 122); (0, 62); (0, 4); (4, 22); (1, 122); (0, 86); (0, 4); (2, 22); (0, 4); (4, 22); (1, 122); (0, 62); (0, 4); (4, 22); (0, 122); (0, 62); (0, 4); (4, 22); (0, 122); (0, 62); (0, 4); (4, 22); (1, 122); (0, 86); (0, 4); (4, 22); (1, 122); (0, 62); (0, 4)]%N.

Lemma nonhalt : ~halts (TM_from_str "1RB---_1RC1LF_0RD0RF_1RE0LG_1LB0RA_1RD0LB_0LF1RB") c0.
Proof.
  apply (verify_bouncer_v_correct _ L 4465%N 3169%N split_cert shift_cert).
  Time vm_cast_no_check (eq_refl true).
Time Qed.

Print Assumptions nonhalt.
