#!/bin/bash
# rerun_halters.sh: collect every BB(7) halter found so far (M1 sample + finished M2 batches, or the final M2 result
# after ALL_DONE), simulate each exactly (steps, sigma, span, canonical TNF form), and check whether it is already
# in public lists (bbchallenge BB(7) Google Drive halters / holdouts lists, wiki full-text search).
#
# Run from host_c:  bash tools_bb7/m2/halters/rerun_halters.sh [OUTDIR]
#   OUTDIR default: tools_bb7/m2/halters/run_<date>
# Uses: host_a  (reads $SCRATCH/bb7m2 read-only; scratch $SCRATCH/bb7halt_dl)
#       host_b   (exact simulation, NJ parallel jobs under systemd-run MemoryMax, scratch ~/bb7halt_run)
#       host_c    (1 thread: wiki search, final join)
# Env: NJ (host_b jobs, default 16), IN_ONLY=<tsv> (check only these: tm, claimed steps, source), KEEP_DL=1 to keep the downloaded lists on host_a, NOWIKI=1 to skip the wiki search.
set -euo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$HERE/run_$(date +%Y%m%d_%H%M)}
NJ=${NJ:-16}
M2=$SCRATCH/bb7m2
DL=$SCRATCH/bb7halt_dl
mkdir -p "$OUT"
log(){ echo "[$(date '+%F %T')] $*" | tee -a "$OUT/run.log"; }

# ---- 1. collect halters --------------------------------------------------------------------------------------
log "collect halters"
awk -F'\t' '{print $1"\t"$2"\tsample"}' "$HERE/../../m1/measure/halts.tsv" > "$OUT/in_sample.tsv"
ssh -n host_a "cd $M2/out && if [ -e $M2/ALL_DONE ]; then
    f=final_detect.tsv; [ -e \$f ] || f=final_detect.tsv.gz
    (if [ \${f##*.} = gz ]; then zcat \$f; else cat \$f; fi) | awk -F'\t' '\$2==\"HALT\"{print \$1\"\t\"\$3\"\tM2:final\"}'
  else
    for d in verify/b*.DONE; do b=\$(basename \$d .DONE); n=\${b#b};
      awk -F'\t' -v b=\$b '\$2==\"HALT\"{print \$1\"\t\"\$3\"\tM2:\"b}' main/chunks/chunk_000\$n.tsv; done
  fi" > "$OUT/in_m2.tsv"
[ -e "$OUT/in_m2.tsv" ] && ssh -n host_a "test -e $M2/ALL_DONE" && log "M2 ALL_DONE: using final_detect" || log "M2 not done: using verified batches"
# IN_ONLY=<tsv tm<TAB>claimed_steps<TAB>source>: check only these halters (e.g. the M2-ext long search), ignore sample/M2
if [ -n "${IN_ONLY:-}" ]; then : > "$OUT/in_sample.tsv"; cp "$IN_ONLY" "$OUT/in_m2.tsv"; log "IN_ONLY: $(wc -l < "$OUT/in_m2.tsv") rows from $IN_ONLY"; fi
# merge: one row per TM, sources joined with ',', claimed step from M2 (or sample)
awk -F'\t' '{if(!($1 in s)){o[++n]=$1; s[$1]=$3; c[$1]=$2} else {s[$1]=s[$1]","$3; if(c[$1]!=$2) bad[$1]=1}}
  END{for(i=1;i<=n;i++){t=o[i]; print t"\t"c[t]"\t"s[t]"\t"(t in bad?"CLAIM_CONFLICT":"ok")}}' \
  "$OUT/in_sample.tsv" "$OUT/in_m2.tsv" | sort -k1,1 > "$OUT/claims.tsv"
cut -f1 "$OUT/claims.tsv" > "$OUT/ours.txt"
log "halters: $(wc -l < "$OUT/ours.txt") distinct (sample $(wc -l < "$OUT/in_sample.tsv"), M2 rows $(wc -l < "$OUT/in_m2.tsv"))"

# ---- 2. exact simulation on host_b --------------------------------------------------------------------------
log "exact simulation on host_b ($NJ jobs)"
R=bb7halt_run_$$
ssh -n host_b "mkdir -p ~/$R"
scp -q "$HERE/src/hcanon.c" "$OUT/ours.txt" host_b:$R/
ssh -n host_b "cd ~/$R && gcc -O2 -o hcanon hcanon.c && split -n r/$NJ -d -a 3 ours.txt part. && cat > run.sh <<'EOF'
#!/bin/bash
cd \$(dirname \$0)
for p in part.[0-9][0-9][0-9]; do systemd-run --user --scope -q -p MemoryMax=3G -p MemorySwapMax=0 ./hcanon 100000000000 < \$p > \$p.out 2> \$p.err & done
wait; touch DONE
EOF
chmod +x run.sh && setsid nohup ./run.sh > run.log 2>&1 < /dev/null &"
# watchdog: poll until DONE or run.sh gone
while ! ssh -n host_b "test -e ~/$R/DONE"; do
  ssh -n host_b "pgrep -x run.sh >/dev/null" || { sleep 5; ssh -n host_b "test -e ~/$R/DONE" && break; log "ERROR: host_b run.sh died"; exit 1; }
  sleep 30
done
ssh -n host_b "cd ~/$R && cat part.*.err" > "$OUT/sim.err"
ssh -n host_b "cd ~/$R && cat part.[0-9][0-9][0-9].out" | sort -k1,1 > "$OUT/sim.tsv"
ssh -n host_b "rm -rf ~/$R"
[ -s "$OUT/sim.err" ] && { log "ERROR: simulator stderr not empty"; cat "$OUT/sim.err"; exit 1; }
nh=$(awk -F'\t' '$2=="HALT"' "$OUT/sim.tsv" | wc -l)
nmis=$(join -t $'\t' "$OUT/claims.tsv" "$OUT/sim.tsv" | awk -F'\t' '$5!="HALT" || $2!=$6' | wc -l)
log "simulated: HALT $nh, step mismatches vs claims $nmis"

# ---- 3. public lists (host_a) ------------------------------------------------------------------------------
log "public lists on host_a"
scp -q "$HERE/src/hcanon.c" host_a:/tmp/hcanon_$$.c
ssh -n host_a "mkdir -p $DL && mv /tmp/hcanon_$$.c $DL/hcanon.c && cd $DL && gcc -O2 -o hcanon hcanon.c"
cut -f8 "$OUT/sim.tsv" | sort -u > "$OUT/ours_canon.txt"
scp -q "$OUT/ours.txt" "$OUT/ours_canon.txt" host_a:$DL/
ssh host_a "systemd-run --user --scope -q -p MemoryMax=12G -p MemorySwapMax=0 bash -s" > "$OUT/lists_check.tsv" 2> "$OUT/lists_check.err" <<EOF
set -e; export LC_ALL=C; cd $DL; mkdir -p lists
dl(){ [ -s "\$2" ] || { curl -sL "https://drive.usercontent.google.com/download?id=\$1&export=download&confirm=t" -o "\$2"; echo "\$2 \$1 \$(stat -c %s \$2) \$(date -Is)" >> dl.log; }; }
# Phase 3 folder 1YZNpzqhmVuopX5Qgz8vvcpnY1c7EXax4, gpu_enumeration 1tiA5NhZ3odpVWt69j0evxVQ6KIhxVpe0,
# decider_maxT_100k_enumeration 1rU5nb1PP9g_qmroDPrREyKDkcjZZWp9A, undecided_06.06 1mxNs8v9dg2V2TZ-lRRyWN0QdujM1Yh2s
dl 1T0OUuA54sDXZ-zb2QtoHoj-eDtOeuoiW halt37807.zip
dl 1k7RFIyZTHMhcPhDrSdpZ0BooJqBM68OL gpu_simmed_halters_873703.zip
dl 1OeQaDqnM-U-kTfjGjN4a5_b2Ma6ZMU2P gpu_tnf_complete_halt_861325.zip
dl 16au3WtvyRP7aUBdGAC4pAp7j6yZvXhwJ halters_06.06.2026.txt.gz
dl 1JldQxOkbVKUTlkunsFWKE3eoJ_yykIwu gpu_halting_base_for_enumeration.zip
dl 1E7LZKVXGPQ2h61DI6LBfY_LKQM_BhDSK inductive_solved_halting_1599.zip
dl 1RgVGyBTA29WgxG0n_YBKACVKb1qcZc7M inductive_ready_for_enum.zip
dl 1TdVvZMzXeS4SNS0Tb3JbF6dfvaNl7qdu gpu_children_346584.zip
dl 1GFumm3tzm58Yxza_sD_BdJ3RMY_DKmRv h17823260.zip
dl 1bFEVh7erOpVHNcb_uzjSK980OgXknqOX u16949557.txt.gz
dl 16gPFf6O5oz-JVFiDq43Hxe2AVTqX4VqX h15743264.zip
dl 1nE9ASSXzzLrnp5isLFQrPN9kNKPPwbHZ novel6758.zip
dl 14sJfaIXQ2Q8JCwhow9tfb0_3TJAT_Bvw gpuchild66136.zip
norm(){ awk '{tm=\$1; n=split(tm,a,"_"); s=""; for(i=1;i<=n;i++){x=a[i]; o=""; for(j=1;j<=length(x);j+=3){t=substr(x,j,3); if(t ~ /^[01][LR][^A-G]\$/) t="---"; o=o t}; s=s (i>1?"_":"") o}; print s}'; }
for f in *.zip *.gz; do b=\${f%.zip}; b=\${b%.txt.gz}; [ -s lists/\$b.txt ] && continue
  if [ \${f##*.} = zip ]; then unzip -p \$f "*.txt" -x "__MACOSX/*"; else zcat \$f; fi 2>/dev/null | grep -E '^[01-]' | norm | sort -u -S2G > lists/\$b.txt; done
sort -u ours.txt > o.txt; sort -u ours_canon.txt > oc.txt
for f in *.zip *.gz; do b=\${f%.zip}; b=\${b%.txt.gz}; l=lists/\$b.txt; n=\$(wc -l < \$l)
  comm -12 o.txt \$l | sed "s/\$/\t\$b\texact/"
  # canonical match for the small (halter / children) lists: canonicalise every entry with hcanon EARLY mode
  if [ \$n -lt 2000000 ]; then [ -s lists/\$b.canon ] || ./hcanon 1000000 1 < \$l | cut -f8 | sort -u > lists/\$b.canon
    comm -12 oc.txt lists/\$b.canon | sed "s/\$/\t\$b\tcanon/"; fi
  printf "#LIST\t%s\t%s\n" \$b \$n ; done
EOF
grep -v '^#LIST' "$OUT/lists_check.tsv" | sort -u > "$OUT/list_hits.tsv" || true
grep '^#LIST' "$OUT/lists_check.tsv" | cut -f2,3 > "$OUT/lists_compared.tsv"
ssh -n host_a "cat $DL/dl.log" > "$OUT/download_log.txt" || true
[ "${KEEP_DL:-0}" = 1 ] || ssh -n host_a "rm -rf $DL"

# ---- 4. wiki full-text search (MediaWiki API; both '---' and '1RZ' spellings) -----------------------------
: > "$OUT/wiki_hits.tsv"
if [ "${NOWIKI:-0}" != 1 ]; then
  log "wiki search"
  # 1RZ spelling: one query per '---' position (only the halting transition is written 1RZ; others stay '---')
  (cat "$OUT/ours.txt"; awk '{n=split($0,a,"---"); for(i=1;i<n;i++){s=""; for(j=1;j<=n;j++){s=s a[j]; if(j<n) s=s (j==i?"1RZ":"---")}; print s}}' "$OUT/ours.txt") | sort -u > "$OUT/wiki_q.txt"
  systemd-run --user --scope -q -p MemoryMax=1G -p MemorySwapMax=0 python3 -I "$HERE/src/wiki_search.py" "$OUT/wiki_q.txt" > "$OUT/wiki_search.tsv"
  awk -F'\t' '$2!=0' "$OUT/wiki_search.tsv" > "$OUT/wiki_hits.tsv"
fi

# ---- 5. final table ---------------------------------------------------------------------------------------
log "final table"
python3 -I "$HERE/src/make_table.py" "$OUT/claims.tsv" "$OUT/sim.tsv" "$OUT/list_hits.tsv" "$OUT/wiki_hits.tsv" > "$OUT/halters.tsv"
log "done: $OUT/halters.tsv  ($(($(wc -l < "$OUT/halters.tsv")-1)) halters; known (in a public halter list or on the wiki): $(awk -F'\t' 'NR>1 && $15=="yes"' "$OUT/halters.tsv" | wc -l); step_check MISMATCH: $(awk -F'\t' 'NR>1 && $11!="ok"' "$OUT/halters.tsv" | wc -l))"
