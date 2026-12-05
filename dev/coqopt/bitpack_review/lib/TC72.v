(* Instantiates the translated-cycler decider of busycoq verify/TC.v (https://github.com/ccz181078/busycoq,
   commit d7ff927, MIT License, Copyright (c) 2023 Maja Kądziołka; see LICENSES/busycoq-MIT.txt) for BB72,
   which is derived from busycoq verify/BB62.v. *)
Require Export String.
Require Export NArith.
From BusyCoq Require Export Individual72.
From BusyCoq Require Export TC.

Module TC72 := TC BB72.
Export TC72.

Open Scope string.
