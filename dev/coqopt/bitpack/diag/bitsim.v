(* UNVERIFIED speed probe: PrimInt63 bit-packed single-step simulator (gpulin style:
   head word + left/right word stacks, 62 cells per word).  Not used by any proof. *)
Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From Coq Require Import PrimInt63.
From BitPack Require Import Chunk BP BPTC.
Local Notation int := PrimInt63.int.
Definition ALL : int := 4611686018427387903%uint63. (* 2^62-1 *)
Fixpoint bloopw (tm:TM) (fuel:nat) (q:Q) (w i:int) (Ls Rs:list int) (n:int) {struct fuel}
  : (Q*int*int*list int*list int*int) + int :=
  match fuel with
  | O => inl (q,w,i,Ls,Rs,n)
  | S f =>
    let b := PrimInt63.land (PrimInt63.lsr w i) 1 in
    match tm (q, if PrimInt63.eqb b 0 then S0 else S1) with
    | None => inr n
    | Some (s', d, q') =>
      let m := PrimInt63.lsl 1 i in
      let w' := match s' with S1 => PrimInt63.lor w m | S0 => PrimInt63.land w (PrimInt63.lxor ALL m) end in
      let n' := PrimInt63.add n 1 in
      match d with
      | R => if PrimInt63.eqb i 61 then
               match Rs with [] => bloopw tm f q' 0 0 (w'::Ls) [] n' | x::Rs' => bloopw tm f q' x 0 (w'::Ls) Rs' n' end
             else bloopw tm f q' w' (PrimInt63.add i 1) Ls Rs n'
      | L => if PrimInt63.eqb i 0 then
               match Ls with [] => bloopw tm f q' 0 61 [] (w'::Rs) n' | x::Ls' => bloopw tm f q' x 61 Ls' (w'::Rs) n' end
             else bloopw tm f q' w' (PrimInt63.sub i 1) Ls Rs n'
      end
    end
  end.
Definition bitsim (s:String.string) (T:positive) :=
  let tm := TM_from_str s in
  match pit (fun x => let '(q,w,i,Ls,Rs,n) := x in bloopw tm 1024 q w i Ls Rs n) T (A,0%uint63,0%uint63,[],[],0%uint63) with
  | inl (_,_,_,_,_,n) => n | inr n => n end.
(* m12: 1024*400000 = 409.6M steps *)
Time Eval vm_compute in bitsim "1RB0RF_1LC1RE_1LD0LC_1LA1LB_---0RF_0RG1RA_0LB0LC" 400000.
(* m06 *)
Time Eval vm_compute in bitsim "1RB---_1LC1RE_1LD0LC_1RB1LD_1RF1RG_1RG0RA_1RD0RB" 48000.
