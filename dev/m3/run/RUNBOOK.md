# M3 production RUNBOOK (bouncer decider + Coq, host_a + host_b, written 2026-12-01)

The runner set is in `$WORK/tools_bb7/m3/run/`. All commands below are typed on **host_c**, from this directory.

```bash
cd $WORK/tools_bb7/m3/run
```

## 0. Layout (on one page)

```
host_c: m3.py feed (resident via start.sh; systemd scope, MemoryMax=1G, nice 19)
  ├─ sends shards/sNNNN.txt (1000 strided shards, 1 shard ≈ 12.4k machines) to each host's BASE/in/ and queues them in BASE/queue/
  ├─ every 60 s reads each host's m3stat.sh and collects finished jobs' out/ into results/sNNNN/<mode>/ (checks sha256 and input md5)
  └─ after collection, deletes the remote work/ and input
host_a / host_b: m3hostd.sh (one per host; the local queue keeps running even if host_c goes down)
  └─ starts up to slots jobs of m3job.sh SHARD MODE, each with systemd-run --scope -p MemoryMax=<jobmem> -p OOMPolicy=continue nice -n 19
       s3: bpf --first (S3) → split-patched bouncer7 S3 (only what bpf left) → bbatch gen/run/check (t72i, N=30, pa=all, C5 via --input)
           → spot check of 5 machines dropped by bpf → certsim on 20 machines → S4 filter list s4in.txt → summary.tsv
       s4: bpf --first (S4) → bouncer7 S4 (--max-candidates 100) → Coq (N=10, timeout 7200) → spot 3 machines → certsim on all
```

- Each job is 1 thread. Concurrent jobs per host = thread cap (hosts.conf: host_a 15, host_b 30, host_b 26 for S4).
- Each stage writes `<stage>.done`. If a job dies, restarting it on the same host skips finished stages (hostd restarts automatically up to 3 times).
- Binaries: bouncer7 = `gpu/mapping/clean/target/release/bouncer7` (sha256 c2ecaa87…, split-patched version; output fully identical to the unpatched e133c4e4…), bpf = `gpu/proto/bpf` (sha256 0a7f9767…). deploy checks the sha256. **Do not rebuild** (stable rustc gives SIGSEGV. If needed, `cargo +nightly-2026-11-26 (rustc 1.102.0-nightly 6c709eb42 2026-11-25, as embedded in the production c2ecaa87; corrected 2026-12-04)`).
- Coq: each lemma is `Lemma nh_<tm> : ~halts (TM_from_str "<tm>") c0.`. `halts`/`c0` are **those of Individual72** (the same form as the public repo; via the bridge lemma `halts_IV` in lib's `BouncersT72I.v`. Print Assumptions is Closed).
- Directories: `run/` on host_c is production (results/, state/, shards/, failed/). `run/dry/` is a host_c-only dry run, `run/host_b_test/` is the host_b deployment test.

## 1. Before starting (T0 = end of M2 Coq, expected 2026-12-02 16:30-18:00 JST)

1. **Has M2 Coq really finished?**:
   ```bash
   ssh -n host_b 'pgrep -x coqc | wc -l; pgrep -x bb7coqw | wc -l'   # both 0
   ssh -n host_a 'pgrep -x coqc | wc -l; pgrep -x bb7coqw | wc -l'
   ssh -n host_a 'free -g; nproc; uptime'; ssh -n host_b 'free -g; nproc; uptime'
   ```
   - On host_b other processes use about 86 GB. M3 stays within 80 GB (S3: 30 × measured ≤1 GB, cap 3G/job).
   - host_a shares the machine with the host-side threads of the M2-ext GPU job (`host_a_ext.sh`). At most 15 S3 jobs on host_a.
2. **Input**: bring `host_a:$SCRATCH/bb7m2/residual_m2.txt.gz`, made by M2's `make_residual.sh`, to host_c.
   ```bash
   mkdir -p $WORK/tools_bb7/m3/run/input
   rsync -a host_a:$SCRATCH/bb7m2/residual_m2.txt.gz host_a:$SCRATCH/bb7m2/residual_m2.info input/ 2>/dev/null || \
     rsync -a host_a:$SCRATCH/bb7m2/residual_m2.txt.gz input/
   zcat input/residual_m2.txt.gz | wc -l                     # around 12,389,845 (compare with M2's final_summary)
   zcat input/residual_m2.txt.gz | sort -u | wc -l           # same number (no duplicates)
   ```
3. **Shards** (1000 shards, about 1 minute):
   ```bash
   python3 m3.py shard input/residual_m2.txt.gz --nshard 1000
   cat shards/input.info
   ```
4. **Deploy** (1-3 minutes per host. If the coqc build differs from host_c, lib is built on that host with make -j2. Stops if Print Assumptions is not Closed):
   ```bash
   python3 m3.py deploy host_a --selftest
   python3 m3.py deploy host_b --selftest
   ```
   - If coqc is in a different place on host_a, fix column 8 of hosts.conf and run again (`ssh -n host_a 'ls ~/.opam/*/bin/coqc'`).
   - `--selftest` runs 5 S3 machines (3 DECIDED + 2 UNDECIDED) with bpf and bouncer7 and compares with host_c's results.

## 2. Start

```bash
./start.sh --mode s3            # stage 1 (all 1000 shards, host_a + host_b)
./status.sh --full              # after 1 minute, running should be host_a 15 / host_b 30
```

- To start with only one host: `./start.sh --mode s3 --hosts host_b`.
- Resuming is the same command (the feeder will not start twice thanks to a lock; collected shards are not resent).

## 3. Monitoring

```bash
./status.sh                     # 1 line. STATUS: RUNNING|DONE|FAILED|STOPPED|IDLE. exit 0/10/20/30
./status.sh --full              # progress, ETA (completion rate over the last 3 h), running/queued/load/MemAvail/disk per host, FAILED
tail -20 state/feed.log         # record of sends, collections, failures
python3 m3.py gates             # G1-G4 and the inputs for the S4 decision (can be run midway, computed on collected shards)
ssh -n host_b tail -5 $HOME/m3run/hostd.log
ssh -n host_a tail -5 $SCRATCH/m3run/hostd.log
```

- **Watcher (watcher hook)**: only the last line of `./status.sh` needs watching. Run it every 10 minutes and report if `FAILED` or `STOPPED` appears. Example:
  ```bash
  while sleep 600; do s=$(./status.sh); echo "$(date '+%F %T') $s"; case $s in *DONE*|*FAILED*|*STOPPED*) break;; esac; done
  ```
- Conditions for FAILED: a job is FAILED (not DONE after hostd restarts it 3 times, or m3job.sh stopped on a check), a shard with check errors, the feeder died without STOP, or the last poll was more than 15 minutes ago.
- Once the first 20-30 shards are collected, **look at G1-G4 with `python3 m3.py gates`**. If any is FAIL, stop and investigate (section 4 below).

## 4. Stop, resume, failed jobs

```bash
python3 m3.py stop              # quiet stop: feeder exits + STOP on each host (running jobs run to the end, then hostd exits)
python3 m3.py stop --hard       # also stops jobs (systemctl --user stop 'm3j-*'; does not touch M2's bb7coq)
# Resume: the feeder removes STOP on both hosts. Jobs resume from .done
./start.sh --mode s3
# Failed job: logs in failed/<job>/. After fixing
python3 m3.py retry s0123.s3    # the feeder resends it at the next poll
```

- To stop only the feeder (hosts keep working their local queues): `touch state/FEED.STOP`.
- If host_c is rebooted: `./start.sh --mode s3` is enough. The hosts have not stopped.
- user systemd on host_a and host_b has linger=no. When all sessions close, scopes may be stopped. Then jobs die, and become FAILED if hostd cannot restart them → prepare a session (tmux) and resume with `./start.sh` (the feeder restarts hostd).

## 5. Finishing stage 1

When all shards are collected, the feeder writes `state/s3.ALL_DONE` and `state/gates_s3.txt`, puts STOP on each host, and exits.

```bash
./status.sh                     # STATUS: DONE s3 1000/1000 ...
python3 m3.py gates             # G1-G4 (DECISION.md chapter 4)
python3 m3.py final             # reruns bbatch check --input on all shards on host_c (C5). results/decided_s3.txt, final_s3.txt
```

- What `final` checks: the TM string of each lemma that is OK in Coq matches byte for byte a line of the shard input on host_c, the body matches the statement regenerated from the certificate, Closed, no Axioms, no lemma is duplicated across shards, and agreement with the remote decided.txt. It counts FAILED lemmas (if not 0, investigate the cause with certsim and the extracted version).
- Where the results go: `results/sNNNN/s3/` (bpf.tsv.gz, dec.tsv.gz, dec.certs, decided.txt, files.tsv, lemmas.tsv, check.txt, coq_v.tar.gz, coq_logs.tar.gz, spot.tsv, xc.tsv, s4in.txt, summary.tsv, job.log). Expected 1-2 GB in total.

## 6. Stage 2 (S4, optional)

1. Pilot (inputs for G5/G6): `./start.sh --mode s4 --limit 20` (machines passing the S4 filter in the first 20 S3-finished shards, about 50,000 machines).
2. `python3 m3.py gates --mode s4` for G5 (gain ≥ 0.5%, ≤ 250 core-s/decision) and G6 (Coq S4: FAILED 0, RSS ≤ 2 GB, ≤ 60 s/machine).
3. If they pass, run everything: `./start.sh --mode s4` (the pilot part is already collected and skipped). If they fail, stage 2 is not done.
4. When finished, `python3 m3.py final --mode s4` → `results/decided_s4.txt`.
- S4 jobs use MemoryMax 4G (record 2 GB + bit-packed copy). host_b 26 jobs (the ≤ 80 GB rule), host_a 15.

## 7. Cleanup

1. When all stages are done, delete each host's work area (the collected results are on host_c):
   ```bash
   ssh -n host_b 'pgrep -x m3hostd.sh; pgrep -x m3job.sh'      # should print nothing
   ssh -n host_b 'rm -rf $HOME/m3run'
   ssh -n host_a 'pgrep -x m3hostd.sh; pgrep -x m3job.sh'
   ssh -n host_a 'rm -rf $SCRATCH/m3run'
   ```
   - Do not delete the work/ of FAILED jobs until they have been examined.
2. host_c: keep `results/`, `state/`, and `shards/input.info`. `shards/*.txt` (about 650 MB) can be regenerated from the input and may be deleted. Copy only the needed results to the synced folder ($SYNC) after aggregation (the rule is not to write directly inside it).

## 8. Rough numbers (DECISION.md chapter R; from dry run measurements)

| stage | core-h (host_c equivalent) | wall clock (host_a 15 + host_b 30 jobs) |
|---|---:|---|
| stage 1 decider (bpf + patched version) | about 1,120 (0.325 core-s/machine) | |
| stage 1 Coq (t72i) | about 230-340 (2.29 core-s/decision) | |
| stage 1 total | about 1,350-1,500 | **about 38-43 h** (range 30-48 h). 1 shard ≈ host_c 1.35 h / host_b 1.8 h |
| stage 2 (S4) | DECISION.md R.4 | DECISION.md R.5 |

- Only one feeder per RUNDIR (lock). To run s3 and s4 at the same time, stop the s3 feeder with `touch state/FEED.STOP`
  (host queues keep running), run `./start.sh --mode s4 --limit 20` → when done, resume with `./start.sh --mode s3`.
- How to do a dry run (host_c, 2 jobs): `M3RUN=$PWD/dry ./start.sh --mode s3`. Compare results with `python3 dry/compare_S3_all.py`.

## 9. Adding Vast/Akash hosts (added 2026-12-04)

Steps for adding rented containers (Vast, later Akash) to the S4 production run. The behavior of the existing hosts (host_a/host_b/host_c) does not change
(8-column lines in hosts.conf and normal ssh names stay as they are. The new behavior only applies with column 9 `nosystemd` and an ssh column of the form `@name`).

### 9.0 How it works (what is different)

- **Image**: `coqorg/coq:8.20.1` (Debian 12 bookworm, glibc 2.36, user `coq`, opam root `~coq/.opam`,
  switch `4.13.1+flambda`). coqc is **`~coq/.opam/4.13.1+flambda/bin/coqc`** (not on PATH. With the full path,
  `opam env` is not needed and it works as root too). python3-minimal, rsync, `/usr/bin/time`, prlimit, numfmt, flock are present
  (on an image without python3, or with an insufficient one, deploy runs `apt-get install python3`).
  **coqorg/coq cannot be used on Akash** (with user coq, sshd needs sudo and does not start). On Akash we use `ubuntu:24.04` as root,
  start sshd from the SDL command, and install Coq 8.20.1 with `$WORK/akash/coq_setup.sh` into `/root/.opam/bb` (switch bb,
  OCaml 4.14.2) → the coqc column of hosts.conf is **`/root/.opam/bb/bin/coqc`**. Even with the same version string as host_c,
  host_c's .vo files cannot be loaded ("inconsistent assumptions over library Coq.Init.Prelude", confirmed on akash1), so on nosystemd
  hosts deploy **always** builds lib in place (about 20 seconds to 1 minute). Ubuntu 24.04 has glibc 2.39, so the dynamic builds would
  also work, but nosystemd hosts are uniformly sent the static builds.
- **Binaries**: host_c's bpf/certsim need GLIBC_2.38 (`__isoc23_strtol`/`__isoc23_sscanf`) and so do not run on Debian 12.
  Containers are sent **static builds** `bin_static/{bpf,certsim}` from the same source with the same flags (`bin_static/build.sh`,
  sha256 fixed in m3.py's SHA_STATIC; output confirmed identical to the dynamic builds except for the time column). bouncer7 needs only up to
  GLIBC_2.34, so it is sent as is. bpf requires x86-64-v3 (BMI2/AVX2) → deploy and m3bench.sh check the CPU flags.
- **Coq lib**: on nosystemd hosts deploy always runs `nice -n 19 make -j2` on that host (tens of seconds). Stops if Print Assumptions
  is not Closed. (Existing hosts as before: if the coqc version matches host_c, the .vo files are sent.)
- **Starting jobs (flag `nosystemd`)**: deploy puts `BASE/NOSYSTEMD`, and m3hostd.sh starts each job with
  `setsid nohup nice -n 19 prlimit --as=<jobmem> -- m3job.sh ...` (instead of systemd-run). hostd itself also runs under
  `setsid nohup nice -n 19`. Memory protection is the **address space limit (RLIMIT_AS)**: the kernel enforces it immediately per process,
  and it is inherited by children (bpf/bouncer7/bbatch/coqc). An allocation over the limit fails → that job becomes FAILED (handled like a systemd OOM kill).
  Measured VmPeak − VmHWM is about 120 MB for bouncer7, 140 MB with an RSS of a few MB for bpf, and coqc (OCaml 4.13) makes no extra reservation
  (M2 also used `prlimit --as` with the same image). An RSS-watching daemon was considered but not adopted, because it can be exceeded between polls
  and has to follow the process tree. S4 jobmem stays at 4G (peak RSS 2.4-2.6 GB).
- **Stopping**: `BASE/bin/m3kill.sh BASE [JOB...]` (pid file = session leader; TERM→KILL including children via the session id in /proc.
  `pkill -f` is not used). `m3.py stop --hard` uses this on nosystemd hosts.
- **ssh**: writing `@vast1` in the ssh column of hosts.conf makes m3.py use `ssh -F RUNDIR/vast/ssh_config vast1`
  (rsync uses the same `-e`). `~/.ssh/config` is not touched. known_hosts is `RUNDIR/vast/known_hosts`,
  StrictHostKeyChecking=accept-new. The key defaults to `~/.ssh/id_ed25519` (the one registered with the Vast account. For a dedicated key,
  register it with Vast and then use `sshadd --key`).
- **Slot count** (S4, 1 thread per job): `slots = min(usable CPUs, floor(RAM_GB × 0.85 / 2.7))`.
  Usable CPUs = the quota in cgroup `cpu.max` (nproc if none); RAM = cgroup `memory.max` (/proc/meminfo inside a container shows
  the whole host, so it is not used). 2.7 GB = peak RSS of an S4 job (bouncer7 in 4 pilot jobs: 2.40-2.62 GB,
  Coq ≤ 1.03 GB) + margin. m3bench.sh prints this value.

### 9.1 Criteria before renting (m3bench.sh, measured 2026-12-04)

Workload: bpf --first (S4) on the first 40 machines of the S4 list of s0000 → bouncer7 S4 on the remaining 31. The output is compared with the pilot's lines
(REJECT if different). 1 thread per copy, nice 19, prlimit --as=4G.

| host | conditions | wall clock per copy | in host_a cores |
|---|---|---:|---:|
| host_a (Ryzen 9 5950X) | 1 copy (sharing with 15 production S4 jobs, load 16/32) | **346.9 s** | 1.00 (definition) |
| host_a | 15 copies at once (sharing with 15 production jobs = 30/32 threads in use) | mean **490.8 s** (481.7-499.3) | 0.71/copy, 10.6 total |
| host_b (Ryzen 9 9950X) | 1 copy (load about 30/32) | 199.9 s | 1.74 |
| host_c (Ryzen 9 7950X) | 1 copy (sharing with 20 production jobs) | 202.3 s | 1.71 |

- **Acceptance criterion**: speed per copy with all slots running at once = 346.9 / (mean wall clock) ≥ **0.50 host_a cores**
  (host_a itself gives 0.71 at full load). Host capacity = slot count × that value (in host_a cores). Compare prices as
  "$/h ÷ host_a core equivalent". Output mismatch, or no avx2/bmi2, is an immediate REJECT.
- If steal (/proc/stat) is more than a few %, measure again after a while.

### 9.2 Steps (Vast)

All commands are run in `$WORK/tools_bb7/m3/run` on host_c. `vast1` is an example (host name = ssh name = the name in instances.tsv).

1. **Rent** (by hand. Conditions: x86-64-v3, RAM ≥ 2.7 GB × threads / 0.85 preferred, disk ≥ 20 GB, direct ssh):
   ```bash
   vastai create instance OFFER_ID --image coqorg/coq:8.20.1 --disk 30 --ssh --direct --label m3s4
   vastai show instance ID --raw | python3 -c 'import json,sys; i=json.load(sys.stdin); print(i["public_ipaddr"], i["ports"]["22/tcp"][0]["HostPort"])'
   ```
2. **ssh setup and check**:
   ```bash
   python3 m3.py sshadd vast1 IP PORT            # Host vast1 in vast/ssh_config; removes old known_hosts lines
   ssh -F vast/ssh_config vast1 'nproc; cat /sys/fs/cgroup/cpu.max /sys/fs/cgroup/memory.max; df -h /root'
   ```
3. **Add a line to hosts.conf** (a running feeder reads hosts.conf only at startup, so adding it here has no effect yet.
   Slots tentatively 1):
   ```
   vast1	@vast1	/root/m3run	1	1	3G	4G	~coq/.opam/4.13.1+flambda/bin/coqc	nosystemd
   ```
4. **Deploy** (python3 check, static bpf/certsim, lib build, Print Assumptions, S3 selftest):
   ```bash
   python3 m3.py deploy vast1 --selftest
   ```
5. **Bench** (1 copy → as many copies as slots at once. Takes 5-10 minutes):
   ```bash
   ssh -F vast/ssh_config vast1 'cd /root/m3run && bin/m3bench.sh /root/m3run' | tee vast/bench_vast1.txt
   ```
   The last line is `BENCH ACCEPT|REJECT ...`. If REJECT, destroy here (`vastai destroy instance ID`).
   If ACCEPT, set slots_s3/slots_s4 in hosts.conf to the N in `ram ... -> slots(S4) = N`
   (`m3bench.sh DIR K` remeasures with K copies).
6. **Register with the guard and start** (hard stop time = rental time + planned duration):
   ```bash
   printf 'vast1\t%s\t%s\n' ID $(date -d '2026-12-06 09:00' +%s) >> vast/instances.tsv
   pgrep -x vast_guard.sh || (SPEND_CAP=$CAP_USD setsid nohup systemd-run --user --scope -q -p MemoryMax=512M nice -n 10 \
     ./vast_guard.sh >> vast/guard.out 2>&1 < /dev/null &)
   tail -3 vast/guard.log
   ```
7. **Restart the feeder to bring in the new host** (host queues do not stop. Resumes from state/assign.tsv):
   ```bash
   touch state/FEED.STOP
   until grep -q 'FEED.STOP -> exit' <(tail -5 state/feed.log); do sleep 10; done   # at most 1 poll (about 1-3 minutes)
   ./start.sh --mode s4
   ./status.sh --full | grep -E 'vast1|STATUS'                                    # after a few minutes running = slots
   ```
   - The 2026-12-04 feeder prints a WARNING at startup if there are "unfinished jobs assigned to hosts it does not poll".
8. **Before returning (retire)**: kill running jobs, collect all finished jobs, and return the rest to the pool:
   ```bash
   python3 m3.py retire vast1        # ends with "RETIRE vast1: OK, collected X, returned Y jobs to the pool -> safe to destroy"
   vastai destroy instance ID
   ```
   - To stop only new work first and let running jobs finish: `python3 m3.py retire vast1 --drain`
     (returns only the unstarted part of the queue; the feeder keeps collecting) → when they finish, `python3 m3.py retire vast1`.
   - If the instance is already gone / ssh does not work: `python3 m3.py retire vast1 --gone` (a normal retire also falls back to this automatically when ssh is unreachable).
     In that case all uncollected jobs go back to the pool and other hosts redo them.
   - If collecting some job fails, it does not mark RETIRED and stops. `--force` returns those to the pool too (recomputed elsewhere).
   - retire writes RETIRED to state/retired.tsv, and the feeder (2026-12-04 version) no longer polls that host.
     If rented again under the same name, deploy sets it back to ACTIVE. retire and the feeder are mutually exclusive via state/host_<name>.lock.
   - **Note**: retire assumes the feeder of the 2026-12-04 m3.py (= after the restart in step 7).
9. **Guard** (`vast_guard.sh`, every 60 seconds): for instances with label `m3s4`
   - hard_at − 20 minutes: `m3.py retire NAME` (`--force` if that fails) → destroy right after success.
   - On reaching hard_at, or when estimated spend (Σ dph_total × elapsed time) ≥ SPEND_CAP: retire (`--force`, up to 15 minutes) → destroy →
     `retire --gone`.
   - m3s4 instances not in instances.tsv raise an ALERT every time, and are destroyed at the spend cap. Exits when no labeled instances remain.
   - Stop: `touch vast/guard.STOP`. Log: `vast/guard.log`. The API key is not printed.
   - Akash leases use the same guard: in instances.tsv, `akash1<TAB>DSEQ<TAB>hard_at<TAB>akash`. retire at hard_at − 20 minutes,
     at hard_at retire --force → `python3 $WORK/akash/akash.py close DSEQ` → `vast/closed_akash1`. Not included in the spend estimate.
- **Installing Coq (Vast/Akash with ubuntu:24.04 as root)**: `scp -F vast/ssh_config bin/coq_setup.sh vast1:/root/ && ssh -F
  vast/ssh_config vast1 '(setsid nohup bash /root/coq_setup.sh >/dev/null 2>&1 </dev/null &)'` → after about 15-20 minutes
  the last line of `/root/coq_setup.log` is SETUP_DONE. coqc is `/root/.opam/bb/bin/coqc` (column 8 of hosts.conf).

### 9.3 Akash (account not yet created; only the bench prepared in advance)

It runs with only `bench/m3bench.tar.gz` (2.3 MB: bouncer7, static bpf, m3bench.sh, 40 input machines and reference output for comparison).
bouncer7 needs glibc ≥ 2.34, so the image is `debian:bookworm-slim` or `coqorg/coq:8.20.1` (`util-linux`,
`coreutils`, and `gawk` or `mawk` are enough). SDL example (CPU: 1 slot = 1 vCPU + 2.7 GB):
```yaml
services:
  bench:
    image: debian:bookworm-slim
    command: ["bash", "-c", "apt-get update -qq && apt-get install -y -qq curl ca-certificates >/dev/null && curl -fsSL URL_OF_TARBALL | tar xz -C /root && bash /root/m3bench/bin/m3bench.sh /root/m3bench; cat /root/m3bench/bench/result.txt; sleep infinity"]
profiles:
  compute:
    bench: {resources: {cpu: {units: 8}, memory: {size: 24Gi}, storage: {size: 5Gi}}}
```
- Actual operation (2026-12-04, confirmed in the main session): `ubuntu:24.04` + root + sshd started from the SDL command, with the port
  exposed → `ssh -F $WORK/akash/ssh_config akash1`. In this form it can be added to production with the same steps as Vast (9.2):
  `python3 m3.py sshadd akash1 HOST PORT --key $WORK/akash/id_akash` (the key is written per Host), the hosts.conf
  coqc column is `/root/.opam/bb/bin/coqc`, column 9 `nosystemd`. The guard (vast_guard.sh) is Vast-only (stopping Akash leases is separate).
- For the bench only: `scp -F $WORK/akash/ssh_config bench/m3bench.tar.gz akash1:/root/ && ssh -F $WORK/akash/ssh_config
  akash1 'tar xzf /root/m3bench.tar.gz -C /root && bash /root/m3bench/bin/m3bench.sh /root/m3bench'`.
  nproc inside the container returns the whole host (e.g. 128), so slot and copy counts are decided from cgroup cpu.max (e.g. 1600000/100000 = 16) and
  memory.max (e.g. 48 GB) (m3bench.sh does this. Example: slots = min(16, floor(48*0.85/2.7)) = 15).

### 9.4 Local test (2026-12-04, VAST_PREP_RESULT.md)
On host_c, docker was used to bring up `coqorg/coq:8.20.1` with root + sshd (`--cpus 3 --memory 12g --memory-swap 12g`, no systemd, as on Vast),
and in a scratch RUNDIR we tested deploy --selftest with `@ctest` + `nosystemd` → 2 S4 jobs → collection → comparison with the dry run results,
retire (normal / --drain / --gone), m3kill, and the guard (with a fake vastai).
