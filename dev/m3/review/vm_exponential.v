(* Evaluating cmultistep from Bouncers.v with vm_compute is exponential in the number of steps (host_c, Rocq 8.20.1, measured 2026-12-01)
   run 10: 0.18 s / run 12: 1.14 s / run 14: 8.09 s / run 16: 73.6 s / run 50: stopped at 60 s
   Evaluating the same function with lazy is linear: 1e3 0.02 s, 1e4 0.27 s, 1e5 2.1-2.5 s (Qed 2.3 s, peak RSS 2.1 GB) *)
From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List.
Import Bouncers72.
Definition tm := Eval compute in (TM_from_str "1RB0RC_0LC0LE_1RE0LD_1LB0RD_0RA1LF_1LD1LG_0LE---").
Definition run (n:nat) : bool := match cmultistep tm n starting with inleft _ => true | inright _ => false end.
Time Eval vm_compute in run 12.
Time Eval vm_compute in run 14.
Time Eval vm_compute in run 16.
