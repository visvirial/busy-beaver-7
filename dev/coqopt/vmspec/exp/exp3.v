From Coq Require Import List NArith.
Import ListNotations.
From BusyCoq Require Import Individual72 TC72 FastTC72.
Open Scope list.
Definition tmx := TM_from_str "1RB0RF_1LC1RE_1LD0LC_1LA1LB_---0RF_0RG1RA_0LB0LC".
Definition NN : N := 100000000.
(* E0: current *)
Definition e0 := match frunN (mk_ftbl tmx) false NN [] [] A R with FC l r s g => (List.length l, s) | FS => (0%nat, A) end.
Notation FLK t s m := (match s with
  | A => match m with S0 => fA0 t | S1 => fA1 t end
  | B => match m with S0 => fB0 t | S1 => fB1 t end
  | C => match m with S0 => fC0 t | S1 => fC1 t end
  | D => match m with S0 => fD0 t | S1 => fD1 t end
  | E => match m with S0 => fE0 t | S1 => fE1 t end
  | F => match m with S0 => fF0 t | S1 => fF1 t end
  | G => match m with S0 => fG0 t | S1 => fG1 t end
  end).
Fixpoint frun1 (t:ftbl) (b:bool) (n:nat) (l r:list Sym) (s:Q) (g:dir) {struct n} : fres :=
  match n with
  | O => FC l r s g
  | S n' =>
    match r with
    | nil => if b then FS else
      let m := S0 in
      match FLK t s m with
      | FH => FS
      | FT w d q => match g, d with | L, L | R, R => frun1 t b n' (w::l) nil q d | _, _ => frun1 t b n' (w::nil) l q d end
      end
    | m :: r0 =>
      match FLK t s m with
      | FH => FS
      | FT w d q => match g, d with | L, L | R, R => frun1 t b n' (w::l) r0 q d | _, _ => frun1 t b n' (w::r0) l q d end
      end
    end
  end.
Fixpoint fch1 t b bs q x := match q with O => x | S q' => match x with FS => FS | FC l r s g => fch1 t b bs q' (frun1 t b bs l r s g) end end.
Definition e1 := let t := mk_ftbl tmx in match fch1 t false (N.to_nat CH) (N.to_nat (NN / CH)) (FC [] [] A R) with FC l r s g => match frun1 t false (N.to_nat (NN mod CH)) l r s g with FC l r s g => (List.length l, s) | FS => (0%nat,A) end | FS => (0%nat, A) end.
Inductive sd := xAL | xAR | xBL | xBR | xCL | xCR | xDL | xDR | xEL | xER | xFL | xFR | xGL | xGR.
Inductive ftr2 := H2 | K (w:Sym) (y:sd) | Fl (w:Sym) (y:sd).
Record tbl2 := mk2 { eAL0:ftr2; eAL1:ftr2; eAR0:ftr2; eAR1:ftr2; eBL0:ftr2; eBL1:ftr2; eBR0:ftr2; eBR1:ftr2; eCL0:ftr2; eCL1:ftr2; eCR0:ftr2; eCR1:ftr2; eDL0:ftr2; eDL1:ftr2; eDR0:ftr2; eDR1:ftr2; eEL0:ftr2; eEL1:ftr2; eER0:ftr2; eER1:ftr2; eFL0:ftr2; eFL1:ftr2; eFR0:ftr2; eFR1:ftr2; eGL0:ftr2; eGL1:ftr2; eGR0:ftr2; eGR1:ftr2 }.
Definition mksd (q:Q) (d:dir) : sd := match q, d with A, L => xAL | A, R => xAR | B, L => xBL | B, R => xBR | C, L => xCL | C, R => xCR | D, L => xDL | D, R => xDR | E, L => xEL | E, R => xER | F, L => xFL | F, R => xFR | G, L => xGL | G, R => xGR end.
Definition cv (g:dir) (o:option (Sym*dir*Q)) : ftr2 := match o with None => H2 | Some (w,d,q) => match g, d with L,L | R,R => K w (mksd q d) | _,_ => Fl w (mksd q d) end end.
Definition mk_t2 (tm:TM) : tbl2 := mk2 (cv L (tm (A,S0))) (cv L (tm (A,S1))) (cv R (tm (A,S0))) (cv R (tm (A,S1))) (cv L (tm (B,S0))) (cv L (tm (B,S1))) (cv R (tm (B,S0))) (cv R (tm (B,S1))) (cv L (tm (C,S0))) (cv L (tm (C,S1))) (cv R (tm (C,S0))) (cv R (tm (C,S1))) (cv L (tm (D,S0))) (cv L (tm (D,S1))) (cv R (tm (D,S0))) (cv R (tm (D,S1))) (cv L (tm (E,S0))) (cv L (tm (E,S1))) (cv R (tm (E,S0))) (cv R (tm (E,S1))) (cv L (tm (F,S0))) (cv L (tm (F,S1))) (cv R (tm (F,S0))) (cv R (tm (F,S1))) (cv L (tm (G,S0))) (cv L (tm (G,S1))) (cv R (tm (G,S0))) (cv R (tm (G,S1))).
Notation LK2 t x m := (match x with
  | xAL => match m with S0 => eAL0 t | S1 => eAL1 t end
  | xAR => match m with S0 => eAR0 t | S1 => eAR1 t end
  | xBL => match m with S0 => eBL0 t | S1 => eBL1 t end
  | xBR => match m with S0 => eBR0 t | S1 => eBR1 t end
  | xCL => match m with S0 => eCL0 t | S1 => eCL1 t end
  | xCR => match m with S0 => eCR0 t | S1 => eCR1 t end
  | xDL => match m with S0 => eDL0 t | S1 => eDL1 t end
  | xDR => match m with S0 => eDR0 t | S1 => eDR1 t end
  | xEL => match m with S0 => eEL0 t | S1 => eEL1 t end
  | xER => match m with S0 => eER0 t | S1 => eER1 t end
  | xFL => match m with S0 => eFL0 t | S1 => eFL1 t end
  | xFR => match m with S0 => eFR0 t | S1 => eFR1 t end
  | xGL => match m with S0 => eGL0 t | S1 => eGL1 t end
  | xGR => match m with S0 => eGR0 t | S1 => eGR1 t end
  end).
Fixpoint frun2 (t:tbl2) (b:bool) (n:nat) (l r:list Sym) (x:sd) {struct n} : option (list Sym * list Sym * sd) :=
  match n with
  | O => Some (l, r, x)
  | S n' =>
    match r with
    | nil => if b then None else
      let m := S0 in
      match LK2 t x m with
      | H2 => None
      | K w y => frun2 t b n' (w::l) nil y
      | Fl w y => frun2 t b n' (w::nil) l y
      end
    | m :: r0 =>
      match LK2 t x m with
      | H2 => None
      | K w y => frun2 t b n' (w::l) r0 y
      | Fl w y => frun2 t b n' (w::r0) l y
      end
    end
  end.
Fixpoint fch2 t b bs q x := match q with O => x | S q' => match x with None => None | Some (l,r,y) => fch2 t b bs q' (frun2 t b bs l r y) end end.
Definition e2 := let t := mk_t2 tmx in match fch2 t false (N.to_nat CH) (N.to_nat (NN / CH)) (Some ([], [], xAR)) with Some (l,r,y) => match frun2 t false (N.to_nat (NN mod CH)) l r y with Some (l,r,y) => (List.length l, y) | None => (0%nat,xAR) end | None => (0%nat, xAR) end.
Inductive ftr3 := H3 | K0 (y:sd) | K1 (y:sd) | F0 (y:sd) | F1 (y:sd).
Record tbl3 := mk3 { gAL0:ftr3; gAL1:ftr3; gAR0:ftr3; gAR1:ftr3; gBL0:ftr3; gBL1:ftr3; gBR0:ftr3; gBR1:ftr3; gCL0:ftr3; gCL1:ftr3; gCR0:ftr3; gCR1:ftr3; gDL0:ftr3; gDL1:ftr3; gDR0:ftr3; gDR1:ftr3; gEL0:ftr3; gEL1:ftr3; gER0:ftr3; gER1:ftr3; gFL0:ftr3; gFL1:ftr3; gFR0:ftr3; gFR1:ftr3; gGL0:ftr3; gGL1:ftr3; gGR0:ftr3; gGR1:ftr3 }.
Definition cv3 (g:dir) (o:option (Sym*dir*Q)) : ftr3 := match o with None => H3 | Some (w,d,q) => match g, d, w with L,L,S0 | R,R,S0 => K0 (mksd q d) | L,L,S1 | R,R,S1 => K1 (mksd q d) | _,_,S0 => F0 (mksd q d) | _,_,S1 => F1 (mksd q d) end end.
Definition mk_t3 (tm:TM) : tbl3 := mk3 (cv3 L (tm (A,S0))) (cv3 L (tm (A,S1))) (cv3 R (tm (A,S0))) (cv3 R (tm (A,S1))) (cv3 L (tm (B,S0))) (cv3 L (tm (B,S1))) (cv3 R (tm (B,S0))) (cv3 R (tm (B,S1))) (cv3 L (tm (C,S0))) (cv3 L (tm (C,S1))) (cv3 R (tm (C,S0))) (cv3 R (tm (C,S1))) (cv3 L (tm (D,S0))) (cv3 L (tm (D,S1))) (cv3 R (tm (D,S0))) (cv3 R (tm (D,S1))) (cv3 L (tm (E,S0))) (cv3 L (tm (E,S1))) (cv3 R (tm (E,S0))) (cv3 R (tm (E,S1))) (cv3 L (tm (F,S0))) (cv3 L (tm (F,S1))) (cv3 R (tm (F,S0))) (cv3 R (tm (F,S1))) (cv3 L (tm (G,S0))) (cv3 L (tm (G,S1))) (cv3 R (tm (G,S0))) (cv3 R (tm (G,S1))).
Notation LK3 t x m := (match x with
  | xAL => match m with S0 => gAL0 t | S1 => gAL1 t end
  | xAR => match m with S0 => gAR0 t | S1 => gAR1 t end
  | xBL => match m with S0 => gBL0 t | S1 => gBL1 t end
  | xBR => match m with S0 => gBR0 t | S1 => gBR1 t end
  | xCL => match m with S0 => gCL0 t | S1 => gCL1 t end
  | xCR => match m with S0 => gCR0 t | S1 => gCR1 t end
  | xDL => match m with S0 => gDL0 t | S1 => gDL1 t end
  | xDR => match m with S0 => gDR0 t | S1 => gDR1 t end
  | xEL => match m with S0 => gEL0 t | S1 => gEL1 t end
  | xER => match m with S0 => gER0 t | S1 => gER1 t end
  | xFL => match m with S0 => gFL0 t | S1 => gFL1 t end
  | xFR => match m with S0 => gFR0 t | S1 => gFR1 t end
  | xGL => match m with S0 => gGL0 t | S1 => gGL1 t end
  | xGR => match m with S0 => gGR0 t | S1 => gGR1 t end
  end).
Fixpoint fu3 (t:tbl3) (n:nat) (l r:list Sym) (x:sd) {struct n} : option (list Sym * list Sym * sd) :=
  match n with
  | O => Some (l, r, x)
  | S n' =>
    match r with
    | nil =>
      let m := S0 in
      match LK3 t x m with
      | H3 => None
      | K0 y => fu3 t n' (S0::l) nil y
      | K1 y => fu3 t n' (S1::l) nil y
      | F0 y => fu3 t n' (S0::nil) l y
      | F1 y => fu3 t n' (S1::nil) l y
      end
    | m :: r0 =>
      match LK3 t x m with
      | H3 => None
      | K0 y => fu3 t n' (S0::l) r0 y
      | K1 y => fu3 t n' (S1::l) r0 y
      | F0 y => fu3 t n' (S0::r0) l y
      | F1 y => fu3 t n' (S1::r0) l y
      end
    end
  end.
Fixpoint fch3 t bs q x := match q with O => x | S q' => match x with None => None | Some (l,r,y) => fch3 t bs q' (fu3 t bs l r y) end end.
Definition e3 := let t := mk_t3 tmx in match fch3 t (N.to_nat CH) (N.to_nat (NN / CH)) (Some ([], [], xAR)) with Some (l,r,y) => match fu3 t (N.to_nat (NN mod CH)) l r y with Some (l,r,y) => (List.length l, y) | None => (0%nat,xAR) end | None => (0%nat, xAR) end.
Fixpoint fu4 (t:tbl3) (n:nat) (l r:list Sym) (x:sd) {struct n} : option (list Sym * list Sym * sd) :=
  match n with
  | O => Some (l, r, x)
  | S O => match r with | nil => match LK3 t x S0 with | H3 => None | K0 y0 => Some ((S0::l), nil, y0) | K1 y0 => Some ((S1::l), nil, y0) | F0 y0 => Some ((S0::nil), l, y0) | F1 y0 => Some ((S1::nil), l, y0) end | m0 :: r0 => match LK3 t x m0 with | H3 => None | K0 y0 => Some ((S0::l), r0, y0) | K1 y0 => Some ((S1::l), r0, y0) | F0 y0 => Some ((S0::r0), l, y0) | F1 y0 => Some ((S1::r0), l, y0) end end
  | S (S n'') => match r with | nil => match LK3 t x S0 with | H3 => None | K0 y0 => (match nil with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::l)) nil y1 | K1 y1 => fu4 t n'' (S1::(S0::l)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S0::l) y1 | F1 y1 => fu4 t n'' (S1::nil) (S0::l) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::l)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S0::l)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S0::l) y1 | F1 y1 => fu4 t n'' (S1::r1) (S0::l) y1 end end) | K1 y0 => (match nil with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::l)) nil y1 | K1 y1 => fu4 t n'' (S1::(S1::l)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S1::l) y1 | F1 y1 => fu4 t n'' (S1::nil) (S1::l) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::l)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S1::l)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S1::l) y1 | F1 y1 => fu4 t n'' (S1::r1) (S1::l) y1 end end) | F0 y0 => (match l with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::nil)) nil y1 | K1 y1 => fu4 t n'' (S1::(S0::nil)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S0::nil) y1 | F1 y1 => fu4 t n'' (S1::nil) (S0::nil) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::nil)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S0::nil)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S0::nil) y1 | F1 y1 => fu4 t n'' (S1::r1) (S0::nil) y1 end end) | F1 y0 => (match l with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::nil)) nil y1 | K1 y1 => fu4 t n'' (S1::(S1::nil)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S1::nil) y1 | F1 y1 => fu4 t n'' (S1::nil) (S1::nil) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::nil)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S1::nil)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S1::nil) y1 | F1 y1 => fu4 t n'' (S1::r1) (S1::nil) y1 end end) end | m0 :: r0 => match LK3 t x m0 with | H3 => None | K0 y0 => (match r0 with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::l)) nil y1 | K1 y1 => fu4 t n'' (S1::(S0::l)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S0::l) y1 | F1 y1 => fu4 t n'' (S1::nil) (S0::l) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::l)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S0::l)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S0::l) y1 | F1 y1 => fu4 t n'' (S1::r1) (S0::l) y1 end end) | K1 y0 => (match r0 with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::l)) nil y1 | K1 y1 => fu4 t n'' (S1::(S1::l)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S1::l) y1 | F1 y1 => fu4 t n'' (S1::nil) (S1::l) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::l)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S1::l)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S1::l) y1 | F1 y1 => fu4 t n'' (S1::r1) (S1::l) y1 end end) | F0 y0 => (match l with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::r0)) nil y1 | K1 y1 => fu4 t n'' (S1::(S0::r0)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S0::r0) y1 | F1 y1 => fu4 t n'' (S1::nil) (S0::r0) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S0::r0)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S0::r0)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S0::r0) y1 | F1 y1 => fu4 t n'' (S1::r1) (S0::r0) y1 end end) | F1 y0 => (match l with | nil => match LK3 t y0 S0 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::r0)) nil y1 | K1 y1 => fu4 t n'' (S1::(S1::r0)) nil y1 | F0 y1 => fu4 t n'' (S0::nil) (S1::r0) y1 | F1 y1 => fu4 t n'' (S1::nil) (S1::r0) y1 end | m1 :: r1 => match LK3 t y0 m1 with | H3 => None | K0 y1 => fu4 t n'' (S0::(S1::r0)) r1 y1 | K1 y1 => fu4 t n'' (S1::(S1::r0)) r1 y1 | F0 y1 => fu4 t n'' (S0::r1) (S1::r0) y1 | F1 y1 => fu4 t n'' (S1::r1) (S1::r0) y1 end end) end end
  end.
Fixpoint fch4 t bs q x := match q with O => x | S q' => match x with None => None | Some (l,r,y) => fch4 t bs q' (fu4 t bs l r y) end end.
Definition e4 := let t := mk_t3 tmx in match fch4 t (N.to_nat CH) (N.to_nat (NN / CH)) (Some ([], [], xAR)) with Some (l,r,y) => match fu4 t (N.to_nat (NN mod CH)) l r y with Some (l,r,y) => (List.length l, y) | None => (0%nat,xAR) end | None => (0%nat, xAR) end.
Time Eval vm_compute in e3.
Time Eval vm_compute in e4.
