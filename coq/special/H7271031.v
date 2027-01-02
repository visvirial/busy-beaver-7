(* Halting of 1RB1RA_1RC1LB_1LD0LF_1LG0LE_---1LF_1LD0RC_0RA0LC, after about 10^957878 steps (an estimate, not proven).
   calr3 found that the machine halts and how it works, and proved it first, in Lean 4
   (https://github.com/calr3/busy-beaver-research, bb7-holdout-halts; MIT License, Copyright (c) 2027 calr3, see
   LICENSES/calr3-busy-beaver-research-MIT.txt). This is a separate Coq proof with the same rules; the identity
   f^k (3^k a + b) = 4^k a + f^k b, which makes the computation possible, is also from that proof.

   On a tape 1^n the machine does nothing but replace n by f^(n/3) 6 until n mod 3 = 2, where it halts
   (f (3j) = 4j+6, f (3j+1) = 4j+7, f (3j+2) = 4j+6). The values of n are 0, 6, 22, 138, 11500158 and f^3833386 6, a number of
   about 1.6 million bits. The theorem at the end reduces the claim to a computation in base 3, which is done in the claim file
   (scripts/gen_special.py), not here. *)
From BusyCoq Require Import Individual72.
From BusyCoq Require Import SubstHalt72.
Require Import String Lia PeanoNat NArith List. Import ListNotations. Open Scope list_scope. Open Scope N_scope.

(** * f *)
Definition f (n : N) : N := 4 * (n / 3) + (if n mod 3 =? 1 then 7 else 6).

Lemma f_split a b : f (3 * a + b) = 4 * a + f b.
Proof.
  unfold f. replace (3 * a + b) with (b + a * 3) by lia.
  rewrite N.div_add, N.Div0.mod_add by discriminate. lia.
Qed.

Definition it (k : nat) (x : N) : N := Nat.iter k f x.
Lemma it_add a b x : it (a + b) x = it a (it b x).
Proof. unfold it. induction a as [|a IH]; [reflexivity|]. change (f (Nat.iter (a + b)%nat f x) = f (Nat.iter a f (Nat.iter b f x))). now rewrite IH. Qed.
Lemma it_split k : forall a b, it k (3 ^ N.of_nat k * a + b) = 4 ^ N.of_nat k * a + it k b.
Proof.
  induction k as [|k IH]; intros a b.
  - change (3 ^ 0 * a + b = 4 ^ 0 * a + b). rewrite !N.pow_0_r. lia.
  - replace (S k) with (k + 1)%nat by lia. rewrite !it_add. change (it 1 ?x) with (f x).
    rewrite Nat2N.inj_add. change (N.of_nat 1) with 1. rewrite !N.pow_add_r, !N.pow_1_r.
    replace (3 ^ N.of_nat k * 3 * a + b) with (3 * (3 ^ N.of_nat k * a) + b) by lia.
    rewrite f_split. replace (4 * (3 ^ N.of_nat k * a) + f b) with (3 ^ N.of_nat k * (4 * a) + f b) by lia.
    rewrite IH. lia.
Qed.

(** * f^k on numbers in base 3.  The split x = 3^k a + b only cuts the list of digits, and products use Karatsuba's method. *)
(* base 3 numerals, lowest digit first *)
Inductive t := Nil | D0 (x : t) | D1 (x : t) | D2 (x : t).
Fixpoint v (x : t) : N :=
  match x with Nil => 0 | D0 x => 3 * v x | D1 x => 3 * v x + 1 | D2 x => 3 * v x + 2 end.
Definition z0 (x : t) := match x with Nil => Nil | _ => D0 x end.
Lemma z0_spec x : v (z0 x) = 3 * v x.
Proof. destruct x; reflexivity. Qed.

Fixpoint inc (x : t) := match x with Nil => D1 Nil | D0 x => D1 x | D1 x => D2 x | D2 x => D0 (inc x) end.
Lemma inc_spec x : v (inc x) = v x + 1.
Proof. induction x; cbn [inc v]; lia. Qed.
Fixpoint dec (x : t) := match x with Nil => Nil | D0 x => D2 (dec x) | D1 x => z0 x | D2 x => D1 x end.
Lemma dec_spec x : 1 <= v x -> v (dec x) = v x - 1.
Proof. induction x; cbn [dec v]; rewrite ?z0_spec; lia. Qed.

Fixpoint add (c : bool) (a b : t) {struct a} : t :=
  match a, b with
  | Nil, _ => if c then inc b else b
  | _, Nil => if c then inc a else a
  | D0 a, D0 b => if c then D1 (add false a b) else z0 (add false a b)
  | D0 a, D1 b => if c then D2 (add false a b) else D1 (add false a b)
  | D0 a, D2 b => if c then z0 (add true a b) else D2 (add false a b)
  | D1 a, D0 b => if c then D2 (add false a b) else D1 (add false a b)
  | D1 a, D1 b => if c then z0 (add true a b) else D2 (add false a b)
  | D1 a, D2 b => if c then D1 (add true a b) else z0 (add true a b)
  | D2 a, D0 b => if c then z0 (add true a b) else D2 (add false a b)
  | D2 a, D1 b => if c then D1 (add true a b) else z0 (add true a b)
  | D2 a, D2 b => if c then D2 (add true a b) else D1 (add true a b)
  end.
Lemma add_spec a : forall c b, v (add c a b) = v a + v b + (if c then 1 else 0).
Proof.
  induction a as [|a IH|a IH|a IH]; intros c [|b|b|b]; destruct c; cbn [add v];
    rewrite ?z0_spec, ?inc_spec; cbn [v]; rewrite ?IH; lia.
Qed.

Fixpoint sub (c : bool) (a b : t) {struct a} : t :=
  match a, b with
  | Nil, _ => Nil
  | _, Nil => if c then dec a else a
  | D0 a, D0 b => if c then D2 (sub true a b) else z0 (sub false a b)
  | D0 a, D1 b => if c then D1 (sub true a b) else D2 (sub true a b)
  | D0 a, D2 b => if c then z0 (sub true a b) else D1 (sub true a b)
  | D1 a, D0 b => if c then z0 (sub false a b) else D1 (sub false a b)
  | D1 a, D1 b => if c then D2 (sub true a b) else z0 (sub false a b)
  | D1 a, D2 b => if c then D1 (sub true a b) else D2 (sub true a b)
  | D2 a, D0 b => if c then D1 (sub false a b) else D2 (sub false a b)
  | D2 a, D1 b => if c then z0 (sub false a b) else D1 (sub false a b)
  | D2 a, D2 b => if c then D2 (sub true a b) else z0 (sub false a b)
  end.
Lemma sub_spec a : forall (c : bool) b, v b + (if c then 1 else 0) <= v a -> v (sub c a b) = v a - v b - (if c then 1 else 0).
Proof.
  induction a as [|a IH|a IH|a IH]; intros c [|b|b|b]; destruct c; cbn [sub v]; intros H;
    rewrite ?z0_spec, ?dec_spec by (cbn [v]; lia); cbn [v]; rewrite ?IH by lia; lia.
Qed.

(** * 4 q + c *)
Inductive cy : Type := y0 | y1 | y2 | y3 | y4 | y5 | y6 | y7.
Definition cv (c : cy) : N := match c with y0 => 0 | y1 => 1 | y2 => 2 | y3 => 3 | y4 => 4 | y5 => 5 | y6 => 6 | y7 => 7 end.
Fixpoint m4 (c : cy) (q : t) : t :=
  match q with
  | Nil => match c with y0 => Nil | y1 => D1 (Nil) | y2 => D2 (Nil) | y3 => D0 (D1 (Nil)) | y4 => D1 (D1 (Nil)) | y5 => D2 (D1 (Nil)) | y6 => D0 (D2 (Nil)) | y7 => D1 (D2 (Nil)) end
  | D0 q => match c with y0 => z0 (m4 y0 q) | y1 => D1 (m4 y0 q) | y2 => D2 (m4 y0 q) | y3 => z0 (m4 y1 q) | y4 => D1 (m4 y1 q) | y5 => D2 (m4 y1 q) | y6 => z0 (m4 y2 q) | y7 => D1 (m4 y2 q) end
  | D1 q => match c with y0 => D1 (m4 y1 q) | y1 => D2 (m4 y1 q) | y2 => z0 (m4 y2 q) | y3 => D1 (m4 y2 q) | y4 => D2 (m4 y2 q) | y5 => z0 (m4 y3 q) | y6 => D1 (m4 y3 q) | y7 => D2 (m4 y3 q) end
  | D2 q => match c with y0 => D2 (m4 y2 q) | y1 => z0 (m4 y3 q) | y2 => D1 (m4 y3 q) | y3 => D2 (m4 y3 q) | y4 => z0 (m4 y4 q) | y5 => D1 (m4 y4 q) | y6 => D2 (m4 y4 q) | y7 => z0 (m4 y5 q) end
  end.
Lemma m4_spec q : forall c, v (m4 c q) = 4 * v q + cv c.
Proof. induction q as [|q IH|q IH|q IH]; intros []; cbn [m4 v cv]; rewrite ?z0_spec; cbn [v]; rewrite ?IH; cbn [cv]; lia. Qed.
Definition ft (x : t) : t := match x with Nil => m4 y6 Nil | D1 q => m4 y7 q | D0 q | D2 q => m4 y6 q end.
Lemma ft_spec x : v (ft x) = f (v x).
Proof.
  destruct x as [|q|q|q]; [reflexivity| | |]; unfold ft; cbn [v]; rewrite m4_spec; cbn [cv].
  - replace (3 * v q) with (3 * v q + 0) by lia. rewrite f_split. reflexivity.
  - rewrite f_split. reflexivity.
  - rewrite f_split. reflexivity.
Qed.

(** * products *)
Definition P3 (m : nat) : N := 3 ^ N.of_nat m.
Lemma P3_S m : P3 (S m) = 3 * P3 m.
Proof. unfold P3. now rewrite Nat2N.inj_succ, N.pow_succ_r'. Qed.
Fixpoint cut (m : nat) (x : t) : t * t :=
  match m with
  | O => (Nil, x)
  | S m => match x with
    | Nil => (Nil, Nil)
    | D0 x => let (l, h) := cut m x in (z0 l, h)
    | D1 x => let (l, h) := cut m x in (D1 l, h)
    | D2 x => let (l, h) := cut m x in (D2 l, h) end end.
Lemma cut_spec m : forall x, v x = v (fst (cut m x)) + P3 m * v (snd (cut m x)).
Proof.
  induction m as [|m IH]; intros x; [change (P3 0) with 1; cbn [cut fst snd v]; lia|].
  rewrite P3_S. destruct x as [|x|x|x]; cbn [cut]; [cbn; lia| | |];
    specialize (IH x); destruct (cut m x) as [l h]; cbn [fst snd] in *; rewrite ?z0_spec; cbn [v]; lia.
Qed.
(* a + 3^m b *)
Fixpoint adds (m : nat) (a b : t) : t :=
  match m with
  | O => add false a b
  | S m => match a with
    | Nil => z0 (adds m Nil b) | D0 a => z0 (adds m a b) | D1 a => D1 (adds m a b) | D2 a => D2 (adds m a b) end end.
Lemma adds_spec m : forall a b, v (adds m a b) = v a + P3 m * v b.
Proof.
  induction m as [|m IH]; intros a b; [change (P3 0) with 1; cbn [adds]; rewrite add_spec; lia|].
  rewrite P3_S. destruct a; cbn [adds v]; rewrite ?z0_spec, ?IH; cbn [v]; lia.
Qed.
Fixpoint mulb (b b2 a : t) : t :=
  match a with
  | Nil => Nil
  | D0 a => z0 (mulb b b2 a)
  | D1 a => add false b (z0 (mulb b b2 a))
  | D2 a => add false b2 (z0 (mulb b b2 a)) end.
Lemma mulb_spec b b2 a : v b2 = 2 * v b -> v (mulb b b2 a) = v a * v b.
Proof. intros H. induction a; cbn [mulb v]; rewrite ?add_spec, ?z0_spec; lia. Qed.
Fixpoint mul (ms : list nat) (a b : t) : t :=
  match ms with
  | [] => mulb b (add false b b) a
  | m :: ms' =>
    let (a0, a1) := cut m a in let (b0, b1) := cut m b in
    match a1, b1 with
    | Nil, Nil => mul ms' a0 b0
    | Nil, _ => match a0 with Nil => Nil | _ => adds m (mul ms' a0 b0) (mul ms' a0 b1) end
    | _, Nil => match b0 with Nil => Nil | _ => adds m (mul ms' a0 b0) (mul ms' a1 b0) end
    | _, _ =>
      let x0 := mul ms' a0 b0 in let x2 := mul ms' a1 b1 in
      let x1 := mul ms' (add false a0 a1) (add false b0 b1) in
      adds m x0 (adds m (sub false x1 (add false x0 x2)) x2)
    end end.
Lemma mul_spec ms : forall a b, v (mul ms a b) = v a * v b.
Proof.
  induction ms as [|m ms IH]; intros a b; [cbn [mul]; apply mulb_spec; rewrite add_spec; lia|]. cbn [mul].
  pose proof (cut_spec m a) as Ha. pose proof (cut_spec m b) as Hb.
  destruct (cut m a) as [a0 a1], (cut m b) as [b0 b1]. cbn [fst snd] in Ha, Hb.
  assert (K : v (adds m (mul ms a0 b0) (adds m (sub false (mul ms (add false a0 a1) (add false b0 b1))
      (add false (mul ms a0 b0) (mul ms a1 b1))) (mul ms a1 b1))) = v a * v b).
  { assert (Q : (v a0 + v a1 + 0) * (v b0 + v b1 + 0) = v a0 * v b0 + v a1 * v b1 + (v a0 * v b1 + v a1 * v b0)) by ring.
    rewrite !adds_spec, sub_spec; rewrite !add_spec, !IH, !add_spec, Q; [|lia].
    replace (v a0 * v b0 + v a1 * v b1 + (v a0 * v b1 + v a1 * v b0) - (v a0 * v b0 + v a1 * v b1 + 0) - 0)
      with (v a0 * v b1 + v a1 * v b0) by lia. rewrite Ha, Hb. ring. }
  assert (K1 : v (adds m (mul ms a0 b0) (mul ms a0 b1)) = v a0 * (v b0 + P3 m * v b1))
    by (rewrite adds_spec, !IH; ring).
  assert (K2 : v (adds m (mul ms a0 b0) (mul ms a1 b0)) = (v a0 + P3 m * v a1) * v b0)
    by (rewrite adds_spec, !IH; ring).
  cbv zeta. destruct a1 eqn:E1, b1 eqn:E2; try exact K; rewrite Ha, Hb.
  1: { rewrite IH. cbn [v]. ring. }
  1-3: destruct a0 eqn:E3; [cbn [v]; lia| | |]; rewrite K1; cbn [v]; ring.
  all: destruct b0 eqn:E3; [cbn [v]; lia| | |]; rewrite K2; cbn [v]; ring.
Qed.

(** * levels: k, 4^k, the cutting points of the products *)
Record lev := Lv { lk : nat; lp : t; lm : list nat }.
Definition ok (l : lev) := v (lp l) = 4 ^ N.of_nat (lk l).
(* levels from the largest down, each k twice the next one *)
Fixpoint okl (k0 k : nat) (ls : list lev) : Prop :=
  match ls with [] => k = k0 | l :: ls' => ok l /\ k = (lk l + lk l)%nat /\ okl k0 (lk l) ls' end.
Lemma ft_it k x : v (Nat.iter k ft x) = it k (v x).
Proof.
  unfold it. induction k as [|k I]; [reflexivity|].
  change (v (ft (Nat.iter k ft x)) = f (Nat.iter k f (v x))). now rewrite ft_spec, I.
Qed.

(* a * b, a cut into blocks of w digits *)
Fixpoint bmul (fuel w : nat) (ms : list nat) (a b : t) : t :=
  match fuel with
  | O => mul ms a b
  | S fuel => let (a0, a1) := cut w a in
    match a1 with Nil => mul ms a0 b | _ => adds w (mul ms a0 b) (bmul fuel w ms a1 b) end end.
Lemma bmul_spec fuel w ms : forall a b, v (bmul fuel w ms a b) = v a * v b.
Proof.
  induction fuel as [|fuel IH]; intros a b; cbn [bmul]; [apply mul_spec|].
  pose proof (cut_spec w a) as H. destruct (cut w a) as [a0 a1]. cbn [fst snd] in H. rewrite H.
  destruct a1; rewrite ?adds_spec, ?IH, ?mul_spec; cbn [v]; lia.
Qed.
Definition width (k : nat) : nat := k + Nat.div2 (Nat.div2 k) + Nat.div2 (Nat.div2 (Nat.div2 (Nat.div2 (Nat.div2 (Nat.div2 k))))) + 4.
(* lk l steps *)
Definition bigb (l : lev) (g : t -> t) (x : t) : t :=
  let (b, a) := cut (lk l) x in
  match a with Nil => g b | _ => add false (bmul 40 (width (lk l)) (lm l) a (lp l)) (g b) end.
Lemma bigb_spec l g : ok l -> (forall x, v (g x) = it (lk l) (v x)) -> forall x, v (bigb l g x) = it (lk l) (v x).
Proof.
  intros O G x. unfold bigb. pose proof (cut_spec (lk l) x) as H. destruct (cut (lk l) x) as [b a]. cbn [fst snd] in H.
  assert (K : v (add false (bmul 40 (width (lk l)) (lm l) a (lp l)) (g b)) = it (lk l) (v x)).
  { rewrite add_spec, bmul_spec, O, G, H. unfold P3. rewrite (N.add_comm (v b)), it_split. lia. }
  destruct a; try exact K. rewrite G, H. cbn [v]. f_equal. lia.
Qed.
Fixpoint Rb (k0 : nat) (ls : list lev) : t -> t :=
  match ls with
  | [] => fun x => Nat.iter k0 ft x
  | l :: ls' => let g := bigb l (Rb k0 ls') in fun x => g (g x) end.
Lemma Rb_spec k0 ls : forall k, okl k0 k ls -> forall x, v (Rb k0 ls x) = it k (v x).
Proof.
  induction ls as [|l ls IH]; intros k H x; cbn [Rb okl] in *; [subst k; apply ft_it|].
  destruct H as (O & -> & H). rewrite it_add, !bigb_spec; auto.
Qed.

(** * building the levels *)
Definition half (m : nat) : nat := Nat.div2 (m + 3).
Fixpoint cuts (fuel lo m : nat) : list nat :=
  match fuel with O => [] | S fuel => if Nat.leb m lo then [] else let h := half m in h :: cuts fuel lo h end.
Definition cutsk (lo k : nat) := cuts 40 lo (k + Nat.div2 (Nat.div2 k) + 4).
Fixpoint blds (lo n k : nat) (p : t) (ls : list lev) : list lev :=
  let l := Lv k p (cutsk lo k) in
  match n with O => l :: ls | S n => blds lo n (k + k) (mul (lm l) p p) (l :: ls) end.
Definition topk (k : nat) (ls : list lev) : nat := match ls with [] => k | l :: _ => lk l + lk l end.
Lemma blds_ok lo n k0 : forall k p ls, okl k0 k ls -> v p = 4 ^ N.of_nat k ->
  okl k0 (topk k0 (blds lo n k p ls)) (blds lo n k p ls).
Proof.
  induction n as [|n IH]; intros k p ls O P; cbn [blds]; cbv zeta.
  - cbn [okl]. unfold ok, topk. cbn [lp lk]. auto.
  - apply IH; [cbn [okl lk]; unfold ok; cbn [lp lk]; auto|]. rewrite mul_spec, P, Nat2N.inj_add, N.pow_add_r. reflexivity.
Qed.
Definition levels (lo n k0 : nat) : list lev := blds lo n k0 (Nat.iter k0 (m4 y0) (D1 Nil)) [].
Lemma levels_ok lo n k0 : okl k0 (topk k0 (levels lo n k0)) (levels lo n k0).
Proof.
  apply blds_ok; [reflexivity|]. induction k0 as [|k I]; [reflexivity|].
  change (v (m4 y0 (Nat.iter k (m4 y0) (D1 Nil))) = 4 ^ N.of_nat (S k)).
  rewrite m4_spec, I, Nat2N.inj_succ, N.pow_succ_r'. cbn [cv]. lia.
Qed.

(** * truncation: f^k x mod 3^j depends only on x mod 3^(k+j) *)
Definition cong (j : nat) (a b : N) : Prop := exists q, a = b + P3 j * q.
Lemma P3_add a b : P3 (a + b) = P3 a * P3 b.
Proof. unfold P3. now rewrite Nat2N.inj_add, N.pow_add_r. Qed.
Lemma cong_refl j a : cong j a a.
Proof. exists 0. lia. Qed.
Lemma cong_trans j a b c : cong j a b -> cong j b c -> cong j a c.
Proof. intros [p ->] [q ->]. exists (p + q). lia. Qed.
Lemma cong_add j a b a' b' : cong j a a' -> cong j b b' -> cong j (a + b) (a' + b').
Proof. intros [p ->] [q ->]. exists (p + q). lia. Qed.
Lemma cong_mul j a b a' b' : cong j a a' -> cong j b b' -> cong j (a * b) (a' * b').
Proof. intros [p ->] [q ->]. exists (p * b' + a' * q + P3 j * p * q). ring. Qed.
Lemma cong_it k j a b : cong (k + j) a b -> cong j (it k a) (it k b).
Proof.
  intros [q ->]. exists (4 ^ N.of_nat k * q). rewrite P3_add. unfold P3 at 1.
  replace (b + 3 ^ N.of_nat k * P3 j * q) with (3 ^ N.of_nat k * (P3 j * q) + b) by lia. rewrite it_split. lia.
Qed.
Fixpoint tr (m : nat) (x : t) : t :=
  match m with O => Nil | S m => match x with Nil => Nil | D0 x => z0 (tr m x) | D1 x => D1 (tr m x) | D2 x => D2 (tr m x) end end.
Lemma tr_spec m : forall x, cong m (v x) (v (tr m x)).
Proof.
  induction m as [|m IH]; intros x; [exists (v x); change (P3 0) with 1; cbn [tr v]; lia|].
  unfold cong. rewrite P3_S. destruct x as [|x|x|x]; cbn [tr]; [exists 0; cbn [v]; lia| | |]; destruct (IH x) as [q H];
    exists q; cbn [v]; rewrite ?z0_spec; lia.
Qed.
(* lk l steps; only n digits of the result are right *)
Definition bigt (lo n : nat) (l : lev) (g : t -> t) (x : t) : t :=
  let (b, a) := cut (lk l) x in
  match a with Nil => tr n (g b) | _ =>
    let w := Nat.min n (width (lk l)) in
    tr n (add false (bmul 40 w (cuts 40 lo w) (tr n a) (tr n (lp l))) (g b)) end.
Lemma bigt_spec lo n l g : ok l -> (forall x, v (g x) = it (lk l) (v x)) -> forall x, cong n (it (lk l) (v x)) (v (bigt lo n l g x)).
Proof.
  intros O G x. unfold bigt. cbv zeta. pose proof (cut_spec (lk l) x) as H. destruct (cut (lk l) x) as [b a]. cbn [fst snd] in H.
  generalize (Nat.min n (width (lk l))). intros w.
  assert (K : cong n (it (lk l) (v x)) (v (tr n (add false (bmul 40 w (cuts 40 lo w) (tr n a) (tr n (lp l))) (g b))))).
  { eapply cong_trans; [|apply tr_spec]. rewrite add_spec, bmul_spec, G, H. unfold P3. rewrite (N.add_comm (v b)), it_split.
    rewrite N.add_0_r. apply cong_add; [|apply cong_refl]. rewrite N.mul_comm. apply cong_mul; [apply tr_spec|].
    rewrite <- O. apply tr_spec. }
  destruct a; try exact K. eapply cong_trans; [|apply tr_spec]. rewrite G, H. cbn [v].
  replace (v b + P3 (lk l) * 0) with (v b) by lia. apply cong_refl.
Qed.

(* a schedule: each entry d stands for the steps of the level ls[d] *)
Fixpoint tot (ls : list lev) (s : list nat) : nat :=
  match s with [] => O | d :: s => match skipn d ls with [] => tot ls s | l :: _ => lk l + tot ls s end end.
Fixpoint go (lo k0 : nat) (ls : list lev) (s : list nat) (x : t) : t :=
  match s with [] => x | d :: s => match skipn d ls with [] => go lo k0 ls s x
    | l :: ls' => go lo k0 ls s (bigt lo (S (tot ls s)) l (Rb k0 ls') x) end end.
Lemma okl_skipn k0 d : forall ls k, okl k0 k ls -> exists k', okl k0 k' (skipn d ls).
Proof.
  induction d as [|d IH]; intros ls k H; [exists k; exact H|]. destruct ls as [|l ls]; [exists k; exact H|].
  destruct H as (_ & _ & H). apply (IH ls _ H).
Qed.
Lemma go_spec lo k0 ls k : okl k0 k ls -> forall s x y, cong (tot ls s + 1) y (v x) -> cong 1 (it (tot ls s) y) (v (go lo k0 ls s x)).
Proof.
  intros O s. induction s as [|d s IH]; intros x y H; [exact H|]. cbn [tot go] in *.
  destruct (okl_skipn k0 d ls k O) as [k' O']. destruct (skipn d ls) as [|l ls']; [apply IH, H|].
  destruct O' as (Ol & _ & O'). rewrite Nat.add_comm, it_add. apply IH.
  eapply cong_trans; [apply cong_it; rewrite Nat.add_assoc; exact H|].
  rewrite Nat.add_1_r. apply (bigt_spec lo _ l _ Ol (Rb_spec k0 ls' _ O')).
Qed.
Definition checkt (lo n k0 r : nat) (s : list nat) (x : t) (k : N) : bool :=
  let ls := levels lo n k0 in
  (N.of_nat r + N.of_nat (tot ls s) =? k) &&
  match go lo k0 ls s (Nat.iter r ft x) with D2 _ => true | _ => false end.
Theorem checkt_spec lo n k0 r s x k : checkt lo n k0 r s x k = true -> it (N.to_nat k) (v x) mod 3 = 2.
Proof.
  unfold checkt. cbv zeta. pose proof (levels_ok lo n k0) as O. revert O. generalize (levels lo n k0). intros ls O H.
  apply andb_prop in H. destruct H as [S F]. apply N.eqb_eq in S. subst k.
  destruct (go_spec lo k0 ls _ O s (Nat.iter r ft x) _ (cong_refl _ _)) as [q Q].
  rewrite ft_it, <- it_add in Q.
  replace (N.to_nat (N.of_nat r + N.of_nat (tot ls s))) with (tot ls s + r)%nat by lia. rewrite Q.
  destruct (go lo k0 ls s (Nat.iter r ft x)) as [| | |y]; try discriminate F. cbn [v]. change (P3 1) with 3.
  symmetry. apply (N.mod_unique _ _ (v y + q)); lia.
Qed.

(** * the machine *)
Open Scope nat_scope. Open Scope list_scope. Open Scope sym_scope.
Definition tm := Eval compute in (TM_from_str "1RB1RA_1RC1LB_1LD0LF_1LG0LE_---1LF_1LD0RC_0RA0LC").
Notation "c -->* c'" := (c -[ tm ]->* c') (at level 40).

(* the tape 1^n r, blank on the left, state A on its first cell *)
Definition An (n : nat) (r : side) : Q * tape := 0inf {{A}}> ([1]^^n *> r).

(** windows *)
Lemma zeros a : [0]^^a *> 0inf = 0inf.
Proof. induction a as [|a IH]; [reflexivity|]. cbn [lpow Str_app app]. rewrite IH. symmetry. apply const_unfold. Qed.
Lemma W n a a' lb q rb q' rb' r : wrun tm n (lb ++ [0]^^a, q, rb) = Some ([0]^^a', q', rb') ->
  (0inf <* lb) {{q}}> (rb *> r) -->* 0inf {{q'}}> (rb' *> r).
Proof.
  intros H. apply (wrun_spec tm _ _ _ 0inf r) in H. unfold wden in H. rewrite Str_app_assoc, !zeros in H. exact H.
Qed.
Lemma ones_S n (r : side) : [1]^^n *> 1 >> r = [1]^^(S n) *> r.
Proof. apply (lpow_shift' _ n [1] r). Qed.
Lemma ones_add a b (r : side) : [1]^^a *> [1]^^b *> r = [1]^^(a + b) *> r.
Proof. now rewrite lpow_add, Str_app_assoc. Qed.

(** sweeps and loops *)
Lemma sweepA n : forall l r, l {{A}}> ([1]^^n *> r) -->* (l <* [1]^^n) {{A}}> r.
Proof.
  induction n as [|n IH]; intros; [apply evstep_refl|]. cbn [lpow Str_app app].
  eapply evstep_trans; [exact (wrun_spec tm 1 ([], A, [1]) ([1], A, []) l _ eq_refl)|]. cbn [Str_app].
  eapply evstep_trans; [apply (IH (1 >> l) r)|]. rewrite (ones_S n l). apply evstep_refl.
Qed.
Lemma sweepB n : forall r, (0inf <* [1]^^n) {{B}}> (1 >> r) -->* 0inf {{B}}> (0 >> [1]^^(S n) *> r).
Proof.
  induction n as [|n IH]; intros.
  - exact (W 1 1 0 [] B [1] B [0;1] r eq_refl).
  - eapply evstep_trans; [exact (wrun_spec tm 1 ([1], B, [1]) ([], B, [1;1]) (0inf <* [1]^^n) r eq_refl)|].
    eapply evstep_trans; [apply (IH (1 >> r))|]. rewrite (ones_S (S n) r). apply evstep_refl.
Qed.
Lemma loopC k : forall l r, (l <* [1]^^(k*3)) {{C}}> (1 >> r) -->* l {{C}}> (1 >> [0;1;1]^^k *> r).
Proof.
  induction k as [|k IH]; intros; [apply evstep_refl|].
  change (S k * 3)%nat with (3 + k*3)%nat. rewrite <- ones_add.
  eapply evstep_trans; [exact (wrun_spec tm 5 ([1;1;1], C, [1]) ([], C, [1;0;1;1]) (l <* [1]^^(k*3)) r eq_refl)|].
  eapply evstep_trans; [apply (IH l ([0;1;1] *> r))|]. rewrite lpow_shift'.
  cbn [lpow]. rewrite Str_app_assoc. apply evstep_refl.
Qed.
Lemma loopD k : forall l r, (l <* [1]^^(k*3)) {{D}}> (1 >> r) -->* l {{D}}> (1 >> [1;0;0]^^k *> r).
Proof.
  induction k as [|k IH]; intros; [apply evstep_refl|].
  change (S k * 3)%nat with (3 + k*3)%nat. rewrite <- ones_add.
  eapply evstep_trans; [exact (wrun_spec tm 5 ([1;1;1], D, [1]) ([], D, [1;1;0;0]) (l <* [1]^^(k*3)) r eq_refl)|].
  eapply evstep_trans; [apply (IH l ([1;0;0] *> r))|]. rewrite lpow_shift'.
  cbn [lpow]. rewrite Str_app_assoc. apply evstep_refl.
Qed.

(** An n (011 r) --> An (n+4) r *)
Lemma r011_1 n r : An n ([0;1;1] *> r) -->* An (4 + n) r.
Proof.
  unfold An. eapply evstep_trans; [apply sweepA|].
  eapply evstep_trans; [exact (wrun_spec tm 1 ([], A, [0]) ([1], B, []) (0inf <* [1]^^n) (1 >> 1 >> r) eq_refl)|].
  eapply evstep_trans; [exact (sweepB (S n) (1 >> r))|]. rewrite (ones_S (S (S n)) r).
  exact (W 6 1 1 [] B [0;1;1] A [1;1;1] ([1]^^(S n) *> r) eq_refl).
Qed.
Lemma r011 k : forall n r, An n ([0;1;1]^^k *> r) -->* An (n + k*4) r.
Proof.
  induction k as [|k IH]; intros.
  - rewrite Nat.add_0_r. apply evstep_refl.
  - cbn [lpow]. rewrite Str_app_assoc. eapply evstep_trans; [apply r011_1|].
    eapply evstep_trans; [apply IH|]. replace (4 + n + k*4)%nat with (n + S k * 4)%nat by lia. apply evstep_refl.
Qed.

Lemma to_C n r : An n (0 >> 0 >> r) -->* (0inf <* [1]^^(2 + n)) {{C}}> r.
Proof.
  unfold An. eapply evstep_trans; [apply sweepA|].
  exact (wrun_spec tm 2 ([], A, [0;0]) ([1;1], C, []) (0inf <* [1]^^n) r eq_refl).
Qed.

(** inner rule: An n (001 r) --> An (f n) r *)
Definition g (j b : nat) : nat := (j*4 + match b with 1 => 7 | _ => 6 end)%nat.
Lemma inner j b r : (b < 3)%nat -> An (j*3 + b) (0 >> 0 >> 1 >> r) -->* An (g j b) r.
Proof.
  intros Hb. eapply evstep_trans; [apply to_C|]. destruct b as [|[|[|b]]]; [| | |exfalso; lia]; unfold g.
  - replace (2 + (j*3 + 0))%nat with (j*3 + 2)%nat by lia. rewrite <- ones_add.
    eapply evstep_trans; [apply loopC|].
    eapply evstep_trans; [exact (W 8 3 1 [1;1] C [1] A [1;1;0;1;1] ([0;1;1]^^j *> r) eq_refl)|].
    eapply evstep_trans; [exact (r011 (S j) 2 r)|].
    replace (2 + S j * 4)%nat with (j*4 + 6)%nat by lia. apply evstep_refl.
  - replace (2 + (j*3 + 1))%nat with (S j * 3)%nat by lia.
    eapply evstep_trans; [apply loopC|]. cbn [lpow]. rewrite Str_app_assoc.
    eapply evstep_trans; [exact (W 4 3 1 [] C [1] A [1;1;0] (0 >> 1 >> 1 >> [0;1;1]^^j *> r) eq_refl)|].
    eapply evstep_trans; [exact (W 14 5 5 [] A [1;1;0;0;1;1] A [1;1;0;1;1;1] ([0;1;1]^^j *> r) eq_refl)|].
    eapply evstep_trans; [exact (W 13 5 4 [] A [1;1;0;1;1;1] A [1;1;1;1;1;1;1] ([0;1;1]^^j *> r) eq_refl)|].
    eapply evstep_trans; [exact (r011 j 7 r)|].
    replace (7 + j * 4)%nat with (j*4 + 7)%nat by lia. apply evstep_refl.
  - replace (2 + (j*3 + 2))%nat with (S j * 3 + 1)%nat by lia. rewrite <- ones_add.
    eapply evstep_trans; [apply loopC|].
    eapply evstep_trans; [exact (W 5 2 2 [1] C [1] A [1;1] ([0;1;1]^^(S j) *> r) eq_refl)|].
    eapply evstep_trans; [exact (r011 (S j) 2 r)|].
    replace (2 + S j * 4)%nat with (j*4 + 6)%nat by lia. apply evstep_refl.
Qed.

Lemma div3 n : N.to_nat n = (N.to_nat (n / 3) * 3 + N.to_nat (n mod 3))%nat /\ (N.to_nat (n mod 3) < 3)%nat.
Proof. pose proof (N.div_mod n 3 ltac:(discriminate)). pose proof (N.mod_lt n 3 ltac:(discriminate)). lia. Qed.
Lemma f_g n : N.to_nat (f n) = g (N.to_nat (n / 3)) (N.to_nat (n mod 3)).
Proof.
  unfold f, g. pose proof (N.mod_lt n 3 ltac:(discriminate)) as H.
  destruct (n mod 3)%N as [|[p|[p|p|]|]]; try (exfalso; lia).
  - change (N.to_nat 0) with 0%nat. cbn [N.eqb]. lia.
  - change (N.to_nat 2) with 2%nat. cbn [N.eqb Pos.eqb]. lia.
  - change (N.to_nat 1) with 1%nat. cbn [N.eqb Pos.eqb]. lia.
Qed.
Lemma r001_1 n r : An (N.to_nat n) ([0;0;1] *> r) -->* An (N.to_nat (f n)) r.
Proof. rewrite f_g. destruct (div3 n) as [E L]. rewrite E at 1. apply inner, L. Qed.
Lemma r001 k : forall n r, An (N.to_nat n) ([0;0;1]^^k *> r) -->* An (N.to_nat (it k n)) r.
Proof.
  induction k as [|k IH]; intros; [apply evstep_refl|]. cbn [lpow]. rewrite Str_app_assoc.
  eapply evstep_trans; [apply r001_1|]. replace (it (S k) n) with (it k (f n)); [apply IH|].
  replace (S k) with (k + 1)%nat by lia. symmetry. apply (it_add k 1 n).
Qed.

(** nothing but blanks on the right *)
Lemma to_D n : An n 0inf -->* (0inf <* [1]^^(1 + n)) {{D}}> (1 >> 1 >> 0inf).
Proof.
  assert (Z : 0 >> 0inf = 0inf) by (symmetry; apply const_unfold).
  replace (An n 0inf) with (An n (0 >> 0 >> 0inf)) by (now rewrite !Z).
  eapply evstep_trans; [apply to_C|].
  replace ((0inf <* [1]^^(2 + n)) {{C}}> 0inf) with ((0inf <* [1]^^(2 + n)) {{C}}> (0 >> 0inf)) by (now rewrite Z).
  exact (wrun_spec tm 1 ([1], C, [0]) ([], D, [1;1]) (0inf <* [1]^^(1 + n)) 0inf eq_refl).
Qed.
Lemma shift100 k (r : side) : [1;0;0]^^k *> 1 >> r = 1 >> [0;0;1]^^k *> r.
Proof.
  induction k as [|k IH]; [reflexivity|]. cbn [lpow]. rewrite !Str_app_assoc, IH. reflexivity.
Qed.
Lemma outer n : (n mod 3 <> 2)%N -> An (N.to_nat n) 0inf -->* An (N.to_nat (it (N.to_nat (n / 3)) 6)) 0inf.
Proof.
  intros H. destruct (div3 n) as [E L]. rewrite E at 1. set (k := N.to_nat (n / 3)) in *.
  assert (B : N.to_nat (n mod 3) = 0%nat \/ N.to_nat (n mod 3) = 1%nat) by lia.
  eapply evstep_trans; [apply to_D|]. destruct B as [-> | ->].
  - replace (1 + (k*3 + 0))%nat with (k*3 + 1)%nat by lia. rewrite <- ones_add.
    eapply evstep_trans; [apply loopD|]. rewrite shift100.
    eapply evstep_trans; [exact (W 5 3 1 [1] D [1] A [1;1;1;0] (1 >> [0;0;1]^^k *> 0inf) eq_refl)|].
    eapply evstep_trans; [exact (W 15 5 4 [] A [1;1;1;0;1] A [1;1;1;1;1;1] ([0;0;1]^^k *> 0inf) eq_refl)|].
    apply (r001 k 6).
  - replace (1 + (k*3 + 1))%nat with (k*3 + 2)%nat by lia. rewrite <- ones_add.
    eapply evstep_trans; [apply loopD|]. rewrite shift100.
    eapply evstep_trans; [exact (W 7 2 1 [1;1] D [1] A [1;1;0;0] (1 >> [0;0;1]^^k *> 0inf) eq_refl)|].
    eapply evstep_trans; [apply (r001 (S k) 2)|].
    replace (it (S k) 2) with (it k 6); [apply evstep_refl|].
    replace (S k) with (k + 1)%nat by lia. symmetry. apply (it_add k 1 2).
Qed.
Lemma halt n : (n mod 3 = 2)%N -> halts tm (An (N.to_nat n) 0inf).
Proof.
  intros H. destruct (div3 n) as [E0 _]. rewrite H in E0. change (N.to_nat 2) with 2%nat in E0. rewrite E0.
  eapply halts_evstep; [|eapply evstep_trans; [apply to_D|]].
  2: { replace (1 + (N.to_nat (n / 3) * 3 + 2))%nat with (S (N.to_nat (n / 3)) * 3)%nat by lia.
       eapply evstep_trans; [apply loopD|].
       exact (W 1 1 0 [] D [1] E [0;0] _ eq_refl). }
  apply halted_halts. reflexivity.
Qed.

Lemma halts_if : (it (N.to_nat 3833386) 6 mod 3 = 2)%N -> halts tm c0.
Proof.
  intros H. apply halt in H. revert H.
  assert (S1 : c0 -->* An (N.to_nat 0) 0inf) by apply evstep_refl.
  assert (S2 : An (N.to_nat 0) 0inf -->* An (N.to_nat 6) 0inf) by (apply (outer 0); discriminate).
  assert (S3 : An (N.to_nat 6) 0inf -->* An (N.to_nat 22) 0inf) by (apply (outer 6); discriminate).
  assert (S4 : An (N.to_nat 22) 0inf -->* An (N.to_nat 138) 0inf) by (apply (outer 22); discriminate).
  assert (V : it (N.to_nat (138 / 3)) 6 = 11500158%N) by (vm_compute; reflexivity).
  assert (S5 : An (N.to_nat 138) 0inf -->* An (N.to_nat 11500158) 0inf).
  { rewrite <- V. apply (outer 138). vm_compute. discriminate. }
  assert (S6 : An (N.to_nat 11500158) 0inf -->* An (N.to_nat (it (N.to_nat 3833386) 6)) 0inf).
  { change 3833386%N with (11500158 / 3)%N. apply outer. vm_compute. discriminate. }
  intros H. eapply halts_evstep; [exact H|].
  eapply evstep_trans; [exact S1|]. eapply evstep_trans; [exact S2|]. eapply evstep_trans; [exact S3|].
  eapply evstep_trans; [exact S4|]. eapply evstep_trans; [exact S5|]. exact S6.
Qed.

(* 10 + the steps of the schedule = 3833386 *)
Definition sched : list nat := (repeat 0 37 ++ repeat 1 2 ++ repeat 2 2 ++ repeat 3 2 ++ repeat 4 2 ++ repeat 5 2 ++ repeat 6 2 ++ repeat 7 2 ++ [8] ++ repeat 9 2 ++ repeat 10 2 ++ [11] ++ [12] ++ repeat 13 2)%nat.
Theorem halts_7271031 : checkt 40 13 12 10 sched (D0 (D2 Nil)) 3833386 = true ->
  halts (TM_from_str "1RB1RA_1RC1LB_1LD0LF_1LG0LE_---1LF_1LD0RC_0RA0LC"%string) c0.
Proof. intros H. exact (halts_if (checkt_spec _ _ _ _ _ _ _ H)). Qed.
