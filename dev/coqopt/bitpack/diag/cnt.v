Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From Coq Require Import PrimInt63.
From BitPack Require Import Chunk BP BPTC.
(* diag only: number of macro steps and steps for the T part *)
Fixpoint cloop (tb:tabs) (lim:int) (fuel:nat) (q:Q) (d:dir) (c:ch) (Ls Rs:list ch) (ns nm:int) {struct fuel} : (Q*dir*ch*list ch*list ch*int*int) + (int*int) :=
  match fuel with
  | O => inl (q,d,c,Ls,Rs,ns, nm)
  | S f =>
    match tget tb q d c with
    | ENone => inr (ns, nm)
    | Ent q' c' d' st lo hi =>
      let ns' := PrimInt63.add ns st in
      if PrimInt63.ltb lim ns' then inr (ns, nm) else
      match d' with
      | R => match Rs with [] => cloop tb lim f q' R czero (c'::Ls) [] ns' (PrimInt63.add nm 1)
             | c2::Rs' => cloop tb lim f q' R c2 (c'::Ls) Rs' ns' (PrimInt63.add nm 1) end
      | L => match Ls with [] => cloop tb lim f q' L czero [] (c'::Rs) ns' (PrimInt63.add nm 1)
             | c2::Ls' => cloop tb lim f q' L c2 Ls' (c'::Rs) ns' (PrimInt63.add nm 1) end
      end
    end
  end.
Definition cnt (s:String.string) (T:N) := let tm := TM_from_str s in let tb := build_tabs tm in let lim := N_to_int T in
  pit (fun x => let '(q,d,c,Ls,Rs,ns,nm) := x in cloop tb lim 1024 q d c Ls Rs ns nm) 1000000%positive (A,R,czero,[],[],0%uint63,0%uint63).
Definition tbonly (s:String.string) := match tget (build_tabs (TM_from_str s)) A R czero with ENone => 0%uint63 | _ => 1%uint63 end.
Time Eval vm_compute in tbonly "1RB1LD_0LC1RE_0LD0LC_1LE1RC_1LF1RF_1LA1LG_---0RE".
Time Eval vm_compute in cnt "1RB1LD_0LC1RE_0LD0LC_1LE1RC_1LF1RF_1LA1LG_---0RE" 16783872.
Time Eval vm_compute in cnt "1RB---_1LC1RE_1LD0LC_1RB1LD_1RF1RG_1RG0RA_1RD0RB" 50616597.
Time Eval vm_compute in cnt "1RB0RF_1LC1RE_1LD0LC_1LA1LB_---0RF_0RG1RA_0LB0LC" 414682993.
Time Eval vm_compute in cnt "1RB0RC_0RC1RF_1LD1RA_0LE0LD_0RB1LD_1RB0RG_1RD---" 59556338.
