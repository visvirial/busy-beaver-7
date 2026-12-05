#!/bin/bash
# norm.sh FILE.tsv  -- print the TSV with the timing columns blanked to 'T' (everything else verbatim).
#   bpf rows    (header 'tm reason records sim_steps candidates t_sim t_enum [cand_forward t_forward]'): cols 6, 7, (9)
#   bouncer7    (header 'tm result ... split_ok time_s', 20 cols): col 20
#   Comment/header lines ('# ...', 'tm\t...') are kept verbatim.  ERROR rows keep their (constant) zero columns.
awk -F'\t' -v OFS='\t' '
  /^#/ || /^tm\t/ { if ($0 ~ /^tm\t/) { hb = ($2 == "reason") } print; next }
  hb { $6 = "T"; $7 = "T"; if (NF >= 9) $9 = "T"; print; next }
  { $NF = "T"; print }' "$1"
