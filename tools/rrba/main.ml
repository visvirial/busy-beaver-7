(* rrba72 CONFIGS < machines > rows: the RRBA cascade of tools/rrba/configs.tsv on a list of 7-state machines.
   For each machine the configurations are tried in order until one returns true (= the machine is decided by the
   Coq lemma rrba72_loop1_correct / rrba72_loop2_correct with that configuration's parameters). Each attempt has a
   CPU-time limit (last column of CONFIGS; ITIMER_VIRTUAL, so the limit does not depend on the load of the host);
   an attempt that reaches it is abandoned (TIMEOUT) and the next configuration is tried.
   Output, one line per input machine (input order), tab-separated:
     tm  DECIDED|UNDECIDED  config-name|-  attempts (name=fail|NONHALT|TIMEOUT/cpu-seconds, comma-separated)  cpu-seconds
   Nothing here is trusted: every DECIDED row becomes a Coq lemma that is compiled and checked. *)
type cfg = { name : string; b0 : Uint63.t; b1 : Uint63.t; ns : Rrba72.nat; l1 : bool; k : Uint63.t;
             t : Uint63.t; lim : float }

exception Limit

let rec nat_of_int n = if n <= 0 then Rrba72.O else Rrba72.S (nat_of_int (n - 1))

let read_cfgs path =
  let ic = open_in path in
  let rec go acc =
    match input_line ic with
    | exception End_of_file -> close_in ic; List.rev acc
    | l when String.length l = 0 || l.[0] = '#' -> go acc
    | l ->
      (match String.split_on_char '\t' l with
       | [n; b0; b1; ns; l1; k; t; lim] ->
         let i = int_of_string in
         go ({ name = n; b0 = Uint63.of_int (i b0); b1 = Uint63.of_int (i b1); ns = nat_of_int (i ns);
               l1 = (match l1 with "1" -> true | "0" -> false | _ -> failwith ("bad loop1 in " ^ l));
               k = Uint63.of_int (i k); t = Uint63.of_int (i t); lim = float_of_string lim } :: acc)
       | _ -> failwith ("bad config line: " ^ l))
  in
  go []

let cpu () = let t = Unix.times () in t.Unix.tms_utime +. t.Unix.tms_stime

(* run f with a CPU-time limit of lim seconds; None if the limit was reached *)
let with_limit lim f =
  let set v = ignore (Unix.setitimer Unix.ITIMER_VIRTUAL { Unix.it_interval = 0.; Unix.it_value = v }) in
  Sys.set_signal Sys.sigvtalrm (Sys.Signal_handle (fun _ -> raise Limit));
  set lim;
  match f () with
  | r -> set 0.; Some r
  | exception Limit -> set 0.; Gc.compact (); None

let () =
  if Array.length Sys.argv <> 2 then (prerr_endline "usage: rrba72 CONFIGS < machines"; exit 2);
  let cfgs = read_cfgs Sys.argv.(1) in
  if cfgs = [] then failwith "no configuration";
  try
    while true do
      let m = String.trim (input_line stdin) in
      if m <> "" then begin
        let t0 = cpu () in
        let rec go acc = function
          | [] -> ("UNDECIDED", "-", List.rev acc)
          | c :: rest ->
            let s = cpu () in
            let r = with_limit c.lim (fun () -> Rrba72.rrba72_run m c.b0 c.b1 c.ns c.l1 c.k c.t) in
            let a = Printf.sprintf "%s=%s/%.3f" c.name
                (match r with Some true -> "NONHALT" | Some false -> "fail" | None -> "TIMEOUT") (cpu () -. s) in
            if r = Some true then ("DECIDED", c.name, List.rev (a :: acc)) else go (a :: acc) rest
        in
        let st, cn, att = go [] cfgs in
        Printf.printf "%s\t%s\t%s\t%s\t%.3f\n%!" m st cn (String.concat "," att) (cpu () -. t0)
      end
    done
  with End_of_file -> ()
