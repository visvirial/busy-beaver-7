From BusyCoq Require Import CTL72.
Require Import List. Import ListNotations.
Open Scope N.

Definition ladder : list DeciderParameter := [
  NG 0 1 100 1 0 0 0 false;
  NG 0 2 200 2 0 0 0 false;
  NG 0 8 800 3 0 0 0 false;
  NG 0 30 3000 3 2 4 0 true;
  RWL_mod 0 30 3000 2 320 2 1 4 0;
  RWL_mod 0 30 3000 3 320 2 1 4 0;
  RWL_mod 0 30 3000 4 320 2 1 4 0;
  RWL_mod 0 30 3000 6 320 2 1 4 0;
  NG 0 30 3000 3 2 12 0 true;
  CPS_LRU 0 30 3000 2 320 0 1 0 0;
  CPS_LRU 0 30 3000 3 320 0 1 0 0;
  CPS_LRU 0 30 3000 4 320 0 1 0 0;
  CPS_LRU 0 30 3000 5 320 0 1 0 0;
  CPS_LRU 0 30 3000 6 320 0 1 0 0;
  CPS_LRU 0 30 3000 8 320 0 1 0 0;
  CPS_LRU 0 30 3000 10 320 0 1 0 0;
  CPS_LRU 0 30 3000 12 320 0 1 0 0;
  NG 0 100 10000 2 4 0 0 true;
  CPS_LRU 1001 100 10000 2 320 1 14 1 0;
  RWL_mod 1001 30 3000 2 320 2 3 12 0;
  NG 0 100 10000 3 8 8 0 true;
  NG 0 100 10000 2 6 0 0 true;
  RWL_mod 1001 10 1000 2 320 2 2 6 0;
  RWL_mod 1001 1000 100000 1 320 2 2 4 0;
  CPS_LRU 0 10 1000 4 320 0 3 1 0;
  RWL_mod 1001 100 10000 6 320 2 2 8 0
].

Fixpoint first_ok (tm:TM) (l:list DeciderParameter) (i:nat) : nat :=
  match l with
  | [] => 999
  | p::l' => if decide_nonhalt tm p then i else first_ok tm l' (S i)
  end.
