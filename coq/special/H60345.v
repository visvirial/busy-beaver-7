(* Halting of 1RB1LA_1RC0LB_0RD1LC_1RE1RD_1LE1RF_---0RG_1LG1RA.
   The substitution rule was found by ctpoyo (bbchallenge #bb7, 2026-12-26, 60345/proof.md of
   bb7_batch1_three_more_halters.zip); this is an independent Coq proof of it. *)
From BusyCoq Require Import Individual72.
From BusyCoq Require Import SubstHalt72.
Require Import String NArith List. Import ListNotations. Open Scope string.

Definition tm := Eval compute in (TM_from_str "1RB1LA_1RC0LB_0RD1LC_1RE1RD_1LE1RF_---0RG_1LG1RA").
Definition M (m : bool) : list Sym := if m then [S0;S1;S1;S1;S0;S1;S1;S1;S1;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list else [S0;S1;S1;S1;S0;S1;S1;S1;S1;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list.
Definition x (m : bool) (i : nat) : list Sym :=
  match i with
  | 1 => if m then [S0;S0;S0;S1;S1;S0;S0;S0;S0;S0;S0;S0;S1;S1;S0;S0;S1;S1;S0;S1;S1]%list else [S0;S0;S0;S1;S1;S0;S0;S0;S0;S0;S0;S0;S1;S1;S0;S0;S1;S1;S0;S1;S1]%list
  | 2 => if m then [S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S0;S0;S0;S1;S1;S0;S0;S1;S1;S0;S1;S1]%list else [S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S0;S0;S0;S1;S1;S0;S0;S1;S1;S0;S1;S1]%list
  | 3 => if m then [S0;S1;S1;S0;S0;S0;S1;S1;S0;S0;S0;S1;S1;S1;S1;S0;S1;S1;S1;S0;S1;S1;S0;S1;S1]%list else [S0;S1;S1;S0;S0;S0;S1;S1;S0;S0;S0;S1;S1;S1;S1;S0;S1;S1;S1;S0;S1;S1;S0;S1;S1]%list
  | 4 => if m then [S0;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S1;S1;S1;S1;S0;S1;S1;S1;S0;S1;S1;S0;S1;S1]%list else [S0;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S1;S1;S1;S1;S0;S1;S1;S1;S0;S1;S1;S0;S1;S1]%list
  | _ => []%list end%nat.
Definition nx (m : bool) (i : nat) : nat :=
  match i with
  | 0 => if m then 77 else 77
  | 1 => if m then 62 else 62
  | 2 => if m then 170 else 170
  | 3 => if m then 90 else 90
  | 4 => if m then 183 else 183
  | _ => 0 end%nat.

Theorem halt_60345 : halts (TM_from_str "1RB1LA_1RC0LB_0RD1LC_1RE1RD_1LE1RF_---0RG_1LG1RA") c0.
Proof.
  change (halts tm c0).
  apply (run_c0 tm [S0;S1;S1;S1]%list [S0;S1;S1]%list [S0;S0;S0]%list [S0;S0;S1]%list [S0;S1;S1]%list M x 2 56 17 11 nx) with (n := N.to_nat 200000);
    try (intros []; vm_compute; reflexivity); vm_compute; reflexivity.
Qed.
