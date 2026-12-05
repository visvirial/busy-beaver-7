#!/bin/bash
# Rebuild the BB(7) holdout list of 12,662,080 TMs (TMBR Nov 2026 count) from public Google Drive files.
# Run on host_a in $SCRATCH/bb7/status . Verified 2026-11-29: md5(cur.txt)=6e1eb8b1729e4274a9e985a377261814
set -e; export LC_ALL=C
dl(){ curl -sL "https://drive.usercontent.google.com/download?id=$1&export=download&confirm=t" -o "$2"; }
dl 16gPFf6O5oz-JVFiDq43Hxe2AVTqX4VqX h15743264.zip      # 7x2_holdouts_15743264.txt.zip (Oct 18 2026)
dl 13D8EkcpcfBjVc_M47KAycUhdIIxbrDIZ inf3050135.zip     # finlay decider_maxT_100k_exploop_arithseq_solved_infinite_3050135
dl 1T0OUuA54sDXZ-zb2QtoHoj-eDtOeuoiW halt37807.zip      # finlay ..._solved_halting_37807
dl 1nE9ASSXzzLrnp5isLFQrPN9kNKPPwbHZ novel6758.zip      # novel_holdouts_6758 (finlay TNF children, Nov 21)
dl 14sJfaIXQ2Q8JCwhow9tfb0_3TJAT_Bvw gpuchild66136.zip  # gpu_children_holdouts_66136 (DavidSG children, NOT yet merged)
x(){ unzip -p $1 "*.txt" -x "__MACOSX/*" 2>/dev/null | grep -E "^[01A-Z-]{6}(_[01A-Z-]{6}){6}" | cut -c1-48 | sort -u -S2G; }
x h15743264.zip > base.txt; x inf3050135.zip > inf.txt; x halt37807.zip > halt.txt; x novel6758.zip > novel.txt
sort -m inf.txt halt.txt | uniq > rm.txt
comm -23 base.txt rm.txt | sort -m - novel.txt | uniq > cur.txt
wc -l cur.txt   # expect 12662080
