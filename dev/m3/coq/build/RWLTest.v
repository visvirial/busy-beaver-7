From BusyCoq Require Import RWLAcc72.
Require Import String NArith. Open Scope string. Open Scope N.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB---_0RC1RE_1LD1RF_1LB0RE_0LA0LF_0LD1LG_1LD0LA") 4%nat 3200%nat true 0 1000000.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB0RC_0LC0LE_1RE0LD_1LB0RD_0RA1LF_1LD1LG_0LE---") 4%nat 3200%nat true 0 1000000.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB1LA_0LA0RC_1RD1LB_1LE0RG_1LB0LF_1LA---_0RB1RE") 4%nat 3200%nat true 0 1000000.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB---_1LC0LB_0LD1LA_1RE0RD_0RF1LF_0LG1RF_1LB0RD") 4%nat 3200%nat true 0 1000000.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB0LD_1LC1RE_0RA1LC_1LA0LD_0RF0RG_0RC1RB_0RD---") 4%nat 3200%nat true 0 1000000.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB0RD_1LC0LF_0RA0LB_1RE1RE_1RA0RD_0RA0LG_0LC---") 4%nat 3200%nat true 0 1000000.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB0LE_1LC0LG_1RD0LB_0RA0RE_0LF---_1RG0LD_1RC0RC") 4%nat 3200%nat true 0 1000000.
Time Eval vm_compute in decide_nonhalt (TM_from_str "1RB0LA_1RC1RF_1RD0LF_1LE1LF_1RA0RB_1LG0RA_---0LD") 4%nat 3200%nat true 0 1000000.
