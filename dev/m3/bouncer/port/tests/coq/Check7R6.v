From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List. Open Scope string.
Import ListNotations.
Import Bouncers72.
Definition np (l : list (N * N)) : list (nat * nat) := map (fun '(a, b) => (N.to_nat a, N.to_nat b)) l.
Definition vb (s : string) (d : dir) (n0 n1 : N) (sp sh : list (N * N)) : bool :=
  verify_bouncer (TM_from_str s) d (N.to_nat n0) (N.to_nat n1) (np sp) (np sh).

(* 1RB0LF_1RC0LA_0RB1RE_1LA1LB_---0RA_1LB0RF *)
Lemma cert_0 : vb "1RB0LF_1RC0LA_0RB1RE_1LA1LB_---0RA_1LB0RF_------" R 3%N 2%N [(0, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RE_0RA0RC_0RB---_0RF1LF_1RE0RD_0RD0RC *)
Lemma cert_1 : vb "1RB1RE_0RA0RC_0RB---_0RF1LF_1RE0RD_0RD0RC_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RC_1LB0RF_1LB---_1LB1RF_1RA0LC_1LD0LC *)
Lemma cert_2 : vb "1RB1RC_1LB0RF_1LB---_1LB1RF_1RA0LC_1LD0LC_------" L 8%N 2%N [(2, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LE_1RC0RE_0LC1RB_0LF1LC_---1RE_1LA1LF *)
Lemma cert_3 : vb "1RB0LE_1RC0RE_0LC1RB_0LF1LC_---1RE_1LA1LF_------" R 5%N 3%N [(2, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LC_1LB0LF_---1RD_1LE0RF_1RD1LB_1RA0LB *)
Lemma cert_4 : vb "1RB0LC_1LB0LF_---1RD_1LE0RF_1RD1LB_1RA0LB_------" L 16%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LF_1RA0RF_0RA1LC_1LF1RC_---0LD_1RE1RF *)
Lemma cert_5 : vb "1RB1LF_1RA0RF_0RA1LC_1LF1RC_---0LD_1RE1RF_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RC_1LE1RD_1LD1LC_---1RB_0LD1RD_1LF1LB *)
Lemma cert_6 : vb "1RB1RC_1LE1RD_1LD1LC_---1RB_0LD1RD_1LF1LB_------" R 4%N 3%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LC_0LB1RA_1RE1RE_1LE0RE_---0LB_1RB0LC *)
Lemma cert_7 : vb "1RB0LC_0LB1RA_1RE1RE_1LE0RE_---0LB_1RB0LC_------" R 4%N 3%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0RF0RD_1LA1LC_1RA1RA_1RB0LB_0LA0RF *)
Lemma cert_8 : vb "1RB---_0RF0RD_1LA1LC_1RA1RA_1RB0LB_0LA0RF_------" R 5%N 3%N [(2, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RB_0LF0LD_0LF0RB_1RD1RA_0RB1LB_---0RD *)
Lemma cert_9 : vb "1RB0RB_0LF0LD_0LF0RB_1RD1RA_0RB1LB_---0RD_------" R 5%N 1%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_1LB0RB_0LF1RB_0RE1RB_0RD1LF_---0RC *)
Lemma cert_10 : vb "1RB0RE_1LB0RB_0LF1RB_0RE1RB_0RD1LF_---0RC_------" L 10%N 2%N [(4, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LD_0RA0RF_1RD1RF_0LB1LD_0RF---_0RB0LF *)
Lemma cert_11 : vb "1RB0LD_0RA0RF_1RD1RF_0LB1LD_0RF---_0RB0LF_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0LC0RE_1LA0RF_1RD1RF_1RD0LE_0RF0RC *)
Lemma cert_12 : vb "1RB---_0LC0RE_1LA0RF_1RD1RF_1RD0LE_0RF0RC_------" R 5%N 1%N [(2, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RA_0RC0LE_1RB1RF_---0RA_1LF1RC_0RB1RD *)
Lemma cert_13 : vb "1RB0RA_0RC0LE_1RB1RF_---0RA_1LF1RC_0RB1RD_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LF_0LC1LF_0LE0LB_0LA---_0LF1RD_0RD0LB *)
Lemma cert_14 : vb "1RB1LF_0LC1LF_0LE0LB_0LA---_0LF1RD_0RD0LB_------" L 14%N 8%N [(5, 4)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LD_0LE0LE_0LA1LA_1RD1LB_---0LA_0LB0LC *)
Lemma cert_15 : vb "1RB1LD_0LE0LE_0LA1LA_1RD1LB_---0LA_0LB0LC_------" L 12%N 6%N [(3, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RB_0RF---_1RC1LE_1RE1LE_1LD0RE_0LD0RE *)
Lemma cert_16 : vb "1RB1RB_0RF---_1RC1LE_1RE1LE_1LD0RE_0LD0RE_------" R 12%N 3%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RB_0RC1LD_1LF0RC_0LC1LB_---0RA_1LB1RF *)
Lemma cert_17 : vb "1RB1RB_0RC1LD_1LF0RC_0LC1LB_---0RA_1LB1RF_------" R 24%N 5%N [(7, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LB_1LD0RE_1LA1LB_1LB0LE_0LE0RB_1LC--- *)
Lemma cert_18 : vb "1RB0LB_1LD0RE_1LA1LB_1LB0LE_0LE0RB_1LC---_------" L 6%N 2%N [(2, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RE_1RA1LC_0LB0RF_1RE1RC_1RB0RE_0RD--- *)
Lemma cert_19 : vb "1RB1RE_1RA1LC_0LB0RF_1RE1RC_1RB0RE_0RD---_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LB_0RD0RA_1LB0LE_0RE1LE_0RA1RE_---1LF *)
Lemma cert_20 : vb "1RB1LB_0RD0RA_1LB0LE_0RE1LE_0RA1RE_---1LF_------" R 5%N 4%N [(1, 4)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LE_0RE0RA_0LA0LD_1LF---_1LC0LE_1RF0LF *)
Lemma cert_21 : vb "1RB0LE_0RE0RA_0LA0LD_1LF---_1LC0LE_1RF0LF_------" R 56%N 1%N [(11, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_0LD1RF_1RC0LE_0RE0RA_0LE0RB_0RB1LC *)
Lemma cert_22 : vb "1RB---_0LD1RF_1RC0LE_0RE0RA_0LE0RB_0RB1LC_------" R 4%N 3%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RB_1RB0RF_0LE1LA_1LE0RA_0RB1RA_---1LB *)
Lemma cert_23 : vb "1RB1RB_1RB0RF_0LE1LA_1LE0RA_0RB1RA_---1LB_------" R 2%N 1%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RF_1LD0LB_1LC1RB_1RF1LB_---1RE_1LD1LC *)
Lemma cert_24 : vb "1RB0RF_1LD0LB_1LC1RB_1RF1LB_---1RE_1LD1LC_------" L 10%N 6%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RC_0RB0LD_1RA1LF_---1RE_1LB1RB_0LD1RC *)
Lemma cert_25 : vb "1RB0RC_0RB0LD_1RA1LF_---1RE_1LB1RB_0LD1RC_------" R 2%N 1%N [(0, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RB_1LE1RA_1LE---_1RD1LA_1LE0RF_1LE1RC *)
Lemma cert_26 : vb "1RB0RB_1LE1RA_1LE---_1RD1LA_1LE0RF_1LE1RC_------" R 7%N 3%N [(2, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LE_0RB0RF_0LE0RC_1RE0RF_1RB0LA_---0LA *)
Lemma cert_27 : vb "1RB0LE_0RB0RF_0LE0RC_1RE0RF_1RB0LA_---0LA_------" R 2%N 1%N [(0, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_1RD---_0RA0LC_0LF1LB_0LA0LA_1RE1RB *)
Lemma cert_28 : vb "1RB0RE_1RD---_0RA0LC_0LF1LB_0LA0LA_1RE1RB_------" R 5%N 3%N [(2, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LE_1RA1LC_1LA1RC_1RC0RA_1RA1LF_---1RA *)
Lemma cert_29 : vb "1RB0LE_1RA1LC_1LA1RC_1RC0RA_1RA1LF_---1RA_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1LD_1RA1LD_0RD1LE_---1RF_0RC1RA_1RF0RE *)
Lemma cert_30 : vb "1RB1LD_1RA1LD_0RD1LE_---1RF_0RC1RA_1RF0RE_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LF_1RB1LF_1RB0RB_---1RD_1LB0LF_1RC1RE *)
Lemma cert_31 : vb "1RB0LF_1RB1LF_1RB0RB_---1RD_1LB0LF_1RC1RE_------" R 2%N 1%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RE_1RB1LF_---1LE_0LD1LD_0LF0RE_0RC0RA *)
Lemma cert_32 : vb "1RB0RE_1RB1LF_---1LE_0LD1LD_0LF0RE_0RC0RA_------" R 2%N 1%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_0RA1RC_0LF0RD_---0RE_0LC0RD_1LE0LC *)
Lemma cert_33 : vb "1RB1RA_0RA1RC_0LF0RD_---0RE_0LC0RD_1LE0LC_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LB_0RB0LC_---0LA_1RC1LF_0LC1RA_1RA1LF *)
Lemma cert_34 : vb "1RB0LB_0RB0LC_---0LA_1RC1LF_0LC1RA_1RA1LF_------" R 2%N 1%N [(0, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RA_0LC1LA_0LB0RC_1RA1RE_0LD0RC_---1RA *)
Lemma cert_35 : vb "1RB1RA_0LC1LA_0LB0RC_1RA1RE_0LD0RC_---1RA_------" L 8%N 2%N [(3, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB---_1LE0RE_1LD0LE_1LA1RB_1LB1LF_0LF0LA *)
Lemma cert_36 : vb "1RB---_1LE0RE_1LD0LE_1LA1RB_1LB1LF_0LF0LA_------" L 6%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0LF_1LB0RA_---0LC_0LC0LA_0RB0RB_0RA0RD *)
Lemma cert_37 : vb "1RB0LF_1LB0RA_---0LC_0LC0LA_0RB0RB_0RA0RD_------" R 6%N 5%N [(1, 1)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB1RD_1RA1RC_1LA1LA_1RA1LB_0LF---_1RB1LE *)
Lemma cert_38 : vb "1RB1RD_1RA1RC_1LA1LA_1RA1LB_0LF---_1RB1LE_------" R 3%N 2%N [(1, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
(* 1RB0RC_1LB0RB_1LD0LB_---0LC_1LC0LC_0RA1RC *)
Lemma cert_39 : vb "1RB0RC_1LB0RB_1LD0LB_---0LC_1LC0LC_0RA1RC_------" L 10%N 2%N [(4, 2)]%N []%N = true.
Proof. Time lazy. reflexivity. Time Qed.
