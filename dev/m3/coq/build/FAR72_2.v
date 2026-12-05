From BusyCoq Require Import CTL72.

Lemma nonhalt2: ~halts (TM_from_str "1RB0LA_1RC0LA_0LD1LF_1LB1LE_---1LC_0LA1RG_0LA0RG") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 3 3200 1 2 4 0). Time Qed.

Lemma nonhalt6: ~halts (TM_from_str "1RB0LC_1LA1LE_1LD---_0RE1LG_1RF1RD_1LA0RD_0LD0LB") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 2 0 0). Time Qed.

Lemma nonhalt10: ~halts (TM_from_str "1RB0LD_1RC0RD_1LD---_1RE1LD_1LG0RF_0RG0LE_1RA1LG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 5 0 0). Time Qed.

Lemma nonhalt14: ~halts (TM_from_str "1RB0LF_1LC0RD_1RD0LB_1RE1RA_1LA1RF_0LC0RG_0RC---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 3 0 0). Time Qed.

Lemma nonhalt18: ~halts (TM_from_str "1RB0RA_1LC0LG_1LD0LB_0RE0LE_1LB0LF_1RA---_1LB0RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 3 3200 1 2 0 0). Time Qed.

Lemma nonhalt22: ~halts (TM_from_str "1RB0RC_0RC1RF_0LD0RE_1LE1RA_0LG1RB_0RD---_1RF0LA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt26: ~halts (TM_from_str "1RB0RF_0LC1RF_---1RD_0LE1LB_1RG1LF_1RA0LD_0RE1RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 6 3200 1 1 0 0). Time Qed.

Lemma nonhalt30: ~halts (TM_from_str "1RB1LC_0LA1LB_0LD1RB_1LE---_0RF1RE_0LC1RG_1RF0RG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 5 0 0). Time Qed.

Lemma nonhalt34: ~halts (TM_from_str "1RB1LD_1RC0RE_0LD0RG_1LF1LB_---0LD_0RD1LD_1LD1RA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 0 8 0 0). Time Qed.

Lemma nonhalt38: ~halts (TM_from_str "1RB1LG_1LC---_0RD0LC_0RE1LD_1RA1RF_1RE0LD_1RD1LG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 6 0 0). Time Qed.

Lemma nonhalt42: ~halts (TM_from_str "1RB---_1RC1RE_1LD0LD_1RA1LC_1RF0LC_1RB0RG_1RB1RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 1 0 0). Time Qed.

Lemma nonhalt46: ~halts (TM_from_str "1RB1RE_1LC0RA_---0LD_1LA1LD_1LF0RF_1LA0LG_0LA0LB") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 7 0 0). Time Qed.

