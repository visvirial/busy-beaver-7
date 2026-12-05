From BusyCoq Require Import CTL72.

Lemma nonhalt1: ~halts (TM_from_str "1RB---_1RC1RE_1LD0LD_1RA1LC_1RF0LC_1RB0RG_1RB1RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 1 0 0). Time Qed.

Lemma nonhalt5: ~halts (TM_from_str "1RB0LB_0LC0RC_1LD1LA_1LE---_1LA0RF_1RA1RG_1LF1RE") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 6 3200 1 7 0 0). Time Qed.

Lemma nonhalt9: ~halts (TM_from_str "1RB0LD_0RC0RC_0RD1RC_1LE1LG_1RF0RE_---1LG_1LD1LA") c0.
Proof. solve_cert (CPS_LRU_FAR 2000000 1000000 4 3200 1 2 0 0). Time Qed.

Lemma nonhalt13: ~halts (TM_from_str "1RB0LE_1RC1RB_1LD0RD_1RB0LA_1LF0LB_1RC0LG_---1RC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 5 3200 1 1 0 0). Time Qed.

Lemma nonhalt17: ~halts (TM_from_str "1RB0LG_1LC0RB_1RF0LD_1RE0LA_1LB---_1RD1RB_---0LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt21: ~halts (TM_from_str "1RB0RA_1LC1RF_1RA1LD_1LE0LG_0LC0LB_1RD0LF_---0RB") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 1 0 0). Time Qed.

Lemma nonhalt25: ~halts (TM_from_str "1RB0RD_1LC1LB_0LE1RA_0LC0RA_1LG1RF_0LF1LD_1RD---") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 3 3200 1 4 4 0). Time Qed.

Lemma nonhalt29: ~halts (TM_from_str "1RB1LA_1RC1RD_1LB0RB_1RE0RE_1LF0LA_0LG---_0LA1LG") c0.
Proof. solve_cert (CPS_LRU_FAR 2000000 1000000 8 3200 1 1 0 0). Time Qed.

Lemma nonhalt33: ~halts (TM_from_str "1RB1LD_0LC0RD_0LA1LA_0RE1LG_0RF0LC_1LF0RD_0RE---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 5 3200 1 1 0 0). Time Qed.

Lemma nonhalt37: ~halts (TM_from_str "1RB1LD_1RC0RG_0LD0LE_0LA1LA_1LE0RF_0RE1LC_---0LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 1 0 0). Time Qed.

Lemma nonhalt41: ~halts (TM_from_str "1RB1RA_1RC0RB_1LD0LE_---1LE_1LG1RF_0RA0LD_0RG1LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 2 0 0). Time Qed.

Lemma nonhalt45: ~halts (TM_from_str "1RB1RE_1LC0LG_---1LD_1RE1RB_1RF0RA_1LG0LC_0LA1LB") c0.
Proof. solve_cert (CPS_LRU_FAR 2000000 1000000 5 3200 1 1 0 0). Time Qed.

Print Assumptions nonhalt1.
