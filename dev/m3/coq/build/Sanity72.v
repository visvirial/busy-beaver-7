From BusyCoq Require Import CTL72.
Require Import String NArith. Open Scope string. Open Scope N.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB---_1LC1LD_1LA0LB_1LB1RE_1RF0RD_0LC0RC_------") (NG 0 10000 10000 1 0 0 0 true).
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB---_1LC1LD_1LA0LB_1LB1RE_1RF0RD_1LB0RC_------") (RWL_mod 1001 300000 300000 5 3200 2 5 2 0).
