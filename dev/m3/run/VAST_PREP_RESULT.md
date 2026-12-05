# M3 support for rented hosts (Vast/Akash): results (2026-12-04)

The production feeder (S4, host_a/host_b/host_c) was not touched (state/, results/ and shards/ were only read; however, during
checking `m3.py gates --mode s4` was run once, and `state/gates_s4.txt` was rewritten with the same 4 shards. Identical except for the timestamp).
The procedure is RUNBOOK.md chapter 9, "Adding Vast/Akash hosts".

## 1. Changed files (backups *.bak-20261204)

| File | Content |
|---|---|
| `m3.py` | hosts.conf column 9 `flags` (optional; `nosystemd`); ssh column `@NAME` → `ssh -F RUNDIR/vast/ssh_config NAME` (rsync uses the same `-e`). deploy: for nosystemd, check/install python3, static bpf/certsim (sha256 pinned in SHA_STATIC), check that the binaries run (GLIBC/BMI2), make lib without systemd, `BASE/NOSYSTEMD`, the bench set. feed: the per-host processing is split out into `feed_host()` (same content; only the hostd start uses `h.detach()`), `state/host_<name>.lock`, RETIRED is ignored, DRAIN only collects, and at startup a WARNING is printed for "unfinished jobs assigned to hosts that are not polled". New subcommands `retire HOST [--drain/--gone/--force]`, `sshadd NAME IP PORT [--key]`. stop --hard uses m3kill.sh on nosystemd hosts. |
| `bin/m3hostd.sh` | Only when `BASE/NOSYSTEMD` exists, starts with `setsid nohup nice -n 19 prlimit --as=<jobmem> --core=0 -- m3job.sh`. Otherwise unchanged. |
| `bin/m3kill.sh` (new) | Scans /proc by the session id of the pid file (= session leader, cmdline checked) and sends TERM→KILL. Confirmed that it also stops the separate pgid created by `timeout`. |
| `bin/m3bench.sh` (new) | Fixed benchmark (below). |
| `bin_static/{bpf,certsim,build.sh}` (new) | Static builds. |
| `bench/` (new) | bench_in.txt (first 40 machines of the S4 list of s0000), 2 reference outputs, `m3bench.tar.gz` (standalone kit, 2.3 MB). |
| `vast_guard.sh` (new) | Hard-stop / spending-cap guard (not started). |
| `RUNBOOK.md` | Chapter 9 added. |

m3job.sh / m3stat.sh / start.sh / status.sh / hosts.conf are unchanged. For existing lines (8 columns, plain ssh name), the
ssh, rsync and hostd start command strings are identical to before (checked). BASE/bin on the running host_a/host_b/host_c was not redeployed.

## 2. Findings

- **coqorg/coq:8.20.1** (checked via the image config in the registry): Debian 12 bookworm, glibc 2.36, User coq, opam root
  `~coq/.opam`, switch `4.13.1+flambda` → coqc = `~coq/.opam/4.13.1+flambda/bin/coqc`. opam is not on PATH
  (only via ENTRYPOINT `opam exec --`), but with the full path it runs as is from root. python3-minimal (3.11.2),
  rsync, time, prlimit, numfmt, flock, procps are installed.
- **glibc**: bouncer7 needs up to GLIBC_2.34 → OK. **bpf and certsim need GLIBC_2.38 and do not run on Debian 12**
  (`__isoc23_strtol`/`__isoc23_sscanf`). Builds from the same sources and same flags (bpf: `-O3 -march=x86-64-v3 -pthread` reproduces pinned sha
  0a7f9767…, certsim: `-O2` reproduces 143faa6b…) with `-static` added (bpf 17b81123…, certsim f0dec81b…,
  also reproducible) are shipped for containers. Output matches except for the time column. bpf requires BMI2 (x86-64-v3) → checked in deploy and in the bench.
- **Memory protection**: `prlimit --as` was adopted. VmPeak−VmHWM is about 120 MB for bouncer7 (1.91 GB vs 1.78 GB), 140 MB for bpf
  (RSS a few MB). Exceeding the limit gives `memory allocation ... failed` rc=134 → m3job.sh marks FAILED (same handling as a cgroup OOM kill).
  --core=0 suppresses core dumps. An RSS-monitoring daemon was rejected because of polling gaps and weak process-tree tracking.
- **Peak RSS of S4 jobs** (4 pilot jobs, host_c): bouncer7 2.40–2.62 GB, Coq 0.78–1.03 GB, bpf 3 MB.
  In the 20-job dry run, bouncer7 2.37–2.39 GB. → **slots = min(usable CPUs, floor(RAM_GB × 0.85 / 2.7))**
  (usable CPUs = cgroup cpu.max, RAM = cgroup memory.max; inside a container /proc/meminfo and nproc show the whole host).
  Time per job (1 host_c core): bpf about 1,300 s + bouncer7 about 13,500 s + Coq about 5,400 s ≈ 5.6 h; disk is a few MB per job.

## 3. Reference benchmark (m3bench.sh, 40 machines, with output check)

| Host | Condition | Wall time per copy | host_a core equivalent |
|---|---|---:|---:|
| host_a 5950X | 1 copy (alongside 15 production jobs, load 16/32) | **346.9 s** | 1.00 (definition) |
| host_a | 15 copies at once (alongside 15 production jobs, 30/32 threads) | mean **490.8 s** (481.7–499.3) | **0.71/copy**, total 10.6 |
| host_b 9950X | 1 copy (load about 30/32) | 199.9 s | 1.74 |
| host_c 7950X | 1 copy (alongside 20 production jobs) | 202.3 s | 1.71 |
| host_c docker (coqorg/coq, --cpus 3) | 1 / 3 copies | 212.7 / 218.5 s | 1.63 / 1.59 (ACCEPT) |

0 output mismatches across all copies. **Acceptance criterion**: per-copy speed with all slots running = 346.9 / mean wall time ≥ 0.50 host_a cores
(host_a itself under full load gives 0.71). Host capacity = slots × that value. Prices are compared as $/h ÷ (host_a core equivalent).

## 4. Local tests (docker on host_c, coqorg/coq:8.20.1, root + sshd, `--cpus 3 --memory 12g --memory-swap 12g`)

scratch: `$WORK/m3vastprep/` (deleted). Host `ctest` = `@ctest` + `nosystemd`; for comparison `host_c_local` (local,
systemd path).

1. `sshadd` → connection OK with `ssh -F` / rsync -e / accept-new + a dedicated known_hosts.
2. `deploy ctest --selftest`: python3 OK, sha256 (static builds) OK, coqc differs (OCaml 4.13.1) so lib is made in the container
   (ten-odd seconds), Print Assumptions Closed, S3 selftest OK.
3. Ran 2 S4 jobs (dry s0003, s0014) in the container: both hostd and job without systemd, session leader, nice 19,
   `Max address space 4294967296` checked in /proc. After collection, **identical to the dry-run results** (decided.txt, dec.certs, bpf.tsv
   columns 1-5, dec.tsv except times, lemmas, xc, spot, check, generated .v, input.md5).
4. retire (normal): with ctest holding 1 uncollected DONE, 1 running, 1 queued, `retire ctest` → kills the running one, collects DONE,
   returns 2 jobs to the pool, RETIRED. After a feeder restart ctest is not polled, and the 2 returned jobs were sent to host_c_local.
   The results of the 6 jobs on host_c_local (systemd path) were also checked against the dry run (5 below).
5. Check after collecting all 6 jobs: (this line was never filled in; see 4 for the comparison with the dry run)
6. retire --drain: leaves the 1 running job and returns only the 1 queued job. A feeder in DRAIN only polls and collects and sends nothing;
   while retire runs, `busy (retire in progress) -> skip this round` (lock) was confirmed.
7. retire (unreachable): after `docker stop`, `retire ctest` → automatically treated as GONE, and the 1 job that was running goes back to the pool.
8. Redeploying a host with the same name: RETIRED → ACTIVE, deletes the old queue/done/run (a bug where an old queue would run was found during testing and fixed).
9. Guard (fake vastai): within hard_at−20 min → retire → destroy; unregistered m3s4 instances give ALERT; destroy at the spending cap;
   destroy after hard_at; instances with a different label are not touched; exits when no labeled instances remain.
10. **akash1 (ubuntu:24.04, root, Coq 8.20.1/OCaml 4.14.2 by opam, EPYC 7742, cgroup 16 CPU / 48 GB)**:
    sending host_c's .vo files as is gave "inconsistent assumptions over library Coq.Init.Prelude", and deploy stopped at the Print
    Assumptions check (the version string is the same as on host_c). Fixed so that nosystemd hosts always make lib on the spot.
    After that, deploy --selftest OK, 2 S4 jobs (s0003, s0014) → collected → identical to the dry run. 1-copy bench 270.8 s
    (1.28 host_a cores), slots=15 (from the cgroup).
11. m3bench.sh: inside the container, reads cgroup cpu.max=3, memory.max=12 GB, slots=3, ACCEPT. Ran the standalone kit on
    `debian:bookworm-slim` (--cpus 1): 219.0 s, output matches, ACCEPT (1.58 host_a cores)

## 5. Commands to add v60/v75/v77/akash1 to production (host_c, `$WORK/tools_bb7/m3/run`; run by main after user approval)

All 4 hosts have already been deployed with --selftest from the staging RUNDIR (deleted) (/root/m3run, static bpf/certsim,
lib made on the spot, Print Assumptions Closed, selftest OK). Redeploying from the production RUNDIR takes tens of seconds with "lib up to date".

```bash
cd $WORK/tools_bb7/m3/run
# 1. ssh config for the production RUNDIR (run/vast/ssh_config, known_hosts also in run/vast/)
python3 m3.py sshadd v60 IP_ADDR SSH_PORT
python3 m3.py sshadd v75 IP_ADDR SSH_PORT
python3 m3.py sshadd v77 IP_ADDR SSH_PORT
python3 m3.py sshadd akash1 PROVIDER_HOST SSH_PORT --key $WORK/akash/id_akash
for h in v60 v75 v77 akash1; do ssh -F vast/ssh_config $h hostname; done
# 2. 4 lines in hosts.conf (slots are main's bench values)
printf '%s\t@%s\t/root/m3run\t%s\t%s\t3G\t4G\t/root/.opam/bb/bin/coqc\tnosystemd\n' \
  v60 v60 158 158  v75 v75 61 61  v77 v77 107 107  akash1 akash1 15 15 >> hosts.conf
tail -5 hosts.conf
# 3. deploy from the production RUNDIR just in case (fast if nothing changed; selftest not needed)
for h in v60 v75 v77 akash1; do python3 m3.py deploy $h | tail -1; done
# 4. restart the feeder (the queues on host_a/host_b/host_c do not stop)
touch state/FEED.STOP
until tail -5 state/feed.log | grep -q 'FEED.STOP -> exit'; do sleep 10; done
./start.sh --mode s4
sleep 120; ./status.sh --full | head -20      # running on v60/v75/v77/akash1 should reach the slot counts
# 5. guard (after the feeder restart; hard stop 2026-12-05 12:00 JST, retire 20 min before)
H=$(date -d '2026-12-05 12:00' +%s)
printf 'v60\tVAST_ID\t%s\nv75\tVAST_ID\t%s\nv77\tVAST_ID\t%s\nakash1\tAKASH_DSEQ\t%s\takash\n' $H $H $H $H > vast/instances.tsv
SPEND_CAP=$CAP_USD setsid nohup systemd-run --user --scope -q -p MemoryMax=512M nice -n 10 ./vast_guard.sh >> vast/guard.out 2>&1 < /dev/null &
sleep 5; tail -3 vast/guard.log
```

- **Mind the job length**: 1 S4 job = about 5.6 h on 1 host_c core ≈ 9.6 host_a core-hours. If one slot runs at s host_a cores
  (main's full-load bench value), 1 job ≈ 9.6/s hours (about 10 h at s=1). Retiring at 12:00 discards half-finished jobs,
  which then restart from scratch elsewhere. To discard less, around 12:00 − 9.6/s hours (around 12-05 02:00 if s≈1) run
  `python3 m3.py retire v60 --drain` (also for v75/v77/akash1): from then on no new jobs start, and running jobs
  run to completion and are collected. The guard's retire at 11:40 then only kills what is left.
- To return a host by hand: `python3 m3.py retire v60 && vastai destroy instance VAST_ID`; for Akash
  `python3 m3.py retire akash1 && python3 $WORK/akash/akash.py close DSEQ`.
- The guard also handles Akash lines (column 4 `akash`): at hard_at, retire --force → `akash.py close DSEQ` → `vast/closed_akash1`.
  Akash is not included in the spending estimate.
- The bb7-m3vast-benchstop timer at 16:30 and the akash close timer at 18:00 must be stopped on the main side (otherwise they destroy/close the hosts;
  even then, running `python3 m3.py retire NAME --gone` afterwards returns the jobs to the pool).

## 6. Remaining risks

- **retire assumes the feeder from the 2026-12-04 version of m3.py** (host locks and RETIRED/DRAIN handling). The feeder running now is
  old code, so use it only after the restart that adds the rented hosts (procedure above). The old feeder also respects BASE/STOP, so
  new submissions stop, but there is no lock to prevent races with collection.
- retire kills running jobs (1 S4 job ≈ 5.6 h per host_c core, possibly longer on rented hosts). Switching to
  `retire --drain` 6–8 h before the planned return reduces discarded work. Always write the hard stop (instances.tsv) as "rental time + planned duration".
- Keys are per Host (`sshadd --key`, default `~/.ssh/id_ed25519` = registered with Vast; Akash uses `$WORK/akash/id_akash`).
- Vast hosts print a banner to stderr on ssh login, but stdout is clean, so rsync and m3stat are fine (checked).
- Caution when redeploying existing hosts (as before): `--rebuild` or a change in the lib version deletes and rebuilds lib, so
  do not deploy to host_a/host_b/host_c while jobs are running (this change does not alter the stamp of existing hosts).
- The guard's spending estimate is dph_total × elapsed time (storage and transfer charges not included). Set the cap a little low.
- Vast reuses the same ip:port for different instances → `sshadd` removes the old known_hosts line. Skipping sshadd leads to
  a refused connection even with accept-new.
- On `nosystemd` hosts jobmem is a per-process limit (not the total for the job). In S4 one sequential process dominates, so
  it is effectively the same, and the slots formula (0.85 / 2.7 GB) protects the whole. On a container-wide OOM the kernel kills the largest process
  (= bouncer7), that job becomes FAILED → `m3.py retry` sends it elsewhere.
- (Existing) `m3.py stop --hard` on host_c stops the m3j jobs of **all RUNDIRs** with `systemctl --user stop 'm3j-*'`.
  stop --hard was not used in the scratch tests either.
- Akash: there is no ssh, so joining production needs a different mechanism (not started). The bench alone is possible with the standalone kit.
