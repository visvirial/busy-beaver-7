From BusyCoq Require Import CTL72.

Lemma nonhalt4: ~halts (TM_from_str "1RB0LB_0LC0RC_1LD1LA_1LE---_1LA0RF_1RA1RG_1LF1RE") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 6 3200 1 5 0 0). Time Qed.

Lemma nonhalt8: ~halts (TM_from_str "1RB0LD_0RC0RC_0RD1RC_1LE1LG_1RF0RE_---1LG_1LD1LA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 2 0 0). Time Qed.

Lemma nonhalt12: ~halts (TM_from_str "1RB0LE_1RC1RB_1LD0RD_1RB0LA_1LF0LB_1RC0LG_---1RC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 5 3200 1 1 0 0). Time Qed.

Lemma nonhalt16: ~halts (TM_from_str "1RB0LG_1LC0RB_1RF0LD_1RE0LA_1LB---_1RD1RB_---0LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt20: ~halts (TM_from_str "1RB0RA_1LC1RF_1RA1LD_1LE0LG_0LC0LB_1RD0LF_---0RB") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 1 0 0). Time Qed.

Lemma nonhalt24: ~halts (TM_from_str "1RB0RD_1LC1LB_0LE1RA_0LC0RA_1LG1RF_0LF1LD_1RD---") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 3 3200 1 4 4 0). Time Qed.

Lemma nonhalt28: ~halts (TM_from_str "1RB1LA_1RC1RD_1LB0RB_1RE0RE_1LF0LA_0LG---_0LA1LG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 1 0 0). Time Qed.

Lemma nonhalt32: ~halts (TM_from_str "1RB1LD_0LC0RD_0LA1LA_0RE1LG_0RF0LC_1LF0RD_0RE---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 5 3200 1 1 0 0). Time Qed.

Lemma nonhalt36: ~halts (TM_from_str "1RB1LD_1RC0RG_0LD0LE_0LA1LA_1LE0RF_0RE1LC_---0LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 1 0 0). Time Qed.

Lemma nonhalt40: ~halts (TM_from_str "1RB1RA_1RC0RB_1LD0LE_---1LE_1LG1RF_0RA0LD_0RG1LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 2 0 0). Time Qed.

Lemma nonhalt44: ~halts (TM_from_str "1RB1RD_1RC1RG_1LA1RE_0LD1LC_1LD0RF_1LC0RE_---1RA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 3 0 0). Time Qed.

Lemma nonhalt48: ~halts (TM_from_str "1RB1RG_1RC1RE_1LD0RB_0RE0LC_0RA0LF_0LE0RF_1RA---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 5 0 0). Time Qed.

Print Assumptions nonhalt4.
