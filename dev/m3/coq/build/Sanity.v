From BusyCoq Require CTL62 CTL72.
Require Import String. Open Scope string.
Require Import NArith. Open Scope N.
Time Eval vm_compute in CTL62.decide_nonhalt (Individual62.TM_from_str "1RB---_1LC1LD_1LA0LB_1LB1RE_1RF0RD_0LC0RC") (CTL62.NG 0 10000 10000 1 0 0 0 true).
Time Eval vm_compute in CTL72.decide_nonhalt (Individual72.TM_from_str "1RB---_1LC1LD_1LA0LB_1LB1RE_1RF0RD_0LC0RC_------") (CTL72.NG 0 10000 10000 1 0 0 0 true).
Time Eval vm_compute in CTL62.decide_nonhalt (Individual62.TM_from_str "1RB---_1LC1LD_1LA0LB_1LB1RE_1RF0RD_1LB0RC") (CTL62.RWL_mod 1001 300000 300000 5 3200 2 5 2 0).
Time Eval vm_compute in CTL72.decide_nonhalt (Individual72.TM_from_str "1RB---_1LC1LD_1LA0LB_1LB1RE_1RF0RD_1LB0RC_------") (CTL72.RWL_mod 1001 300000 300000 5 3200 2 5 2 0).
