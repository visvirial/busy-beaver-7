#!/bin/bash
# verify_batch.sh LABEL CHUNKFILE BATCHFILE|- VERIFYDIR GPU_SECONDS
# CPU check of one finished gpulin chunk (run by m2_master.sh under a MemoryMax scope):
#  - optional: first column == the batch input file (same machines, same order)
#  - certcheck every TC/CYCLER certificate (tm t0 p d), must be all OK
#  - hsim (independent simulator, MAXSTEPS) every HALT row, must halt at exactly the same step
# Appends one line to $PROGRESS and writes VERIFYDIR/LABEL.DONE (same line).
# exit 0 ok, 2 input/format problem, 3 cert BAD or halt mismatch (fatal), 4 checker crash
set -u
LAB=$1; F=$2; BF=$3; VD=$4; GPU_S=$5
R=$(cd "$(dirname "$0")" && pwd)
P=${VPAR:-10}; MS=${MAXSTEPS:-1073741824}; PROGRESS=${PROGRESS:-$SCRATCH/bb7m2/progress.tsv}
T0=$(date +%s); d=$VD/$LAB; rm -rf "$d"; mkdir -p "$d"
[ -s "$F" ] || { echo "$LAB: empty or missing $F"; exit 2; }
if [ "$BF" != "-" ]; then
  cmp -s <(cut -f1 "$F") <(grep '^[0-9-]' "$BF" | cut -d' ' -f1 | tr -d '\r') || { echo "$LAB: machines/order differ from $BF"; exit 2; }
fi
n=$(wc -l < "$F")
read -r TC CY HA OU UN BT < <(awk -F'\t' '{c[$2]++} END{print c["TC"]+0, c["CYCLER"]+0, c["HALT"]+0, c["OUT"]+0, c["UNKNOWN"]+0, c["BADTM"]+0}' "$F")
[ $((TC + CY + HA + OU + UN + BT)) -eq "$n" ] || { echo "$LAB: unknown status values"; exit 2; }
awk -F'\t' '$2=="TC"||$2=="CYCLER"{print $1, $4, $5, $6}' "$F" > "$d/certs"
awk -F'\t' '$2=="HALT"{print $1, $3}' "$F" > "$d/halts"
NC=$(wc -l < "$d/certs"); NH=$(wc -l < "$d/halts")
(cd "$d" && split -n r/$P -d -a 2 certs c. && split -n r/4 -d -a 2 halts h.)
# job list: certcheck parts + hsim parts, at most P processes at a time
{ for f in "$d"/c.??; do echo "C $f"; done; for f in "$d"/h.??; do echo "H $f"; done; } |
  xargs -P "$P" -L 1 bash -c '
    if [ "$0" = C ]; then "'"$R"'/certcheck" < "$1" > "$1.out"; else cut -d" " -f1 "$1" | "'"$R"'/hsim" '"$MS"' > "$1.out"; fi
    echo $? > "$1.rc"'
crash=$(cat "$d"/*.rc | grep -vc '^0$')
okc=$(cat "$d"/c.??.out | grep -c '^OK ')
bad=$(cat "$d"/c.??.out | grep -c '^BAD ')
[ $((okc + bad)) -ne "$NC" ] && crash=$((crash + 1))
mism=0
for f in "$d"/h.??; do
  [ "$(wc -l < "$f")" -ne "$(wc -l < "$f.out")" ] && { crash=$((crash + 1)); continue; }
  m=$(paste -d' ' "$f" "$f.out" | awk '$1!=$3 || $4!="HALT" || $2!=$5' | tee -a "$d/halt_mismatch.txt" | wc -l)
  mism=$((mism + m))
done
cat "$d"/c.??.out | grep '^BAD ' > "$d/cert_bad.txt"
VS=$(( $(date +%s) - T0 ))
line=$(printf '%s\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%s\t%d\t%d\t%d\t%d\t%s' "$LAB" "$n" "$TC" "$CY" "$HA" "$OU" "$UN" "$bad" "$mism" "$GPU_S" "$VS" "$BT" "$NC" "$crash" "$(date '+%F %T')")
if [ "$crash" -gt 0 ]; then echo "$LAB: checker crash/incomplete ($crash): $line"; exit 4; fi
# keep only the small evidence files
rm -f "$d"/c.?? "$d"/h.?? "$d"/*.rc
gzip -f "$d"/c.??.out "$d"/h.??.out
( flock 7; [ -s "$PROGRESS" ] || printf 'batch\tn\tTC\tCYCLER\tHALT\tOUT\tUNKNOWN\tcert_bad\thalt_mismatch\tgpu_s\tverify_s\tBADTM\tncert\tcrash\tfinished\n' > "$PROGRESS"
  echo "$line" >> "$PROGRESS" ) 7> "$PROGRESS.lock"
if [ "$bad" -gt 0 ] || [ "$mism" -gt 0 ]; then echo "$LAB: cert BAD $bad, halt mismatch $mism"; exit 3; fi
echo "$line" > "$VD/$LAB.DONE"
exit 0
