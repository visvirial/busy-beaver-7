From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List. Open Scope string.
Import ListNotations.
Import Bouncers72.
Definition np (l : list (N * N)) : list (nat * nat) := map (fun '(a, b) => (N.to_nat a, N.to_nat b)) l.
Definition vb (s : string) (d : dir) (n0 n1 : N) (sp sh : list (N * N)) : bool :=
  verify_bouncer (TM_from_str s) d (N.to_nat n0) (N.to_nat n1) (np sp) (np sh).

(* 1RB0LF_1LC0RG_1RG0LD_1LE0RF_0RA0RD_0LB---_0RE1RE *)
Lemma cert_0 : vb "1RB0LF_1LC0RG_1RG0LD_1LE0RF_0RA0RD_0LB---_0RE1RE" L 44648%N 11745%N [(90, 8); (100, 20); (75, 16)]%N [(4, 72); (0, 12); (8, 72); (38, 920); (7, 144); (1, 24); (7, 144); (0, 24); (7, 144); (1, 24); (0, 16); (0, 24); (0, 32); (2, 64); (0, 16); (0, 24); (0, 32); (0, 12); (8, 72); (0, 12)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
