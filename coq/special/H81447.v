(* Halting of 1RB1RA_0RC1RB_1LC1RD_1RE1LD_1RF0LE_0RA0RG_---0RE.
   The substitution rule was found by ctpoyo (bbchallenge #bb7, 2026-12-26, 81447/proof.md of
   bb7_batch1_three_more_halters.zip); this is an independent Coq proof of it. *)
From BusyCoq Require Import Individual72.
From BusyCoq Require Import SubstHalt72.
Require Import String NArith List. Import ListNotations. Open Scope string.

Definition tm := Eval compute in (TM_from_str "1RB1RA_0RC1RB_1LC1RD_1RE1LD_1RF0LE_0RA0RG_---0RE").
Definition M (m : bool) : list Sym := if m then [S1;S1;S0;S1;S1;S1;S1;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list else [S1;S1;S0;S1;S1;S1;S1;S1;S1;S1;S0;S1;S1;S1;S0;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list.
Definition x (m : bool) (i : nat) : list Sym :=
  match i with
  | 1 => if m then [S0;S0;S0;S1;S1;S0;S0;S0;S0;S0;S0;S0;S1;S1;S0;S0;S0;S1;S1]%list else [S0;S0;S0;S1;S1;S1;S1;S0;S0;S1;S1;S0;S0;S0;S0;S0;S0;S1;S1;S0;S0;S0;S1;S1]%list
  | 2 => if m then [S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S0;S0;S0;S1;S1;S0;S0;S0;S1;S1]%list else [S0;S1;S1;S1;S1;S0;S0;S1;S1;S0;S0;S0;S1;S0;S0;S0;S0;S0;S0;S1;S1;S0;S0;S0;S1;S1]%list
  | 3 => if m then [S0;S1;S1;S0;S0;S0;S1;S1;S0;S0;S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list else [S0;S1;S1;S0;S0;S0;S1;S1;S1;S1;S0;S0;S1;S1;S0;S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list
  | 4 => if m then [S0;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list else [S0;S1;S1;S0;S1;S1;S1;S1;S0;S0;S1;S1;S0;S0;S0;S1;S0;S0;S1;S1;S1;S1;S0;S1;S1;S1;S1;S0;S1;S1]%list
  | _ => []%list end%nat.
Definition nx (m : bool) (i : nat) : nat :=
  match i with
  | 0 => if m then 55 else 84
  | 1 => if m then 67 else 83
  | 2 => if m then 163 else 207
  | 3 => if m then 91 else 107
  | 4 => if m then 155 else 170
  | _ => 0 end%nat.

Theorem halt_81447 : halts (TM_from_str "1RB1RA_0RC1RB_1LC1RD_1RE1LD_1RF0LE_0RA0RG_---0RE") c0.
Proof.
  change (halts tm c0).
  apply (run_c0 tm [S1;S1;S1]%list [S1;S0;S1]%list [S0;S1;S1;S1]%list [S0;S1;S1]%list [S0;S1;S1]%list M x 2 35 15 9 nx) with (n := N.to_nat 200000);
    try (intros []; vm_compute; reflexivity); vm_compute; reflexivity.
Qed.
