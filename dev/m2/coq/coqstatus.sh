#!/bin/bash
# coqstatus.sh: one-line status of the BB(7) M2 Coq certification (host_c, reads the files coqfeed.sh keeps up to date
# every 5 min; nothing is computed remotely). ETA = now + remaining iterations / rate of the last ~2 h; the remaining
# iterations count the pending lemmas on both hosts plus the main batches not handed out yet (at the mean cost of the
# handed-out ones). The OUT-rerun TCs (r000..) are not in the ETA until they are handed out.
H=$(cd "$(dirname "$0")" && pwd); S=$H/state
fp=$(cat "$H/feed.pid" 2>/dev/null); fe=down; [ -n "$fp" ] && [ "$(cat /proc/$fp/comm 2>/dev/null)" = coqfeed.sh ] && fe=up
nb=$(grep -c '^b' "$S/labels" 2>/dev/null); m2=$(grep '^M2' "$S/labels" 2>/dev/null | cut -c4-)
# 2026-12-01: every host of hosts.tsv (off hosts are shown as off); model rate = sum of hosts.tsv rates of non-off hosts
HLIST=$(awk -F'\t' '!/^#/ && NF>=7 {print $1 ":" $6 ":" $5}' "$H/hosts.tsv")
hs=$(for e in $HLIST; do h=${e%%:*}; st=$(echo "$e" | cut -d: -f2); if [ "$st" = off ]; then echo -n "$h[off] "; else echo -n "$h[$(tr '\n' ' ' < "$S/flags_$h" 2>/dev/null | sed 's/ $//')${st:+ $st}] "; fi; done)
mrate=$(for e in $HLIST; do [ "$(echo "$e" | cut -d: -f2)" = off ] || echo "$e" | cut -d: -f3; done | awk '{s+=$1} END{printf "%.3e", s}')
WIN=${COQSTATUS_WIN:-7200}
awk -F'\t' -v now="$(date +%s)" -v mrate="$mrate" -v W="$WIN" -v fe="$fe" -v nb="$nb" -v m2="$m2" -v hs="$hs" -v FD="$H/feed.done" -v HI="$H/hist.tsv" '
  FNR==1 && FILENAME!=FD && FILENAME!=HI {next}
  FILENAME==FD { if($1 ~ /^b/) ab++; else ar++; next }
  FILENAME==HI { t[++nh]=$1; d[nh]=$2; next }
  { m+=$3; p+=$6; f+=$7; r+=$8; di+=$10; pi+=$11; cs+=$12; if($13=="done") dn++; if($1 ~ /^b/){bt+=$10+$11; bn++} }
  END{
    j=1; for(i=nh;i>=1;i--) if(t[nh]-t[i]>=W){j=i; break}
    rate=(nh>1 && t[nh]>t[j]) ? (d[nh]-d[j])/(t[nh]-t[j]) : 0
    avg=bn?bt/bn:0; rem=pi+(127-ab)*avg
    model=mrate+0                          # sum of the hosts.tsv rates (non-off hosts)
    win=t[nh]-t[j]; use=(win>=W/2 && rate>0)? rate : model
    eta=(use>0)? strftime("%Y-%m-%d %H:%M", now+rem/use) : "?"
    printf "coq: proven %d/%d handed (%d b + %d r labels, %d done) failed %d retry %d | core-h %.0f | rate %.2e it/s (%s, last %.1f h; model %.2e) | rem %.2e it | ETA(main) %s JST | %s| M2 verified %d/127 %s | feeder %s\n",
      p, m, ab, ar, dn, f, r, cs/3600, use, (use==rate?"measured":"model"), win/3600, model, rem, eta, hs, nb, m2, fe }' \
  "$H/feed.done" "$H/hist.tsv" "$H/progress.tsv"
