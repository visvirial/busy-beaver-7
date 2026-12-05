From BusyCoq Require Import CTL72.

Lemma nonhalt4: ~halts (TM_from_str "1RB0LA_1RC1RF_1RD0LF_1LE1LF_1RA0RB_1LG0RA_---0LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 2 0 0). Time Qed.

Lemma nonhalt8: ~halts (TM_from_str "1RB0LD_0LC1RA_1LA0RB_1LF1LE_1RD1LD_1RF1RG_---0RC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 8 0 0). Time Qed.

Lemma nonhalt12: ~halts (TM_from_str "1RB0LE_0RC0RE_1LD0RA_0RA0LG_1RF1RD_1RC---_0LD1LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 7 0 0). Time Qed.

Lemma nonhalt16: ~halts (TM_from_str "1RB0LF_1RC0RA_1LD0LA_---1LE_1LF1LE_1RA1LG_1RB0LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt20: ~halts (TM_from_str "1RB0RA_1LC1RA_0RE0LD_1LC0LF_0RA1LE_---0LG_1RE1LC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 4 0 0). Time Qed.

Lemma nonhalt24: ~halts (TM_from_str "1RB0RC_1RC0RE_0LD1RA_1LE1LD_1RA0LF_1RA0LG_---1LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 1 0 0). Time Qed.

Lemma nonhalt28: ~halts (TM_from_str "1RB0RF_1LC0RA_0LD0LB_1RE0RG_1RA---_1RG0LD_0RC0RG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 1 3200 0 1 0 0). Time Qed.

Lemma nonhalt32: ~halts (TM_from_str "1RB1LC_1RC---_1LD1RF_1RC1LE_0LA0RA_0RG0RC_1RE0LE") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 3 0 0). Time Qed.

Lemma nonhalt36: ~halts (TM_from_str "1RB1LD_1RC0RF_1LD0RC_0LA0LE_0RC0RA_1RE0LG_1LC---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 2 3200 0 1 0 0). Time Qed.

Lemma nonhalt40: ~halts (TM_from_str "1RB1RA_1LB0RC_0RF0LD_0LE---_1LA1LG_0RB0LA_0RF1LC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 5 3200 1 1 0 0). Time Qed.

Lemma nonhalt44: ~halts (TM_from_str "1RB1RD_1RC1RG_1LA1RE_0LD1LC_1LD0RF_1LC0RE_---1RA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 3 0 0). Time Qed.

Lemma nonhalt48: ~halts (TM_from_str "1RB1RG_1RC1RE_1LD0RB_0RE0LC_0RA0LF_0LE0RF_1RA---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

