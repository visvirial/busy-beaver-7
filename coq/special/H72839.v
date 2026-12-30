(* Halting of 1RB1LE_1LC1LB_0RD1RC_1LA1RD_---1LF_0RG0LA_1LA1RG after about 6.9 * 10^18 steps.
   The structure (rule Z and the three cases for T) was found by ctpoyo with GPT-6.3 Astra (bbchallenge #bb7,
   2026-12-26, proof_72839.md); this is an independent Coq proof of it. *)
From BusyCoq Require Import Individual72.
Require Import String Lia PeanoNat. Open Scope string.

Definition tm := Eval compute in (TM_from_str "1RB1LE_1LC1LB_0RD1RC_1LA1RD_---1LF_0RG0LA_1LA1RG").
Notation "c -->* c'" := (c -[ tm ]->* c') (at level 40).

(* scans *)
Lemma G_scan n l r : l {{G}}> [1]^^n *> r -->* l <* [1]^^n {{G}}> r.
Proof. shift_rule. execute. Qed.
Lemma C_scan n l r : l {{C}}> [1]^^n *> r -->* l <* [1]^^n {{C}}> r.
Proof. shift_rule. execute. Qed.
Lemma D_scan n l r : l {{D}}> [1]^^n *> r -->* l <* [1]^^n {{D}}> r.
Proof. shift_rule. execute. Qed.

Lemma one3 k (r:Stream Sym) : [1;1;1]^^k *> r = [1]^^(k*3) *> r.
Proof. rewrite lpow_mul. reflexivity. Qed.
Lemma one1 k (r:Stream Sym) : [1]^^k *> 1 >> r = 1 >> [1]^^k *> r.
Proof. exact (lpow_shift' _ k [1] r). Qed.
Lemma u1 k (r:Stream Sym) : [1;1;0]^^k *> 1 >> 1 >> 0 >> r = 1 >> 1 >> 0 >> [1;1;0]^^k *> r.
Proof. exact (lpow_shift' _ k [1;1;0] r). Qed.

Lemma g1 k (s:Stream Sym) : [1;1;1]^^(S k) *> 1 >> s = [1]^^(4 + k*3) *> s.
Proof. rewrite one3, one1. reflexivity. Qed.
Lemma B_scan n l r : l <* [1]^^n <{{B}} r -->* l <{{B}} [1]^^n *> r.
Proof. shift_rule. execute. Qed.

(* one group E1 F1 A1: three cells to the left *)
Lemma groups k : forall l r, l <* [1;1;1]^^k {{E}}> 1 >> r -->* l {{E}}> [1;1;0]^^k *> 1 >> r.
Proof.
  induction k as [|k IH]; intros; [finish|]. cbn [lpow]. rewrite !Str_app_assoc.
  do 3 step. follow IH. rewrite u1. finish.
Qed.

(* the middle segment of Z *)
Lemma middle k l r : l << 0 {{E}}> [1;1;1]^^k *> 1 >> 1 >> 0 >> r -->* l << 0 {{E}}> [1;1;0]^^k *> 1 >> 1 >> 1 >> r.
Proof.
  rewrite one3, !one1. do 2 step. follow (G_scan (2 + k*3) (l << 0) (0 >> r)).
  do 2 step. rewrite <- one3. apply groups.
Qed.

(* Z: 0 [E] (110)^k -> 0 [E] (111)^k; the second part starts six steps later *)
Lemma Z k : forall l r, l << 0 {{E}}> [1;1;0]^^k *> r -->* l << 0 {{E}}> [1;1;1]^^k *> r.
Proof.
  induction k as [|k IH]; intros; [finish|]. cbn [lpow]. rewrite !Str_app_assoc. cbn [Str_app].
  rewrite <- u1. follow IH. follow middle. follow IH.
  change (1 >> 1 >> 1 >> r) with ([1;1;1] *> r). rewrite lpow_shift'. finish.
Qed.
Lemma Z' k : forall l r, l << 0 {{E}}> 1 >> 1 >> 1 >> [1;1;0]^^k *> r -->* l << 0 {{E}}> 1 >> 1 >> 1 >> [1;1;1]^^k *> r.
Proof.
  induction k as [|k IH]; intros; [finish|]. cbn [lpow]. rewrite !Str_app_assoc. cbn [Str_app].
  rewrite <- u1. follow IH. follow (middle (S k)). follow (Z (S k)). cbn [lpow]. rewrite !Str_app_assoc.
  change (1 >> 1 >> 1 >> r) with ([1;1;1] *> r). rewrite lpow_shift'. finish.
Qed.

Definition H m r := 0inf <* [1]^^r {{A}}> 0 >> 0 >> [1;1;0]^^m *> 1 >> 1 >> 1 >> 0inf.
Definition T n := 0inf <* [1]^^n {{E}}> 1 >> 1 >> 1 >> 0inf.   (* a block of n+3 ones *)

Lemma H1 r : H 1 r -->* H 0 (4+r).
Proof. unfold H. cbn. execute. Qed.
Lemma HS m r : H (S (S m)) r -->* H (S m) (4+r).
Proof.
  unfold H. cbn [lpow]. rewrite !Str_app_assoc. cbn [Str_app]. do 11 step.
  set (l := 1 >> 1 >> 1 >> 1 >> [1]^^r *> 0inf).
  follow (Z' m l (1 >> 1 >> 1 >> 0inf)). rewrite one3, !one1. do 2 step.
  follow (G_scan (6 + m*3) (l << 0) 0inf). do 2 step.
  mid (l << 0 << 1 <* [1;1;1]^^(S m) {{E}}> 1 >> 1 >> 1 >> 0inf). { rewrite g1. finish. }
  follow groups. do 2 step. finish.
Qed.
Lemma H0 r : H 0 r -->* T (6+r).
Proof.
  unfold H, T. cbn [lpow Str_app]. do 10 step.
  follow (B_scan (7+r) 0inf 0inf). do 2 step.
  follow (D_scan (8+r) 0inf 0inf). do 2 step. finish.
Qed.
Lemma Hall m : forall r, H m r -->* T (6 + m*4 + r).
Proof.
  induction m as [|m IH]; intros; [apply H0|].
  mid (H m (4+r)); [destruct m; [apply H1 | apply HS]|].
  replace (6 + S m * 4 + r)%nat with (6 + m*4 + (4 + r))%nat by lia. apply IH.
Qed.

Lemma Z0 k (r:Stream Sym) : 0inf {{E}}> [1;1;0]^^k *> r -->* 0inf {{E}}> [1;1;1]^^k *> r.
Proof. pose proof (Z k 0inf r) as X. rewrite <- const_unfold in X. exact X. Qed.
Lemma T0 j : T (j*3) -->* T (1 + j*3).
Proof.
  unfold T. rewrite <- one3. follow groups.
  follow (Z0 j). rewrite one3, !one1. do 2 step.
  follow (G_scan (3 + j*3) 0inf 0inf). do 2 step. finish.
Qed.
Lemma T1 j : T (1 + j*3) -->* T (6 + j*4).
Proof.
  mid (H j 0); [|replace (6 + j*4)%nat with (6 + j*4 + 0)%nat by lia; apply Hall].
  unfold T. cbn [lpow Nat.add]. rewrite Str_app_assoc. cbn [Str_app]. rewrite <- one1, <- one3.
  follow groups. destruct j; cbn [lpow Str_app]; do 2 step; finish.
Qed.
Lemma T2 j : halts tm (T (2 + j*3)).
Proof.
  destruct j as [|j]; (eapply halts_evstep; [|unfold T; cbn [lpow Nat.add]; rewrite !Str_app_assoc; cbn [Str_app];
    rewrite <- !one1, <- one3; follow groups; cbn [lpow Str_app]; do 3 step; apply evstep_refl]);
    eapply halted_halts; constructor.
Qed.
Lemma init : c0 -->* T 3.
Proof. unfold T. cbn. do 20 step. finish. Qed.

(* blocks of 6, 7, 13, 21, 22, 33, 34, 49, 69, 70, 97, 133, 181, 245 ones *)
Theorem halt_72839 : halts (TM_from_str "1RB1LE_1LC1LB_0RD1RC_1LA1RD_---1LF_0RG0LA_1LA1RG") c0.
Proof.
  change (halts tm c0). apply (halts_evstep tm c0 (T (2 + 80*3))); [apply T2|].
  follow init. follow (T0 1). follow (T1 1). follow (T1 3). follow (T0 6). follow (T1 6). follow (T0 10).
  follow (T1 10). follow (T1 15). follow (T0 22). follow (T1 22). follow (T1 31). follow (T1 43). follow (T1 59).
  finish.
Qed.
