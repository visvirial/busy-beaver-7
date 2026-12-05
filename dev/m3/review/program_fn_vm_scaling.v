From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List.
Import Bouncers72.
Fixpoint rep {A} (n:nat) (x:list A) : list A := match n with O => nil | Datatypes.S m => x ++ rep m x end.
Definition tape (n:nat) : list sym := rep n (S1::S0::S0::nil).
Definition sp (k:nat) : list (nat*nat) := rep k ((1%nat,2%nat)::nil).
Definition len_split (k:nat) : nat := length (proj1_sig (split_tape (sp k) (tape 40%nat))).
Time Eval vm_compute in len_split 5%nat.
Time Eval vm_compute in len_split 10%nat.
Time Eval vm_compute in len_split 20%nat.
Definition segs (k:nat) : list segment := rep k (Symbol S1 :: Repeat (S0::S1::nil) :: nil).
Definition b (t u : list segment) : bool := if subsumes t u then true else false.
Time Eval vm_compute in b (segs 10%nat) (segs 10%nat).
Time Eval vm_compute in b (segs 40%nat) (segs 40%nat).
Definition gt (k:nat) : bool := match grab_tail (map Symbol (rep 40%nat (S1::nil))) k with inleft _ => true | inright _ => false end.
Time Eval vm_compute in gt 10%nat.
Time Eval vm_compute in gt 20%nat.
Time Eval vm_compute in gt 30%nat.
