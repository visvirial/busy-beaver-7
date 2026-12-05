Small experiments for the M3 PLAN review (2026-12-01, host_c 1 thread, coqc -Q ../coq/build BusyCoq <file>)
vm_exponential.v        cmultistep (the n0 simulation in Bouncers.v) is exponential under vm_compute (~x2.8/step)
lazy_scaling.v          the same with lazy: 1e2 0.002 s, 1e3 0.021 s, 1e4 0.27 s
lazy_qed_1e5.v          lazy + reflexivity + Qed: at 1e5 steps, eval 2.5 s, Qed 2.3 s, peak RSS 2.1 GB
program_fn_vm_scaling.v split_tape: 0.001/0.006/2.05 s for 5/10/20 segments (exponential). subsumes takes 0.001 s even with 40 segments.
                        grab_tail k=10 0.02 s, k=20 did not finish within 190 s
