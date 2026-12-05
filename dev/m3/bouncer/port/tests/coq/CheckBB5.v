From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List. Open Scope string.
Import ListNotations.
Import Bouncers72.
Definition np (l : list (N * N)) : list (nat * nat) := map (fun '(a, b) => (N.to_nat a, N.to_nat b)) l.
Definition vb (s : string) (d : dir) (n0 n1 : N) (sp sh : list (N * N)) : bool :=
  verify_bouncer (TM_from_str s) d (N.to_nat n0) (N.to_nat n1) (np sp) (np sh).

(* 1RB1LE_1RC0LC_1LD0RA_0LA1RA_---0LB *)
Lemma cert_0 : vb "1RB1LE_1RC0LC_1LD0RA_0LA1RA_---0LB_------_------" R 16%N 17%N [(1, 6)]%N [(0, 10); (0, 6)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RD_1LC1LE_1RA1LB_---0RC_1LB0LE *)
Lemma cert_1 : vb "1RB0RD_1LC1LE_1RA1LB_---0RC_1LB0LE_------_------" L 1877%N 1370%N [(18, 20); (8, 10); (4, 5); (3, 5)]%N [(0, 52); (0, 26); (0, 13); (0, 5); (0, 10); (0, 20); (0, 52); (0, 20); (0, 52); (0, 26); (0, 10); (0, 20); (0, 52); (0, 20); (0, 52); (0, 26); (0, 13); (0, 13); (0, 5); (0, 5); (0, 10); (0, 20); (0, 52); (0, 20); (0, 52); (0, 26); (0, 10); (0, 20); (0, 52); (0, 20)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LC_0LA1RC_0LD0LE_1LA1RA_---1LC *)
Lemma cert_2 : vb "1RB0LC_0LA1RC_0LD0LE_1LA1RA_---1LC_------_------" L 14%N 13%N [(0, 2); (2, 1)]%N [(0, 4); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0RC0RA_0LD0RD_1LE0LE_0LA0LB *)
Lemma cert_3 : vb "1RB---_0RC0RA_0LD0RD_1LE0LE_0LA0LB_------_------" L 44%N 37%N [(5, 4)]%N [(1, 18); (1, 8)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LC_1LB1RA_---1LA_0RC1LD_0RB1RC *)
Lemma cert_4 : vb "1RB0LC_1LB1RA_---1LA_0RC1LD_0RB1RC_------_------" R 8%N 9%N [(1, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1LE1LD_0LB0LE_0LE---_1RA1LE *)
Lemma cert_5 : vb "1RB1RA_1LE1LD_0LB0LE_0LE---_1RA1LE_------_------" R 7%N 8%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LA_1RE1RD_1LC1RA_1RC0RC_0RD--- *)
Lemma cert_6 : vb "1RB1LA_1RE1RD_1LC1RA_1RC0RC_0RD---_------_------" R 34%N 25%N [(5, 2)]%N [(0, 2); (1, 6)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LE_0RC0RB_1LD0LA_1LC1RB_---1LA *)
Lemma cert_7 : vb "1RB0LE_0RC0RB_1LD0LA_1LC1RB_---1LA_------_------" R 47%N 18%N [(6, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RE_1LC1RB_1LA1LC_1RE---_0RE1RD *)
Lemma cert_8 : vb "1RB1RE_1LC1RB_1LA1LC_1RE---_0RE1RD_------_------" R 8%N 9%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_1RD0LE_0RE1RA_1LE0LB_1RC1LB *)
Lemma cert_9 : vb "1RB---_1RD0LE_0RE1RA_1LE0LB_1RC1LB_------_------" L 157%N 117%N [(7, 8)]%N [(0, 8); (1, 16); (0, 8); (2, 32)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_0LE---_0RA1LC_0RA1RC_0RE1LC *)
Lemma cert_10 : vb "1RB1RA_0LE---_0RA1LC_0RA1RC_0RE1LC_------_------" R 13%N 9%N [(2, 1)]%N [(0, 1); (0, 1)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LE_1RC1RB_1LA1LC_0LB0RC_---1RC *)
Lemma cert_11 : vb "1RB1LE_1RC1RB_1LA1LC_0LB0RC_---1RC_------_------" R 13%N 14%N [(1, 4)]%N [(0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0LC1RD_1LA1LC_0LA1RB_1LA0RB *)
Lemma cert_12 : vb "1RB---_0LC1RD_1LA1LC_0LA1RB_1LA0RB_------_------" L 12%N 10%N [(2, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RD_0RC1RB_0LE1RD_---1RB_1RC1LE *)
Lemma cert_13 : vb "1RB1RD_0RC1RB_0LE1RD_---1RB_1RC1LE_------_------" L 18%N 13%N [(2, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LA_1LA1RE_0LB0RA_0LB1LD_---1RB *)
Lemma cert_14 : vb "1RB1LA_1LA1RE_0LB0RA_0LB1LD_---1RB_------_------" R 6%N 7%N [(1, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_1RC1LD_0LE0RC_0LC0LA_1LE1LD *)
Lemma cert_15 : vb "1RB---_1RC1LD_0LE0RC_0LC0LA_1LE1LD_------_------" L 12%N 9%N [(2, 1)]%N [(0, 1); (0, 1)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1LC---_1RA1LC_0LC0RA_1LA1LC *)
Lemma cert_16 : vb "1RB1RA_1LC---_1RA1LC_0LC0RA_1LA1LC_------_------" R 7%N 8%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0LD0RA_1LD0LD_1RE0LC_0RA0RA *)
Lemma cert_17 : vb "1RB---_0LD0RA_1LD0LD_1RE0LC_0RA0RA_------_------" L 12%N 10%N [(2, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1LE---_0RE1LC_0RA1RA_1RD1LE *)
Lemma cert_18 : vb "1RB1RA_1LE---_0RE1LC_0RA1RA_1RD1LE_------_------" R 7%N 8%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_0LD1RB_---0LE_1LC1LE_1RA0LD *)
Lemma cert_19 : vb "1RB0RE_0LD1RB_---0LE_1LC1LE_1RA0LD_------_------" L 42%N 32%N [(5, 4)]%N [(0, 4); (3, 10)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RB_1LD0RA_1RA---_0LC1LB_1RB0LE *)
Lemma cert_20 : vb "1RB1RB_1LD0RA_1RA---_0LC1LB_1RB0LE_------_------" R 72%N 52%N [(7, 6)]%N [(0, 6); (0, 6); (0, 6); (0, 6)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1LD1RB_0RA0RA_---1LE_1RB0LB *)
Lemma cert_21 : vb "1RB1RA_1LD1RB_0RA0RA_---1LE_1RB0LB_------_------" R 6%N 7%N [(1, 2)]%N [(0, 4); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RE_0LA1RD_1LC1RA_0RC---_0RC0RE *)
Lemma cert_22 : vb "1RB1RE_0LA1RD_1LC1RA_0RC---_0RC0RE_------_------" R 17%N 10%N [(1, 1); (2, 1)]%N [(0, 1); (0, 1)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0RD0LE_1LE0RA_1RC1RB_1RE0LC *)
Lemma cert_23 : vb "1RB---_0RD0LE_1LE0RA_1RC1RB_1RE0LC_------_------" L 27%N 21%N [(5, 4)]%N [(0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_1RD1LE_1LD0LC_1LB1RD_---1LB *)
Lemma cert_24 : vb "1RB0RE_1RD1LE_1LD0LC_1LB1RD_---1LB_------_------" L 14%N 11%N [(3, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LA_1RD1RC_0LA0RA_1RC---_1RC0LA *)
Lemma cert_25 : vb "1RB1LA_1RD1RC_0LA0RA_1RC---_1RC0LA_------_------" L 47%N 31%N [(4, 4)]%N [(1, 8); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_1LC0RA_1RB0LB_1LC0LD_0LC0LE *)
Lemma cert_26 : vb "1RB---_1LC0RA_1RB0LB_1LC0LD_0LC0LE_------_------" R 9%N 10%N [(1, 4)]%N [(0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RE_0RD1LB_1RD0RB_1LA0LA_---1RD *)
Lemma cert_27 : vb "1RB1RE_0RD1LB_1RD0RB_1LA0LA_---1RD_------_------" L 24%N 19%N [(3, 2)]%N [(1, 6); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0LD1RD_1RC0RB_1LE0RB_1LA1LD *)
Lemma cert_28 : vb "1RB---_0LD1RD_1RC0RB_1LE0RB_1LA1LD_------_------" L 20%N 18%N [(2, 2)]%N [(0, 2); (0, 2); (0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1LB1LE_1RD1LA_---0LD_1RC1LE *)
Lemma cert_29 : vb "1RB1RA_1LB1LE_1RD1LA_---0LD_1RC1LE_------_------" R 9%N 10%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_1LE1RB_0LE0RD_1LA1LD_1LA1RD *)
Lemma cert_30 : vb "1RB---_1LE1RB_0LE0RD_1LA1LD_1LA1RD_------_------" R 10%N 11%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RC_1LC0LA_1RE1LB_1RD1LB_---1RB *)
Lemma cert_31 : vb "1RB0RC_1LC0LA_1RE1LB_1RD1LB_---1RB_------_------" L 20%N 19%N [(2, 4)]%N [(1, 8); (1, 8)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LD_0LC---_1LE1LB_0LC0RE_1RD0RE *)
Lemma cert_32 : vb "1RB0LD_0LC---_1LE1LB_0LC0RE_1RD0RE_------_------" R 27%N 19%N [(5, 4)]%N [(0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LE_1RD0LD_1LB1LC_0LA1RB_---0LA *)
Lemma cert_33 : vb "1RB1LE_1RD0LD_1LB1LC_0LA1RB_---0LA_------_------" L 14%N 11%N [(3, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LE_1RD0LE_0RD1LB_0LA1RB_---0LA *)
Lemma cert_34 : vb "1RB1LE_1RD0LE_0RD1LB_0LA1RB_---0LA_------_------" L 14%N 11%N [(3, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LA_0RE1RD_1LA---_1RC0RA_0LD1LD *)
Lemma cert_35 : vb "1RB1LA_0RE1RD_1LA---_1RC0RA_0LD1LD_------_------" R 80%N 51%N [(7, 6)]%N [(0, 6); (1, 12)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LB_1LA0RD_0RC0RD_1RB0LE_0LE--- *)
Lemma cert_36 : vb "1RB0LB_1LA0RD_0RC0RD_1RB0LE_0LE---_------_------" R 9%N 10%N [(1, 4)]%N [(0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0LE1RB_1RB1RD_0LD1LA_1LA1LE *)
Lemma cert_37 : vb "1RB---_0LE1RB_1RB1RD_0LD1LA_1LA1LE_------_------" L 12%N 10%N [(2, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LD_1RE1RB_1LA1LC_---1LD_0LC0LD *)
Lemma cert_38 : vb "1RB1LD_1RE1RB_1LA1LC_---1LD_0LC0LD_------_------" L 18%N 14%N [(3, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_1RD0LC_0LE0LE_0LB0RA_1LB--- *)
Lemma cert_39 : vb "1RB0RE_1RD0LC_0LE0LE_0LB0RA_1LB---_------_------" L 17%N 13%N [(3, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LE_1LE1RB_---0LC_1RE1LC_0RD1LA *)
Lemma cert_40 : vb "1RB1LE_1LE1RB_---0LC_1RE1LC_0RD1LA_------_------" R 6%N 7%N [(1, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RC_0LE0RA_0RA---_1RA1RA_0RD1LB *)
Lemma cert_41 : vb "1RB1RC_0LE0RA_0RA---_1RA1RA_0RD1LB_------_------" R 35%N 30%N [(3, 4)]%N [(0, 4); (0, 4); (0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LC_0RD---_1RB0RD_1LD0LA_1RA0RC *)
Lemma cert_42 : vb "1RB1LC_0RD---_1RB0RD_1LD0LA_1RA0RC_------_------" L 24%N 21%N [(3, 2)]%N [(1, 6); (1, 8)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LE_0LE0RD_0RA1LD_0LC---_0LE1LD *)
Lemma cert_43 : vb "1RB0LE_0LE0RD_0RA1LD_0LC---_0LE1LD_------_------" L 15%N 13%N [(3, 2)]%N [(0, 4); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LA_0LA1RD_1RA---_1RC1RD_0LA0LD *)
Lemma cert_44 : vb "1RB1LA_0LA1RD_1RA---_1RC1RD_0LA0LD_------_------" R 8%N 9%N [(1, 4)]%N [(0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RC_1LE1RE_0LD1RA_1RC1LD_---1RA *)
Lemma cert_45 : vb "1RB1RC_1LE1RE_0LD1RA_1RC1LD_---1RA_------_------" R 19%N 22%N [(1, 4)]%N [(0, 4); (0, 4); (0, 4); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LC_1LE1RC_0LD1RB_0RB1RD_---1LA *)
Lemma cert_46 : vb "1RB0LC_1LE1RC_0LD1RB_0RB1RD_---1LA_------_------" R 6%N 7%N [(1, 2)]%N [(0, 4); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RE_0RD0RB_0LB1RB_1LD1LA_---0RE *)
Lemma cert_47 : vb "1RB1RE_0RD0RB_0LB1RB_1LD1LA_---0RE_------_------" R 9%N 10%N [(0, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_0RD1LB_1LD---_1LC0LA_0LB1LB *)
Lemma cert_48 : vb "1RB1RA_0RD1LB_1LD---_1LC0LA_0LB1LB_------_------" L 49%N 29%N [(5, 2)]%N [(1, 6); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_1LE0RD_0RC---_1LC1RB_0RD1LB *)
Lemma cert_49 : vb "1RB0RE_1LE0RD_0RC---_1LC1RB_0RD1LB_------_------" L 13%N 11%N [(3, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1RC---_1LD1LC_0RA1RE_0RD0LC *)
Lemma cert_50 : vb "1RB1RA_1RC---_1LD1LC_0RA1RE_0RD0LC_------_------" L 23%N 17%N [(3, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_1LE0RA_1RC0RA_1RD1LE_1RC0LD *)
Lemma cert_51 : vb "1RB---_1LE0RA_1RC0RA_1RD1LE_1RC0LD_------_------" R 13%N 14%N [(1, 4)]%N [(2, 12); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1LD---_1RD1RC_1RA1LD_0LB1LA *)
Lemma cert_52 : vb "1RB1RA_1LD---_1RD1RC_1RA1LD_0LB1LA_------_------" R 7%N 8%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_0LC---_1RA1LC_0RE1RA_1RC0RE *)
Lemma cert_53 : vb "1RB1RA_0LC---_1RA1LC_0RE1RA_1RC0RE_------_------" R 6%N 7%N [(1, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_1LD---_1RE1LA_1LE1LB_0RA0LC *)
Lemma cert_54 : vb "1RB0RE_1LD---_1RE1LA_1LE1LB_0RA0LC_------_------" R 40%N 28%N [(5, 4)]%N [(0, 4); (0, 8)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RB_1LE1LC_0LC1LD_1LC---_0LA1RE *)
Lemma cert_55 : vb "1RB0RB_1LE1LC_0LC1LD_1LC---_0LA1RE_------_------" L 30%N 21%N [(3, 2)]%N [(0, 2); (1, 6)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LC_0LD1RB_---0RD_1RA0LE_1LA1LE *)
Lemma cert_56 : vb "1RB0LC_0LD1RB_---0RD_1RA0LE_1LA1LE_------_------" L 10%N 8%N [(1, 1); (2, 1)]%N [(0, 1); (0, 1)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RD_0RD0RB_---1LA_1LD0RC_1LA1LB *)
Lemma cert_57 : vb "1RB1RD_0RD0RB_---1LA_1LD0RC_1LA1LB_------_------" R 9%N 10%N [(0, 2)]%N [(0, 2); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LB_0RC0RB_0LE0RD_---1LA_1LE1LB *)
Lemma cert_58 : vb "1RB0LB_0RC0RB_0LE0RD_---1LA_1LE1LB_------_------" R 22%N 13%N [(2, 1)]%N [(0, 1); (0, 1)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RC_1LE0RA_1LA---_1LB1LE_0RA0LB *)
Lemma cert_59 : vb "1RB0RC_1LE0RA_1LA---_1LB1LE_0RA0LB_------_------" R 38%N 27%N [(5, 4)]%N [(0, 4); (1, 8)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_1LC0RC_0RD1LC_1RA0LD_0RE1RC *)
Lemma cert_60 : vb "1RB---_1LC0RC_0RD1LC_1RA0LD_0RE1RC_------_------" L 93%N 41%N [(9, 2)]%N [(0, 6); (0, 2)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RD_1LA1RE_1LA1LA_---1LC_1RA1RE *)
Lemma cert_61 : vb "1RB1RD_1LA1RE_1LA1LA_---1LC_1RA1RE_------_------" R 10%N 11%N [(1, 4)]%N [(1, 12); (0, 4)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_1LE1RD_0LE1LD_1RE---_1RA1LE *)
Lemma cert_62 : vb "1RB1RA_1LE1RD_0LE1LD_1RE---_1RA1LE_------_------" R 7%N 8%N [(1, 3)]%N [(0, 3); (0, 3)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LA_1RE1RB_1RA0LA_0LD1RA_0LC--- *)
Lemma cert_63 : vb "1RB1LA_1RE1RB_1RA0LA_0LD1RA_0LC---_------_------" L 12%N 9%N [(1, 1)]%N [(0, 1); (0, 1)]%N = true.
Proof. Time lazy. reflexivity. Time Qed.
