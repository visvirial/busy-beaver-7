open Tcx
let rec pos_of_int k = if k = 1 then XH else if k land 1 = 1 then XI (pos_of_int (k lsr 1)) else XO (pos_of_int (k lsr 1))
let n_of_int k = if k = 0 then N0 else Npos (pos_of_int k)
let ascii_of_char c = let b i = (Char.code c lsr i) land 1 = 1 in Ascii (b 0, b 1, b 2, b 3, b 4, b 5, b 6, b 7)
let str_of s = let r = ref EmptyString in for i = String.length s - 1 downto 0 do r := String (ascii_of_char s.[i], !r) done; !r
let () =
  let tm = Sys.argv.(1) and t = int_of_string Sys.argv.(2) and n0 = int_of_string Sys.argv.(3) in
  let t0 = Unix.gettimeofday () in
  let r = run (str_of tm) (n_of_int t) (nat_of_N (n_of_int n0)) in
  Printf.printf "%b %.3f\n" r (Unix.gettimeofday () -. t0)
