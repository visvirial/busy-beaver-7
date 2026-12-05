From BusyCoq Require Import CTL72.

Lemma nonhalt1: ~halts (TM_from_str "1RB0LA_0LC0RF_---0RD_1LE1LF_1LA0RB_0LD1RG_1RD0RC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 5 0 0). Time Qed.

Lemma nonhalt5: ~halts (TM_from_str "1RB0LB_0RC1RA_0LD0RA_1LE0LF_0LG0RF_---1LC_0RB0LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt9: ~halts (TM_from_str "1RB0LD_1LC1LG_1LD0LC_0RE1LB_---1RF_1RA0RE_1RG1LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 4 0 0). Time Qed.

Lemma nonhalt13: ~halts (TM_from_str "1RB0LF_0LC0RD_1LA1LC_0RG1LE_1RF0LB_1RA0RE_0LA---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 3 0 0). Time Qed.

Lemma nonhalt17: ~halts (TM_from_str "1RB0RA_0RC0RF_1RD---_0LE1RG_1RA1LD_1RA0LG_0RD0LF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 3 0 0). Time Qed.

Lemma nonhalt21: ~halts (TM_from_str "1RB0RA_1LC1RF_1RD0LD_1LE0LF_1LC0LG_0LA1LA_0LA---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 3 0 0). Time Qed.

Lemma nonhalt25: ~halts (TM_from_str "1RB0RE_1LC1RA_0LF0LD_1RE1RB_0RB1LA_0LC0LG_---1RF") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 4 3200 1 4 8 0). Time Qed.

Lemma nonhalt29: ~halts (TM_from_str "1RB1LB_1LC1RD_1RD0LB_1LA0RE_0RF1RB_1RG1LF_---0RD") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 4 3200 1 3 3 0). Time Qed.

Lemma nonhalt33: ~halts (TM_from_str "1RB1LD_1RC0RB_1LA0RB_0LE1RC_0RF0LG_0LC1LA_1LF---") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 6 3200 1 6 3 0). Time Qed.

Lemma nonhalt37: ~halts (TM_from_str "1RB1LG_1LC0RA_1LD1LC_1LE0LD_0LF0LB_1LA1LD_1RB---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 0 5 0 0). Time Qed.

Lemma nonhalt41: ~halts (TM_from_str "1RB1RC_1LC1LE_0RF1LD_1LE0RG_1LB0LE_1RE1RG_---1RA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 3 0 0). Time Qed.

Lemma nonhalt45: ~halts (TM_from_str "1RB1RE_1LC0LG_---1LD_1RE1RB_1RF0RA_1LG0LC_0LA1LB") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 5 3200 1 1 0 0). Time Qed.

