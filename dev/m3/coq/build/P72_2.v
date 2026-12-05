From BusyCoq Require Import CTL72.

Lemma nonhalt3: ~halts (TM_from_str "1RB0LA_1RC0LA_0LD1LF_1LB1LE_---1LC_0LA1RG_0LA0RG") c0.
Proof. solve_cert (RWL_mod_FAR 200000 100000 3 3200 1 2 4 0). Time Qed.

Lemma nonhalt7: ~halts (TM_from_str "1RB0LC_1LA1LE_1LD---_0RE1LG_1RF1RD_1LA0RD_0LD0LB") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 2 0 0). Time Qed.

Lemma nonhalt11: ~halts (TM_from_str "1RB0LD_1RC0RD_1LD---_1RE1LD_1LG0RF_0RG0LE_1RA1LG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 7 0 0). Time Qed.

Lemma nonhalt15: ~halts (TM_from_str "1RB0LF_1LC0RD_1RD0LB_1RE1RA_1LA1RF_0LC0RG_0RC---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 5 0 0). Time Qed.

Lemma nonhalt19: ~halts (TM_from_str "1RB0RA_1LC0LG_1LD0LB_0RE0LE_1LB0LF_1RA---_1LB0RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 3 3200 1 2 0 0). Time Qed.

Lemma nonhalt23: ~halts (TM_from_str "1RB0RC_0RC1RF_0LD0RE_1LE1RA_0LG1RB_0RD---_1RF0LA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt27: ~halts (TM_from_str "1RB0RF_0LC1RF_---1RD_0LE1LB_1RG1LF_1RA0LD_0RE1RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 6 3200 1 1 0 0). Time Qed.

Lemma nonhalt31: ~halts (TM_from_str "1RB1LC_0LA1LB_0LD1RB_1LE---_0RF1RE_0LC1RG_1RF0RG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 4 0 0). Time Qed.

Lemma nonhalt35: ~halts (TM_from_str "1RB1LD_1RC0RE_0LD0RG_1LF1LB_---0LD_0RD1LD_1LD1RA") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 12 3200 1 7 0 0). Time Qed.

Lemma nonhalt39: ~halts (TM_from_str "1RB1LG_1LC0RA_1LD1LC_1LE0LD_0LF0LB_1LA1LD_1RB---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 10 3200 1 4 0 0). Time Qed.

Lemma nonhalt43: ~halts (TM_from_str "1RB1RD_1LC1RA_0LE1LA_1RC0RF_---0LC_1RG1RB_0RB1RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 1 0 0). Time Qed.

Lemma nonhalt47: ~halts (TM_from_str "1RB1RG_0RC1RF_1RD---_1LE0RG_0LB1LE_1RA0LD_0RA0LE") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 2 0 0). Time Qed.

