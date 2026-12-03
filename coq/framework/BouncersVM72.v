(* Part of this repository (MIT License, see LICENSE). Instantiates BouncersVM.v for BB72, which is derived from
   busycoq verify/BB62.v (https://github.com/ccz181078/busycoq, commit d7ff927, MIT License, Copyright (c) 2023
   Maja Kądziołka; see LICENSES/busycoq-MIT.txt). See coq/framework/README.md. *)
(** BouncersVM instantiated at 7 states, 2 symbols. *)
From BusyCoq Require Export BB72 BouncersVM.
Module BouncersVM72 := BouncersVM BB72.
Export BouncersVM72.
