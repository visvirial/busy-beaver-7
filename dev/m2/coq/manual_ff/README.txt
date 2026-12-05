Manual proofs of the 2 final failures of vast2 (2026-12-01 19:45, host_c, nice 19, Coq 8.20.1, lib = coqopt/lib):
  ff1 1RB0LD_0RC1RG_1RD---_1LE1LA_0RF1LD_1RA0RG_1RF1RA T=477578704 P=2663     Qed 142.9 s  PROVEN (allowed axioms only)
  ff2 1RB0LE_0RC0RD_1LD1RA_0LA1RF_1LF0RC_1RG0RB_---1RD T=631702077 P=31456407 Qed 193.7 s  PROVEN (allowed axioms only)
Cause: both were in one fallback file b099_F0030_FB20261201092635_F0001 on vast2 (slow per core, ~3e5 it/s);
the file hit its wall limit (EXIT 124) right after ff1's Print Assumptions, so worker.py parsed the timeout lines
into ff1's assumption list (false BADAX), and ff2 was TIMEOUT. Not a Coq rejection.
These two must be included when the repo switches to the bitpack format (regenerated from certs/), or added by hand.
