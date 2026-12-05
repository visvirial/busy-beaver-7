From BusyCoq Require Import CTL72.

Lemma nonhalt2: ~halts (TM_from_str "1RB0LA_0LC0RF_---0RD_1LE1LF_1LA0RB_0LD1RG_1RD0RC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 4 0 0). Time Qed.

Lemma nonhalt6: ~halts (TM_from_str "1RB0LB_0RC1RA_0LD0RA_1LE0LF_0LG0RF_---1LC_0RB0LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 5 0 0). Time Qed.

Lemma nonhalt10: ~halts (TM_from_str "1RB0LD_1LC1LG_1LD0LC_0RE1LB_---1RF_1RA0RE_1RG1LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 4 0 0). Time Qed.

Lemma nonhalt14: ~halts (TM_from_str "1RB0LF_0LC0RD_1LA1LC_0RG1LE_1RF0LB_1RA0RE_0LA---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 3 0 0). Time Qed.

Lemma nonhalt18: ~halts (TM_from_str "1RB0RA_0RC0RF_1RD---_0LE1RG_1RA1LD_1RA0LG_0RD0LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 3 0 0). Time Qed.

Lemma nonhalt22: ~halts (TM_from_str "1RB0RA_1LC1RF_1RD0LD_1LE0LF_1LC0LG_0LA1LA_0LA---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 2 0 0). Time Qed.

Lemma nonhalt26: ~halts (TM_from_str "1RB0RE_1LC1RA_0LF0LD_1RE1RB_0RB1LA_0LC0LG_---1RF") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 4 3200 1 4 8 0). Time Qed.

Lemma nonhalt30: ~halts (TM_from_str "1RB1LB_1LC1RD_1RD0LB_1LA0RE_0RF1RB_1RG1LF_---0RD") c0.
Proof. solve_cert (RWL_mod_FAR 2000000 1000000 4 3200 1 3 3 0). Time Qed.

Lemma nonhalt34: ~halts (TM_from_str "1RB1LD_1RC0RB_1LA0RB_0LE1RC_0RF0LG_0LC1LA_1LF---") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 6 3200 1 6 3 0). Time Qed.

Lemma nonhalt38: ~halts (TM_from_str "1RB1LG_1LC---_0RD0LC_0RE1LD_1RA1RF_1RE0LD_1RD1LG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 5 0 0). Time Qed.

Lemma nonhalt42: ~halts (TM_from_str "1RB1RC_1LC1LE_0RF1LD_1LE0RG_1LB0LE_1RE1RG_---1RA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 3 0 0). Time Qed.

Lemma nonhalt46: ~halts (TM_from_str "1RB1RE_1LC0RA_---0LD_1LA1LD_1LF0RF_1LA0LG_0LA0LB") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 7 0 0). Time Qed.

