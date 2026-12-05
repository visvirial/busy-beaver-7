From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List. Open Scope string.
Import ListNotations.
Import Bouncers72.
Definition tm := Eval compute in (TM_from_str "1RB0RC_0LC0LE_1RE0LD_1LB0RD_0RA1LF_1LD1LG_0LE---").
Definition run (n:nat) : bool := match cmultistep tm n starting with inleft _ => true | inright _ => false end.
Time Eval lazy in run 100.
Time Eval lazy in run 1000.
Time Eval lazy in run 10000.
