From BusyCoq Require Import CTL72.

Lemma nonhalt3: ~halts (TM_from_str "1RB0LA_1RC1RF_1RD0LF_1LE1LF_1RA0RB_1LG0RA_---0LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 2 0 0). Time Qed.

Lemma nonhalt7: ~halts (TM_from_str "1RB0LD_0LC1RA_1LA0RB_1LF1LE_1RD1LD_1RF1RG_---0RC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 0 8 0 0). Time Qed.

Lemma nonhalt11: ~halts (TM_from_str "1RB0LE_0RC0RE_1LD0RA_0RA0LG_1RF1RD_1RC---_0LD1LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 0 8 0 0). Time Qed.

Lemma nonhalt15: ~halts (TM_from_str "1RB0LF_1RC0RA_1LD0LA_---1LE_1LF1LE_1RA1LG_1RB0LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt19: ~halts (TM_from_str "1RB0RA_1LC1RA_0RE0LD_1LC0LF_0RA1LE_---0LG_1RE1LC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt23: ~halts (TM_from_str "1RB0RC_1RC0RE_0LD1RA_1LE1LD_1RA0LF_1RA0LG_---1LD") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 8 3200 1 1 0 0). Time Qed.

Lemma nonhalt27: ~halts (TM_from_str "1RB0RF_1LC0RA_0LD0LB_1RE0RG_1RA---_1RG0LD_0RC0RG") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 3 3200 0 1 0 0). Time Qed.

Lemma nonhalt31: ~halts (TM_from_str "1RB1LC_1RC---_1LD1RF_1RC1LE_0LA0RA_0RG0RC_1RE0LE") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 4 0 0). Time Qed.

Lemma nonhalt35: ~halts (TM_from_str "1RB1LD_1RC0RF_1LD0RC_0LA0LE_0RC0RA_1RE0LG_1LC---") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 1 3200 0 1 0 0). Time Qed.

Lemma nonhalt39: ~halts (TM_from_str "1RB1RA_1LB0RC_0RF0LD_0LE---_1LA1LG_0RB0LA_0RF1LC") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 5 3200 1 1 0 0). Time Qed.

Lemma nonhalt43: ~halts (TM_from_str "1RB1RD_1LC1RA_0LE1LA_1RC0RF_---0LC_1RG1RB_0RB1RF") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 1 0 0). Time Qed.

Lemma nonhalt47: ~halts (TM_from_str "1RB1RG_0RC1RF_1RD---_1LE0RG_0LB1LE_1RA0LD_0RA0LE") c0.
Proof. solve_cert (CPS_LRU_FAR 200000 100000 4 3200 1 2 0 0). Time Qed.

