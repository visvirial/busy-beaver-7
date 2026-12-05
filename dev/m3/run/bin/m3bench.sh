#!/bin/bash
# m3bench.sh DIR [N] [--one-only] -- fixed S4 decider benchmark for a candidate host (2026-12-04, see RUNBOOK 9).
#   DIR/bin/{bpf,bouncer7}, DIR/bench/{bench_in.txt,bench_ref_bpf.tsv,bench_ref_dec.tsv}  (m3.py deploy puts them in BASE;
#   the standalone tarball m3bench.tar.gz has the same layout).
#   Workload per copy: bpf --first S4 on 40 fixed machines (first 40 of s0000's S4 list) -> bouncer7 S4 (--max-candidates
#   100) on the 31 bpf survivors. Same limits as m3job.sh s4. Deterministic; outputs are compared with the pilot rows.
#   Runs 1 copy, then N copies at once (default N = slots the host can hold: min(cpus, floor(RAM_GB*0.85/2.7)), where
#   cpus = cgroup cpu.max quota or nproc, RAM = cgroup memory.max or MemTotal). Each copy: nice 19, prlimit --as=4G.
#   Output: DIR/bench/result.txt (last line "BENCH ..."), per-copy rows in DIR/bench/copies.tsv.
#   Reference (host_a, Ryzen 9 5950X): see HOST_A1 / HOST_AFULL below (single copy wall s, per-copy wall s at full load).
set -uo pipefail; export LC_ALL=C
D=$(cd "$1" && pwd); shift
N=""; ONE=0
for x in "$@"; do case $x in --one-only) ONE=1 ;; *) N=$x ;; esac; done
HOST_A1=${HOST_A1:-346.9}    # host_a single-copy wall (s), measured 2026-12-04 beside 15 production S4 jobs (load 16/32)
HOST_AFULL=${HOST_AFULL:-490.8} # host_a mean per-copy wall (s), 15 copies beside 15 production jobs (30 of 32 threads busy)
B=$D/bench; W=$B/run.$$; mkdir -p "$W"; trap 'rm -rf "$W"' EXIT
LIM=(--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048)
PEAK_GB=2.7      # peak RSS of an S4 job (bouncer7 2.37-2.62 GB in the pilot) + margin
# --- host facts ---
cpus_n=$(nproc); quota=""
if [ -r /sys/fs/cgroup/cpu.max ]; then read q p < /sys/fs/cgroup/cpu.max; [ "$q" != max ] && quota=$(awk -v q=$q -v p=$p 'BEGIN{printf "%.1f", q/p}'); fi
cpus=$cpus_n; [ -n "$quota" ] && cpus=$(awk -v a=$cpus_n -v b=$quota 'BEGIN{x=int(b); print (x<a)?x:a}')
memtot=$(awk '/MemTotal/{printf "%.1f", $2/1048576}' /proc/meminfo); cgmem=""
if [ -r /sys/fs/cgroup/memory.max ]; then m=$(cat /sys/fs/cgroup/memory.max); [ "$m" != max ] && cgmem=$(awk -v m=$m 'BEGIN{printf "%.1f", m/1073741824}'); fi
ram=${cgmem:-$memtot}; [ -n "$cgmem" ] && ram=$(awk -v a=$memtot -v b=$cgmem 'BEGIN{print (b<a)?b:a}')
slots=$(awk -v c=$cpus -v r=$ram -v p=$PEAK_GB 'BEGIN{s=int(r*0.85/p); print (s<c)?s:c}')
[ -n "$N" ] || N=$slots
model=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//')
flags=$(grep -m1 '^flags' /proc/cpuinfo); isa=""
for f in avx2 bmi2; do echo "$flags" | grep -qw $f && isa="$isa $f" || isa="$isa NO-$f"; done
stat_cpu() { awk '/^cpu /{t=0; for(i=2;i<=NF;i++) t+=$i; print t, $9}' /proc/stat; }
{
echo "host $(hostname) $(date '+%F %T %Z')"
echo "cpu  $model; nproc $cpus_n; cgroup cpu quota ${quota:-none}; usable cpus $cpus;$isa"
echo "ram  MemTotal $memtot GB; cgroup memory.max ${cgmem:-none} GB -> slots(S4) = min($cpus, floor($ram*0.85/$PEAK_GB)) = $slots"
echo "load $(cut -d' ' -f1-3 /proc/loadavg) (before)"
} | tee "$B/result.txt"
case $isa in *NO-*) echo "BENCH REJECT: CPU lacks avx2/bmi2 (bpf is built for x86-64-v3)" | tee -a "$B/result.txt"; exit 3 ;; esac
one() {  # one copy in W/c$1; prints "copy wall_s bpf_s dec_s ok"
  local c=$W/c$1; mkdir -p "$c"; cd "$c" || return
  local t0 t1 t2
  t0=$(date +%s.%N)
  nice -n 19 prlimit --as=4294967296 -- "$D/bin/bpf" --first --threads 1 "${LIM[@]}" "$B/bench_in.txt" bpf.tsv 2> bpf.err
  t1=$(date +%s.%N)
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $5>0 {print $1}' bpf.tsv > pass.txt
  nice -n 19 prlimit --as=4294967296 -- "$D/bin/bouncer7" --threads 1 "${LIM[@]}" --max-candidates 100 pass.txt dec.tsv 2> dec.err
  t2=$(date +%s.%N)
  local ok=1
  cmp -s <(awk -F'\t' '$1!~/^#/ && $1!="tm"' bpf.tsv | cut -f1-5 | sort) "$B/bench_ref_bpf.tsv" || ok=0
  cmp -s <(awk -F'\t' '$1!~/^#/ && $1!="tm"{o=$1; for(i=2;i<NF;i++) o=o"\t"$i; print o}' dec.tsv | sort) "$B/bench_ref_dec.tsv" || ok=0
  [ $ok = 1 ] || cp bpf.tsv "$B/mismatch_c$1_bpf.tsv"; [ $ok = 1 ] || cp dec.tsv "$B/mismatch_c$1_dec.tsv"
  awk -v c=$1 -v a=$t0 -v b=$t1 -v e=$t2 -v ok=$ok 'BEGIN{printf "%d\t%.1f\t%.1f\t%.1f\t%d\n", c, e-a, b-a, e-b, ok}'
}
run() {  # run K copies at once -> copies.tsv rows "K copy wall bpf dec ok"
  local k=$1 i s0 s1
  s0=$(stat_cpu)
  for i in $(seq 1 $k); do one $i > "$W/r$k.$i" & done; wait
  s1=$(stat_cpu)
  for i in $(seq 1 $k); do echo "$k	$(cat "$W/r$k.$i")"; done >> "$B/copies.tsv"
  local st; st=$(echo "$s0 $s1" | awk '{dt=$3-$1; ds=$4-$2; printf "%.1f", (dt>0)?100*ds/dt:0}')
  awk -F'\t' -v k=$k -v st=$st -v n=$(wc -l < "$B/bench_in.txt") -v k1="$HOST_A1" -v kf="$HOST_AFULL" '
    $1==k {s+=$3; if($3>mx) mx=$3; bad+=($6!=1); c++}
    END {m=s/c; keq=(k1>0)? (c/m)/(1/k1) : 0; per=(k1>0)? k1/m : 0;
         printf "copies %d: mean wall %.1f s (max %.1f), %.3f machines/s per copy, %.2f machines/s total, steal %s%%, output mismatches %d", c, m, mx, n/m, c*n/m, st, bad;
         if (k1>0) printf "; = %.1f host_a-core equivalents (%.2f per copy; host_a full-load copy = %.2f)", keq, per, (kf>0)? k1/kf : 0;
         printf "\n"}' "$B/copies.tsv"
}
: > "$B/copies.tsv"
run 1 | tee -a "$B/result.txt"
[ $ONE = 1 ] || [ "$N" -le 1 ] || run "$N" | tee -a "$B/result.txt"
echo "load $(cut -d' ' -f1-3 /proc/loadavg) (after)" | tee -a "$B/result.txt"
awk -F'\t' -v n="$N" -v one=$ONE -v k1="$HOST_A1" -v slots=$slots -v cpus=$cpus '
  $1==1 {w1=$3} $1==n && n>1 {s+=$3; c++; bad+=($6!=1)} $1==1 {bad+=($6!=1)}
  END { m=(c>0)? s/c : w1; per=(k1>0)? k1/m : 0;
        v=(bad>0)? "REJECT (output mismatch)" : (k1<=0)? "NO-REFERENCE" : (one==1)? "SINGLE-COPY ONLY (no verdict)" : (per>=0.5)? "ACCEPT" : "REJECT (slow)";
        printf "BENCH %s: slots %d of %d cpus, per-slot speed %.2f host_a-core (accept >= 0.50), host %.1f host_a-core eq. (%.1f per 100 cpus)\n",
          v, n, cpus, per, n*per, (cpus>0)? 100*n*per/cpus : 0 }' "$B/copies.tsv" | tee -a "$B/result.txt"
