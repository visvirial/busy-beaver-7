#!/usr/bin/env python3
"""m3.py -- distributed runner for M3 (bouncer decider + Coq) over the M2 residual list.  Runs on host_c.

RUNDIR layout (default: this directory = production; the dry run uses RUNDIR=dry/)
  hosts.conf            TSV: name ssh base slots_s3 slots_s4 jobmem_s3 jobmem_s4 coqc [flags]   ('-' as ssh = local host)
                        ssh '@alias' = ssh -F RUNDIR/vast/ssh_config alias (rented hosts; see sshadd). flags (optional,
                        comma list): nosystemd = container host without (user) systemd: jobs run under setsid + nice 19 +
                        prlimit --as=<jobmem> instead of a systemd scope, static bpf/certsim (Debian 12 glibc 2.36).
  vast/                 ssh_config + known_hosts of rented hosts, instances.tsv (guard), guard.log
  shards/sNNNN.txt      stride shards of the input (line i -> shard i mod NSHARD), shards.tsv (shard n md5), input.info
  state/                assign.tsv, failed.tsv, hosts.json (last poll), feed.log, feed.lock, FEED.STOP, <mode>.ALL_DONE
  results/sNNNN/<mode>/ collected out/ of each job (+ results/sNNNN/<mode>.ok), results/decided_<mode>.txt, final_<mode>.txt
  failed/<job>/         logs of failed jobs

Subcommands
  shard INPUT [--nshard N]          make shards/ (INPUT plain or .gz)
  deploy HOST [--selftest]          copy binaries/scripts/lib to HOST:base, build the Coq lib there if its coqc differs
                                    from host_c's, check Print Assumptions, write slots/jobmem; optional quick self-test
  feed [--mode s3|s4] [--hosts a,b] [--limit K] [--shards s0001,...] [--interval S]
                                    coordinator loop (normally started with start.sh): send shards, (re)start hostd,
                                    collect results, clean remote work dirs; exits when every selected job is collected
  status [--brief] [--mode M]       progress, ETA, failures; last line "STATUS: RUNNING|DONE|FAILED|STOPPED|IDLE ..."
  gates [--mode M]                  G1-G4 (s3) / G5-G6 (s4) and the S4 decision inputs, from the collected summaries
  final [--mode M]                  re-check every shard on host_c (bbatch check --input), write decided_<mode>.txt
  stop [--hard]                     graceful: FEED.STOP + BASE/STOP on hosts; --hard also stops the job scopes
  retry JOB                         clear a FAILED job (sNNNN.s3) so the feeder sends it again
  retire HOST [--drain|--gone] [--force]
                                    take a host out of the run: no new jobs; default = kill its running jobs, collect
                                    every finished job, return all unfinished jobs to the pool (state/assign.tsv), mark
                                    RETIRED in state/retired.tsv (the feeder skips it). --drain: only stop new jobs and
                                    return the not-yet-started ones; running jobs finish and are collected by the feeder.
                                    --gone: host unreachable/destroyed: return everything unfinished without ssh.
  sshadd NAME IP PORT [--key K]     add/replace "Host NAME" in RUNDIR/vast/ssh_config (root@IP:PORT) and drop stale
                                    known_hosts entries; use '@NAME' as the ssh column of hosts.conf
"""
import sys, os, re, json, time, gzip, hashlib, argparse, subprocess, fcntl, math, glob, shutil, tempfile, datetime

HERE = os.path.dirname(os.path.abspath(__file__))
M3 = os.path.dirname(HERE)
SRC = {  # what deploy copies into BASE/bin
    "bouncer7": f"{M3}/gpu/mapping/clean/target/release/bouncer7",   # split-patched (exactly equivalent, ~3x faster)
    "bpf": f"{M3}/gpu/proto/bpf",
    "certsim": f"{M3}/bouncer/measure/sim/certsim",
    "bbatch.py": f"{M3}/bouncer/coq_batch/gen/bbatch.py",
    "m3job.sh": f"{HERE}/bin/m3job.sh",
    "m3hostd.sh": f"{HERE}/bin/m3hostd.sh",
    "m3stat.sh": f"{HERE}/bin/m3stat.sh",
}
SHA = {"bouncer7": "c2ecaa87ca3576c203e9d7eb19a20242c5484135180905037cbbe914dc49a2eb",
       "bpf": "0a7f97673f083e6d034412465b4d84b344b52138789bac47479989e7f423f36c"}
LIBDIR = f"{M3}/bouncer/coq_batch/lib"
LIBSRC = ["LibTactics", "Helper", "Eqb", "HashTable", "TM", "Compute", "Flip", "DirectedCompute", "Subtape", "Bouncers",
          "Pigeonhole", "Permute", "Enumerate", "Individual", "BB72", "Individual72", "BouncersVM", "BouncersVM72",
          "BouncersVMT72", "BouncersT72I"]
# container hosts (flag nosystemd): static builds of the same sources (bin_static/build.sh), pinned separately
SRC_STATIC = {"bpf": f"{HERE}/bin_static/bpf", "certsim": f"{HERE}/bin_static/certsim"}
SHA_STATIC = {"bouncer7": SHA["bouncer7"],
              "bpf": "17b81123243ec339d03b1e5a608e70129c050aed614f33f23bfb7fe1a886f20f",
              "certsim": "f0dec81b232df6db39a72bfb151ad631b9ce83272ae2361c4848bd102b6b564d"}
EXTRA = {"m3bench.sh": f"{HERE}/bin/m3bench.sh", "m3kill.sh": f"{HERE}/bin/m3kill.sh"}   # deployed too (new 2026-12-04)
BENCH = f"{HERE}/bench"
HOST_C_COQC = os.path.expanduser("~/.opam/bb/bin/coqc")
FULL = 12_389_845


def now():
    return time.strftime("%F %T")


class Host:
    def __init__(self, row, rundir=None):
        (self.name, self.ssh, self.base, s3, s4, self.mem3, self.mem4, self.coqc) = row[:8]
        self.slots = {"s3": int(s3), "s4": int(s4)}
        self.mem = {"s3": self.mem3, "s4": self.mem4}
        self.is_local = self.ssh == "-"
        # 2026-12-04 (rented container hosts). Rows with 8 columns and a plain ssh alias behave exactly as before.
        self.flags = set(row[8].split(",")) if len(row) > 8 and row[8] != "-" else set()
        self.nosystemd = "nosystemd" in self.flags
        self.sshcfg = None
        if self.ssh.startswith("@"):
            self.ssh = self.ssh[1:]
            self.sshcfg = f"{rundir}/vast/ssh_config"
        self.sshcmd = ["ssh"] + (["-F", self.sshcfg] if self.sshcfg else [])
        self.rsync_e = (["-e", f"ssh -F {self.sshcfg} -o BatchMode=yes"] if self.sshcfg else [])

    def sh(self, cmd, timeout=600, check=True):
        if self.is_local:
            r = subprocess.run(["bash", "-c", cmd], capture_output=True, text=True, timeout=timeout)
        else:
            r = subprocess.run([*self.sshcmd, "-n", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20", self.ssh, cmd],
                               capture_output=True, text=True, timeout=timeout)
        if check and r.returncode != 0:
            raise RuntimeError(f"[{self.name}] rc={r.returncode}: {cmd[:200]}\n{r.stderr[-2000:]}")
        return r

    def rpath(self, p):
        return p if self.is_local else f"{self.ssh}:{p}"

    def push(self, srcs, dst, extra=()):
        subprocess.run(["rsync", "-a", *self.rsync_e, *extra, *srcs, self.rpath(dst)], check=True, timeout=1800)

    def pull(self, src, dst):
        subprocess.run(["rsync", "-a", *self.rsync_e, self.rpath(src), dst], check=True, timeout=1800)

    def detach(self):
        """prefix that starts a detached daemon on the host (hostd): a user systemd scope, or plain setsid in containers"""
        if self.nosystemd:
            return "setsid nohup nice -n 19"
        return "setsid nohup systemd-run --user --scope -q -p MemoryMax=1G -p MemorySwapMax=0 nice -n 19"


class Run:
    def __init__(self, rundir):
        self.d = os.path.abspath(rundir)
        self.st = f"{self.d}/state"; self.res = f"{self.d}/results"; self.shd = f"{self.d}/shards"
        for p in (self.st, self.res, f"{self.d}/failed"):
            os.makedirs(p, exist_ok=True)
        self.hosts = {}
        hc = f"{self.d}/hosts.conf"
        if os.path.exists(hc):
            for line in open(hc):
                if line.strip() and not line.startswith("#"):
                    h = Host(line.split(), self.d)
                    self.hosts[h.name] = h

    def log(self, msg):
        line = f"{now()} {msg}"
        print(line, flush=True)
        with open(f"{self.st}/feed.log", "a") as f:
            f.write(line + "\n")

    def shards(self):
        p = f"{self.shd}/shards.tsv"
        if not os.path.exists(p):
            return {}
        return {r[0]: (int(r[1]), r[2]) for r in (l.split() for l in open(p)) if r and not r[0].startswith("#")}

    def ok(self, sh, mode):
        return os.path.exists(f"{self.res}/{sh}/{mode}.ok")

    def assign(self):
        a = {}
        p = f"{self.st}/assign.tsv"
        if os.path.exists(p):
            for l in open(p):
                j, h, t = l.rstrip("\n").split("\t")[:3]
                a[j] = h if h != "-" else None
        return {k: v for k, v in a.items() if v}

    def set_assign(self, job, host):
        with open(f"{self.st}/assign.tsv", "a") as f:
            f.write(f"{job}\t{host or '-'}\t{now()}\n")

    def retired(self):
        """state/retired.tsv: host  RETIRED|DRAIN|ACTIVE  time  (last line per host wins); returns {host: state}"""
        p = f"{self.st}/retired.tsv"; r = {}
        if os.path.exists(p):
            for l in open(p):
                x = l.rstrip("\n").split("\t")
                if len(x) >= 2:
                    r[x[0]] = x[1]
        return {k: v for k, v in r.items() if v != "ACTIVE"}

    def set_retired(self, host, state):
        with open(f"{self.st}/retired.tsv", "a") as f:
            f.write(f"{host}\t{state}\t{now()}\n")

    def hostlock(self, host, block=True):
        """per-host lock shared by feed (one poll round) and retire; returns the open file or None if busy"""
        f = open(f"{self.st}/host_{host}.lock", "w")
        try:
            fcntl.flock(f, fcntl.LOCK_EX | (0 if block else fcntl.LOCK_NB))
        except OSError:
            f.close(); return None
        return f

    def failed(self):
        p = f"{self.st}/failed.tsv"
        f = {}
        if os.path.exists(p):
            for l in open(p):
                r = l.rstrip("\n").split("\t")
                if r[1] == "CLEARED":
                    f.pop(r[0], None)
                else:
                    f[r[0]] = r[1:]
        return f


# ---------------------------------------------------------------- shard
def cmd_shard(a, R):
    n = a.nshard
    if R.shards():
        sys.exit("shards/ already exists; remove it first")
    os.makedirs(R.shd, exist_ok=True)
    op = gzip.open if a.input.endswith(".gz") else open
    outs = [open(f"{R.shd}/s{k:04d}.txt", "w") for k in range(n)]
    md5 = hashlib.md5(); total = 0
    with op(a.input, "rt") as f:
        for i, line in enumerate(f):
            tm = line.strip()
            if not tm:
                continue
            md5.update((tm + "\n").encode())
            outs[total % n].write(tm + "\n"); total += 1
    for o in outs:
        o.close()
    with open(f"{R.shd}/shards.tsv", "w") as t:
        t.write("#shard\tn\tmd5\n")
        for k in range(n):
            p = f"{R.shd}/s{k:04d}.txt"
            t.write(f"s{k:04d}\t{sum(1 for _ in open(p))}\t{hashlib.md5(open(p, 'rb').read()).hexdigest()}\n")
    with open(f"{R.shd}/input.info", "w") as t:
        t.write(f"input\t{os.path.abspath(a.input)}\nlines\t{total}\nmd5_of_lines\t{md5.hexdigest()}\nnshard\t{n}\n"
                f"made\t{now()}\n")
    print(f"{total} machines -> {n} shards (~{total // n}/shard) in {R.shd}")


# ---------------------------------------------------------------- deploy
def cmd_deploy(a, R):
    h = R.hosts[a.host]
    B = h.base
    src = dict(SRC, **(SRC_STATIC if h.nosystemd else {}), **EXTRA)   # container hosts: static bpf/certsim
    pins = SHA_STATIC if h.nosystemd else SHA
    for k, s in pins.items():
        got = hashlib.sha256(open(src[k], "rb").read()).hexdigest()
        if got != s:
            sys.exit(f"{k}: sha256 {got} != pinned {s}")
    if h.nosystemd:  # coqorg/coq image (Debian 12): only python3-minimal may be there; we are root there
        h.sh("python3 -c 'import argparse,subprocess,threading,concurrent.futures' 2>/dev/null || "
             "{ export DEBIAN_FRONTEND=noninteractive; (apt-get update -qq && "
             "apt-get install -y -qq --no-install-recommends python3) >/dev/null 2>&1 || "
             "(sudo apt-get update -qq && sudo apt-get install -y -qq --no-install-recommends python3) >/dev/null 2>&1; }; "
             "python3 --version", timeout=900)
    h.sh(f"mkdir -p {B}/bin {B}/lib {B}/queue {B}/done {B}/run {B}/logs {B}/in {B}/work {B}/bench")
    h.push(list(src.values()), f"{B}/bin/")   # every source basename equals its key
    h.push([f"{BENCH}/{x}" for x in ("bench_in.txt", "bench_ref_bpf.tsv", "bench_ref_dec.tsv")], f"{B}/bench/")
    r = h.sh(f"cd {B}/bin && sha256sum bouncer7 bpf certsim && chmod +x bouncer7 bpf certsim m3job.sh m3hostd.sh m3stat.sh "
             f"m3bench.sh m3kill.sh && python3 --version && {h.coqc} --version | tr '\\n' ' '")
    print(r.stdout)
    for k, s in pins.items():
        if f"{s}  {k}" not in r.stdout:
            sys.exit(f"remote {k} sha256 mismatch")
    if h.nosystemd:  # the binaries must actually start there (glibc, CPU features)
        rb = h.sh(f"cd {B}/bin && (./bouncer7 --help 2>&1; ./bpf 2>&1; ./certsim 1 < /dev/null 2>&1) | grep -m2 -e GLIBC "
                  f"-e 'not found' -e 'Illegal'; grep -m1 -ow bmi2 /proc/cpuinfo || echo NO-BMI2", check=False)
        print(rb.stdout.strip())
        if "GLIBC" in rb.stdout or "not found" in rb.stdout or "Illegal" in rb.stdout or "NO-BMI2" in rb.stdout:
            sys.exit(f"[{h.name}] binaries do not run on this host: {rb.stdout.strip()}")
    remote_ver = r.stdout.strip().split("\n")[-1].strip()
    local_ver = subprocess.run([HOST_C_COQC, "--version"], capture_output=True, text=True).stdout.replace("\n", " ").strip()
    # container hosts always build: the same "8.20.1 / OCaml 4.14.2" string does not mean the same stdlib build (seen on
    # Akash ubuntu:24.04 + opam: host_c's .vo -> "inconsistent assumptions over library Coq.Init.Prelude"); it takes ~20 s
    same = remote_ver == local_ver and not h.nosystemd
    files = [f"{LIBDIR}/{m}.v" for m in LIBSRC] + [f"{LIBDIR}/{x}" for x in ("Makefile", "deps.mk", "_CoqProject")]
    stamp = hashlib.md5(("".join(open(f).read() for f in files) + remote_ver + ("+built-here" if h.nosystemd else "")).encode()).hexdigest()
    have = h.sh(f"cat {B}/lib/.stamp 2>/dev/null", check=False).stdout.strip()
    if have == stamp and not a.rebuild:
        print(f"[{h.name}] lib up to date (stamp {stamp[:12]})")
    else:
        h.sh(f"rm -rf {B}/lib && mkdir -p {B}/lib")
        if same:  # same Coq + OCaml build: the host_c .vo files are valid there
            print(f"[{h.name}] coqc identical to host_c ({remote_ver}) -> copy .vo")
            vo = [f"{LIBDIR}/{m}.{e}" for m in LIBSRC for e in ("vo", "vos", "vok", "glob")]
            h.push(files + [x for x in vo if os.path.exists(x)], f"{B}/lib/")
        else:
            print(f"[{h.name}] {'container host' if h.nosystemd else 'coqc differs'} (remote: {remote_ver} / host_c: {local_ver}) -> build there")
            h.push(files, f"{B}/lib/")
            scope = "" if h.nosystemd else "systemd-run --user --scope -q -p MemoryMax=4G -p MemorySwapMax=0 "
            h.sh(f"cd {B}/lib && {scope}nice -n 19 make -j2 COQC={h.coqc} > build.log 2>&1 || (tail -20 build.log; exit 1)",
                 timeout=3600)
        h.sh(f"echo {stamp} > {B}/lib/.stamp")
    # Print Assumptions of the production theorem on the host itself
    chk = ("From BusyCoq Require Import BouncersT72I.\\nPrint Assumptions verify_bouncer_t72i_correct.\\n"
           "Check verify_bouncer_t72i_correct.\\n")
    r = h.sh(f"cd {B}/lib && printf '{chk}' > pa_check.v && {h.coqc} -Q . BusyCoq pa_check.v 2>&1; rm -f pa_check.*")
    print(r.stdout.strip())
    if "Closed under the global context" not in r.stdout or "Axioms" in r.stdout:
        sys.exit(f"[{h.name}] Print Assumptions is not Closed")
    h.sh(f"echo {h.coqc} > {B}/coqc.path && echo {h.slots['s3']} > {B}/slots.s3 && echo {h.slots['s4']} > {B}/slots.s4 "
         f"&& echo {h.mem['s3']} > {B}/jobmem.s3 && echo {h.mem['s4']} > {B}/jobmem.s4 && "
         + (f"date > {B}/NOSYSTEMD" if h.nosystemd else f"rm -f {B}/NOSYSTEMD"))
    if R.retired().get(h.name) == "DRAIN":
        R.set_retired(h.name, "ACTIVE"); print(f"[{h.name}] was DRAIN -> ACTIVE again")
    elif R.retired().get(h.name) == "RETIRED":   # jobs of the old life were returned to the pool: drop stale queue entries / markers
        h.sh(f"rm -f {B}/queue/* {B}/done/* {B}/run/*", check=False)
        R.set_retired(h.name, "ACTIVE"); print(f"[{h.name}] was retired -> ACTIVE again (fresh deploy, queue cleared)")
    if a.selftest:
        selftest(h)
    print(f"[{h.name}] deploy OK -> {B}")


def selftest(h):
    """run bpf + patched bouncer7 at S3 on a few machines of the sample on the host; compare with host_c's output"""
    B = h.base
    src = f"{M3}/bouncer/measure/results/S3_all.tsv"
    rows = [l.rstrip("\n").split("\t") for l in open(src) if not l.startswith("tm\t")]
    dec = sorted((r for r in rows if r[3] == "DECIDED"), key=lambda r: int(r[5]))[:3]
    und = [r for r in rows if r[3] == "UNDECIDED"][:2]
    tms = [r[0] for r in dec + und]
    exp = {r[0]: (r[3], r[4], r[5], r[6], r[7], r[8]) for r in dec + und}
    tmp = tempfile.mkdtemp(prefix="m3self", dir=R_GLOBAL.st)
    open(f"{tmp}/in.txt", "w").write("\n".join(tms) + "\n")
    h.sh(f"mkdir -p {B}/selftest"); h.push([f"{tmp}/in.txt"], f"{B}/selftest/")
    lim = "--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
    h.sh(f"cd {B}/selftest && nice -n 19 ../bin/bpf --first --threads 1 {lim} in.txt bpf.tsv 2>/dev/null && "
         f"nice -n 19 ../bin/bouncer7 --threads 1 {lim} in.txt b7.tsv 2>/dev/null", timeout=1800)
    h.pull(f"{B}/selftest/", f"{tmp}/")
    got = {r[0]: r for r in (l.rstrip("\n").split("\t") for l in open(f"{tmp}/b7.tsv")) if r[0] in exp}
    bp = {r[0]: r for r in (l.rstrip("\n").split("\t") for l in open(f"{tmp}/bpf.tsv")) if r[0] in exp}
    bad = 0
    for tm in tms:
        g = got[tm]
        if tuple([g[1]] + g[2:7]) != exp[tm]:
            print("SELFTEST MISMATCH", tm, g[1:7], exp[tm]); bad += 1
        if exp[tm][0] == "DECIDED" and int(bp[tm][4]) == 0:
            print("SELFTEST bpf dropped a decided machine", tm); bad += 1
    h.sh(f"rm -rf {B}/selftest"); shutil.rmtree(tmp)
    if bad:
        sys.exit(f"[{h.name}] selftest FAILED")
    print(f"[{h.name}] selftest OK ({len(tms)} machines, bouncer7 + bpf agree with host_c's S3 results)")


# ---------------------------------------------------------------- feed
def parse_stat(text):
    st = {"alive": -1, "stop": 0, "D": set(), "F": {}, "R": {}, "Q": set(), "load": "?", "mem": "?", "disk": "?"}
    for l in text.splitlines():
        p = l.split(" ", 2)
        if p[0] == "HOST":
            q = l.split()
            st.update(alive=int(q[2]), load=q[3], mem=q[4], stop=int(q[5]), disk=q[6] if len(q) > 6 else "?")
        elif p[0] == "D":
            st["D"].add(p[1])
        elif p[0] == "F":
            st["F"][p[1]] = p[2] if len(p) > 2 else ""
        elif p[0] == "R":
            st["R"][p[1]] = p[2] if len(p) > 2 else ""
        elif p[0] == "Q":
            st["Q"].add(p[1])
    return st


def job_input(R, sh, mode):
    return f"{R.shd}/{sh}.txt" if mode == "s3" else f"{R.res}/{sh}/s3/s4in.txt"


def collect(R, h, job):
    sh, mode = job.split(".")
    dst = f"{R.res}/{sh}/{mode}"
    os.makedirs(dst, exist_ok=True)
    h.pull(f"{h.base}/work/{sh}/{mode}/out/", dst + "/")
    r = subprocess.run(["sha256sum", "-c", "--quiet", "out.sha256"], cwd=dst, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"collect {job}: sha256 mismatch {r.stdout[-300:]}")
    md5 = hashlib.md5(open(job_input(R, sh, mode), "rb").read()).hexdigest()
    if open(f"{dst}/input.md5").read().strip() != md5:
        raise RuntimeError(f"collect {job}: input md5 differs from host_c's copy")
    summ = [l.rstrip("\n").split("\t") for l in open(f"{dst}/summary.tsv")]
    s = dict(zip(summ[0], summ[1]))
    with open(f"{R.res}/{sh}/{mode}.ok", "w") as f:
        f.write(f"{now()}\t{h.name}\t" + "\t".join(f"{k}={v}" for k, v in s.items()) + "\n")
    return s


def feed_jobs(R, a):
    mode = a.mode
    shards = sorted(R.shards())
    if a.shards:
        keep = set(a.shards.split(","))
        shards = [s for s in shards if s in keep]
    if mode == "s4":
        shards = [s for s in shards if R.ok(s, "s3")]
    if a.limit:
        shards = shards[:a.limit]
    return [f"{s}.{mode}" for s in shards]


def cmd_feed(a, R):
    lockf = open(f"{R.st}/feed.lock", "w")
    try:
        fcntl.flock(lockf, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        sys.exit("feeder already running (state/feed.lock)")
    lockf.write(f"{os.getpid()} {a.mode}\n"); lockf.flush()
    if os.path.exists(f"{R.st}/FEED.STOP"):
        os.remove(f"{R.st}/FEED.STOP")
    hosts = [R.hosts[x] for x in (a.hosts.split(",") if a.hosts else R.hosts)]
    ret = R.retired()
    hosts = [h for h in hosts if ret.get(h.name) != "RETIRED"]     # retired hosts (m3.py retire) are not used again
    jobs = feed_jobs(R, a)
    with open(f"{R.st}/feed.conf", "w") as f:
        json.dump({"mode": a.mode, "hosts": [h.name for h in hosts], "jobs": jobs, "started": now()}, f)
    if os.path.exists(f"{R.st}/{a.mode}.ALL_DONE"):
        os.remove(f"{R.st}/{a.mode}.ALL_DONE")
    R.log(f"feed start mode={a.mode} jobs={len(jobs)} hosts={[h.name for h in hosts]}")
    orphan = {}; fl = R.failed(); hn_set = {h.name for h in hosts}; jset = set(jobs)
    for job, hn in R.assign().items():   # unfinished jobs held by a host this feeder does not poll: never resent
        if hn not in hn_set and job in jset and not R.ok(*job.split(".")) and job not in fl:
            orphan[hn] = orphan.get(hn, 0) + 1
    if orphan:
        R.log(f"WARNING unfinished jobs assigned to hosts not polled by this feeder: {orphan} "
              f"(they wait for that host; use 'm3.py retire HOST --gone' to return them to the pool)")
    for h in hosts:  # push the current slots/jobmem and clear a STOP left by a previous run
        if ret.get(h.name) == "DRAIN":
            continue
        h.sh(f"echo {h.slots['s3']} > {h.base}/slots.s3; echo {h.slots['s4']} > {h.base}/slots.s4; "
             f"echo {h.mem['s3']} > {h.base}/jobmem.s3; echo {h.mem['s4']} > {h.base}/jobmem.s4; rm -f {h.base}/STOP")
    missing = {}
    while True:
        if os.path.exists(f"{R.st}/FEED.STOP"):
            R.log("FEED.STOP -> exit (hosts keep running their queued jobs unless BASE/STOP)"); return
        snap = {"time": time.time(), "hosts": {}}
        ret = R.retired()
        for h in hosts:
            if ret.get(h.name) == "RETIRED":
                continue
            lk = R.hostlock(h.name, block=False)   # held by 'm3.py retire' while it works on this host
            if lk is None:
                R.log(f"[{h.name}] busy (retire in progress) -> skip this round"); continue
            try:
                feed_host(R, a, h, jobs, missing, snap, ret.get(h.name) == "DRAIN")
            finally:
                lk.close()
        failed = R.failed()
        with open(f"{R.st}/hosts.json.tmp", "w") as f:
            json.dump(snap, f)
        os.replace(f"{R.st}/hosts.json.tmp", f"{R.st}/hosts.json")
        done = [j for j in jobs if R.ok(*j.split("."))]
        if len(done) == len(jobs):
            R.log(f"all {len(jobs)} {a.mode} jobs collected")
            with open(f"{R.st}/{a.mode}.ALL_DONE", "w") as f:
                f.write(f"{now()} {len(jobs)} jobs\n")
            for h in hosts:
                h.sh(f"touch {h.base}/STOP", check=False)
            try:
                with open(f"{R.st}/gates_{a.mode}.txt", "w") as f:
                    f.write(gates_text(R, a.mode))
            except Exception as e:
                R.log(f"gates failed: {e}")
            return
        if failed and len(done) + len([j for j in jobs if j in failed]) == len(jobs):
            R.log(f"nothing left but {len(failed)} FAILED jobs -> exit (see status)"); return
        time.sleep(a.interval)


def feed_host(R, a, h, jobs, missing, snap, drain=False):
    """one poll round of one host (the former body of the feeder loop; changed 2026-12-04 only in: hostd start command
    via h.detach(), and drain = keep polling/collecting but send nothing)"""
    assign = R.assign(); failed = R.failed()
    try:
        st = parse_stat(h.sh(f"{h.base}/bin/m3stat.sh {h.base}", timeout=120).stdout)
    except Exception as e:
        R.log(f"[{h.name}] poll failed: {str(e)[:200]}")
        snap["hosts"][h.name] = {"error": str(e)[:200]}
        return
    # collect finished jobs
    cleanup = []
    for job in sorted(st["D"]):
        sh, mode = job.split(".")
        if not R.ok(sh, mode):
            try:
                s = collect(R, h, job)
                R.log(f"[{h.name}] collected {job}: decided {s['decided']} coq_ok {s['coq_ok']} "
                      f"coq_failed {s['coq_failed']} check_errors {s['check_errors']}")
            except Exception as e:
                R.log(f"[{h.name}] collect {job} failed: {str(e)[:300]}"); continue
        inp = f"{sh}.txt" if mode == "s3" else f"{sh}.s4.txt"
        cleanup.append(f"rm -rf {h.base}/work/{sh}/{mode} {h.base}/done/{job}.DONE {h.base}/in/{inp} "
                       f"{h.base}/run/{job}.try; rmdir {h.base}/work/{sh} 2>/dev/null")
    if cleanup and not a.keep_remote:
        h.sh("; ".join(cleanup) + "; true", timeout=600)
    for job, why in st["F"].items():
        if R.ok(*job.split(".")):  # stale marker of a job that was collected already
            h.sh(f"rm -f {h.base}/done/{job}.FAILED", check=False); continue
        if job not in failed:
            sh, mode = job.split(".")
            fd = f"{R.d}/failed/{job}"; os.makedirs(fd, exist_ok=True)
            for src in (f"{h.base}/work/{sh}/{mode}/job.log", f"{h.base}/logs/{job}.log"):
                try: h.pull(src, fd + "/")
                except Exception: pass
            with open(f"{R.st}/failed.tsv", "a") as f:
                f.write(f"{job}\t{h.name}\t{now()}\t{why}\n")
            R.log(f"[{h.name}] FAILED {job}: {why}")
    failed = R.failed()
    # (re)start hostd
    if (st["alive"] < 0 or st["alive"] > 300) and not (drain and not st["R"] and not st["Q"]):
        R.log(f"[{h.name}] hostd not alive (age {st['alive']}) -> start")
        h.sh(f"{h.detach()} {h.base}/bin/m3hostd.sh {h.base} >> {h.base}/hostd.out 2>&1 < /dev/null &", timeout=60)
    # jobs assigned to this host that it no longer knows (lost queue entry) -> resend after 3 polls
    known = st["D"] | set(st["F"]) | set(st["R"]) | st["Q"]
    for job, hn in assign.items():
        if hn == h.name and job in jobs and not R.ok(*job.split(".")) and job not in failed and job not in known:
            missing[job] = missing.get(job, 0) + 1
            if missing[job] >= 3:
                R.log(f"[{h.name}] {job} unknown to host for 3 polls -> resend"); R.set_assign(job, None)
                missing.pop(job)
        else:
            missing.pop(job, None)
    assign = R.assign()
    # top up the queue: outstanding <= slots + 20% (+1)
    outstanding = len(st["Q"]) + len([j for j in st["R"] if j.endswith("." + a.mode)])
    want = h.slots[a.mode] + max(1, h.slots[a.mode] // 5) - outstanding
    if want > 0 and not st["stop"] and not drain:
        todo = [j for j in jobs if j not in assign and j not in failed and not R.ok(*j.split("."))][:want]
        if todo:
            send(R, h, todo)
            for j in todo:
                R.set_assign(j, h.name)
            R.log(f"[{h.name}] sent {len(todo)}: {todo[0]}..{todo[-1]}")
    snap["hosts"][h.name] = {"alive": st["alive"], "load": st["load"], "mem": st["mem"], "disk": st["disk"],
                             "running": sorted(st["R"].items()), "queued": sorted(st["Q"]),
                             "failed": sorted(st["F"])}


def send(R, h, todo):
    tmp = tempfile.mkdtemp(prefix="send", dir=R.st)
    for j in todo:
        sh, mode = j.split(".")
        dst = f"{tmp}/{sh}.txt" if mode == "s3" else f"{tmp}/{sh}.s4.txt"
        shutil.copy(job_input(R, sh, mode), dst)
    h.push([f"{tmp}/"], f"{h.base}/in/")
    h.sh(f"cd {h.base}/queue && touch " + " ".join(todo))
    shutil.rmtree(tmp)


# ---------------------------------------------------------------- status / gates / final
def summaries(R, mode):
    out = []
    for p in sorted(glob.glob(f"{R.res}/s*/{mode}/summary.tsv")):
        if not os.path.exists(p.replace(f"/{mode}/summary.tsv", f"/{mode}.ok")):
            continue
        l = [x.rstrip("\n").split("\t") for x in open(p)]
        out.append({k: (float(v) if re.fullmatch(r"-?[0-9.]+", v) else v) for k, v in zip(l[0], l[1])})
    return out


def feeder_alive(R):
    try:
        f = open(f"{R.st}/feed.lock", "r+")
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.flock(f, fcntl.LOCK_UN)
        return False
    except FileNotFoundError:
        return False
    except OSError:
        return True


def cmd_status(a, R):
    conf = json.load(open(f"{R.st}/feed.conf")) if os.path.exists(f"{R.st}/feed.conf") else None
    mode = a.mode or (conf or {}).get("mode", "s3")
    if not conf or conf["mode"] != mode:
        jobs = [f"{s}.{mode}" for s in sorted(R.shards())]
    else:
        jobs = conf["jobs"]
    shards = R.shards()
    oks = {j: os.path.getmtime(f"{R.res}/{j.split('.')[0]}/{mode}.ok") for j in jobs if R.ok(*j.split("."))}
    failed = {j: v for j, v in R.failed().items() if j in jobs and j not in oks}
    S = summaries(R, mode)
    nin = sum(s["n"] for s in S); nd = sum(s["decided"] for s in S); cok = sum(s["coq_ok"] for s in S)
    cf = sum(s["coq_failed"] for s in S); ce = sum(1 for s in S if s["check_errors"] != 0)
    snap = json.load(open(f"{R.st}/hosts.json")) if os.path.exists(f"{R.st}/hosts.json") else None
    alive = feeder_alive(R)
    lines = []
    lines.append(f"M3 {mode} run {R.d}")
    lines.append(f"jobs collected {len(oks)}/{len(jobs)} ({100*len(oks)/max(1,len(jobs)):.1f}%), machines {int(nin):,}; "
                 f"bouncer7 DECIDED {int(nd):,}, Coq OK {int(cok):,}, Coq FAILED {int(cf)}, shards with check errors {ce}; "
                 f"failed jobs {len(failed)}")
    eta = None
    if oks and conf:
        t0 = time.mktime(time.strptime(conf["started"], "%Y-%m-%d %H:%M:%S"))
        tn = time.time(); w0 = max(t0, tn - 3 * 3600)          # rate over the last 3 h (or since the feeder started)
        k = sum(1 for x in oks.values() if x >= w0)
        rate = k / max(tn - w0, 60)
        left = len(jobs) - len(oks)
        if left and rate > 0:
            eta = tn + left / rate
            lines.append(f"rate {rate*3600:.1f} jobs/h ({k} jobs since {time.strftime('%m-%d %H:%M', time.localtime(w0))}) "
                         f"-> ETA {time.strftime('%F %H:%M', time.localtime(eta))} ({left/rate/3600:.1f} h left)")
    if snap:
        age = time.time() - snap["time"]
        lines.append(f"last poll {age:.0f} s ago; feeder {'alive' if alive else 'NOT running'}")
        for hn, hs in snap["hosts"].items():
            if "error" in hs:
                lines.append(f"  {hn}: poll error {hs['error'][:100]}"); continue
            lines.append(f"  {hn}: running {len(hs['running'])}, queued {len(hs['queued'])}, failed {len(hs['failed'])}, "
                         f"hostd age {hs['alive']} s, load {hs['load']}, MemAvail {hs['mem']} GB, disk {hs['disk']} GB")
            if not a.brief and hs["running"]:
                lines.append("    " + " ".join(f"{j}:{s.replace('.done','')}" for j, s in hs["running"][:40]))
    for j, v in sorted(failed.items()):
        lines.append(f"  FAILED {j} on {v[0]} at {v[1]}: {v[2][:150] if len(v) > 2 else ''}")
    # verdict
    if os.path.exists(f"{R.st}/{mode}.ALL_DONE") and len(oks) == len(jobs):
        verdict = f"DONE {mode} {len(oks)}/{len(jobs)} jobs, Coq OK {int(cok):,}, Coq FAILED {int(cf)}"
        code = 10
    elif failed or ce:
        verdict = f"FAILED {mode}: {len(failed)} failed jobs, {ce} shards with check errors ({len(oks)}/{len(jobs)} collected)"
        code = 20
    elif not conf:
        verdict = "IDLE (not started)"; code = 30
    elif not alive:
        if os.path.exists(f"{R.st}/FEED.STOP"):
            verdict = f"STOPPED {mode} by FEED.STOP ({len(oks)}/{len(jobs)})"; code = 30
        else:
            verdict = f"FAILED {mode}: feeder is not running ({len(oks)}/{len(jobs)} collected)"; code = 20
    elif snap and time.time() - snap["time"] > 900:
        verdict = f"FAILED {mode}: no host poll for {time.time()-snap['time']:.0f} s"; code = 20
    else:
        verdict = (f"RUNNING {mode} {len(oks)}/{len(jobs)} jobs, Coq OK {int(cok):,}"
                   + (f", ETA {time.strftime('%m-%d %H:%M', time.localtime(eta))}" if eta else ""))
        code = 0
    if not a.brief:
        print("\n".join(lines))
    print(f"STATUS: {verdict}")
    sys.exit(code if a.exit_code else 0)


def wilson(k, n, z=1.96):
    if n == 0:
        return 0, 0, 0
    p = k / n; d = 1 + z * z / n; c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return p, max(0, c - h), min(1, c + h)


def gates_text(R, mode):
    S = summaries(R, mode)
    if not S:
        return "no collected summaries\n"
    o = []; T = lambda k: sum(s[k] for s in S)
    n, nd = T("n"), T("decided")
    cok, cf, ce, xe = T("coq_ok"), T("coq_failed"), sum(1 for s in S if s["check_errors"] != 0), 0
    core = T("bpf_core_s") + T("dec_core_s"); coq = T("coq_wall_s"); rss = max(s["coq_peak_rss_kb"] for s in S) / 1048576
    xn, xok = T("xc_n"), T("xc_ok"); sn, sd = T("spot_n"), T("spot_decided")
    p, lo, hi = wilson(nd, n)
    pas = lambda b: "PASS" if b else "FAIL"
    o.append(f"# gates {mode}: {len(S)} jobs, {int(n):,} machines ({now()})")
    if mode == "s3":
        o.append(f"G1 S3 rate {100*p:.3f}% [{100*lo:.3f}, {100*hi:.3f}] vs sample [2.65, 3.12]: "
                 f"{pas(lo <= 3.12e-2 and hi >= 2.65e-2)}" + (" (point < 2%: investigate)" if p < 0.02 else ""))
        o.append(f"G2 decider (bpf+patched bouncer7) {core/n:.3f} core-s/machine (limit 0.45) -> full list "
                 f"{core/n*FULL/3600:,.0f} core-h: {pas(core/n <= 0.45)}   [bpf {T('bpf_core_s')/n:.3f}, bouncer7 "
                 f"{T('dec_core_s')/n:.3f}; bpf pass {100*T('bpf_pass')/n:.1f}%]")
        o.append(f"G3 Coq: OK {int(cok):,}/{int(nd):,}, FAILED {int(cf)}, shards with check errors (incl. C5 input-line, "
                 f"Closed, regenerated text) {ce}, peak RSS {rss:.2f} GB (<= 1), {coq/max(cok,1):.2f} core-s/decided (<= 5) "
                 f"-> full {coq/n*FULL/3600:,.0f} core-h: {pas(cf == 0 and ce == 0 and cok == nd and rss <= 1 and coq/max(cok,1) <= 5)}")
        o.append(f"G4 certsim {int(xok)}/{int(xn)} pass; prefilter spot check {int(sd)} DECIDED of {int(sn)} bpf-dropped: "
                 f"{pas(xok == xn and sd == 0)}")
        s4 = T("s4in")
        o.append(f"S4 inputs: filter (S3 UNDECIDED, records>=5000, candidates<=200) {int(s4):,} = {100*s4/n:.2f}% "
                 f"-> full {s4/n*FULL:,.0f} machines (DECISION: 20.25%, 2.44M)")
        o.append(f"  S4 cost model (unmeasured until an s4 pilot): bpf S4 ~0.33 s/machine + bouncer7 S4 on survivors "
                 f"(unpatched 6-7 s) + Coq ~33 s/decided; RAM ~2.5 GB/job -> jobs per host = MemAvail/2.5")
    else:
        S3 = {s["shard"]: s for s in summaries(R, "s3")}
        base = sum(S3[s["shard"]]["n"] for s in S if s["shard"] in S3)
        p4 = nd / max(base, 1)
        cost = core + coq
        o.append(f"S4 pilot: {len(S)} shards, {int(n):,} S4-filter machines of {int(base):,} shard machines; "
                 f"bpf S4 pass {100*T('bpf_pass')/max(n,1):.1f}%")
        o.append(f"G5 S4 extra decided {int(nd)} = {100*p4:.3f}% of shard machines (>= 0.5%) and "
                 f"{cost/max(cok,1):.0f} core-s/decision (<= 250): {pas(p4 >= 0.005 and cost/max(cok,1) <= 250)}")
        o.append(f"   decider {core/max(n,1):.2f} core-s/S4 machine, Coq {coq/max(cok,1):.1f} core-s/decided; "
                 f"full-list extrapolation: decided {p4*FULL:,.0f}, decider {core/max(base,1)*FULL/3600:,.0f} core-h, "
                 f"Coq {coq/max(base,1)*FULL/3600:,.0f} core-h")
        o.append(f"G6 Coq S4: OK {int(cok)}/{int(nd)}, FAILED {int(cf)}, check errors {ce}, peak RSS {rss:.2f} GB (<= 2), "
                 f"mean {coq/max(cok,1):.1f} s/decided (<= 60): {pas(cf == 0 and ce == 0 and rss <= 2 and coq/max(cok,1) <= 60)}")
        o.append(f"   certsim {int(xok)}/{int(xn)}; spot {int(sd)} DECIDED of {int(sn)}")
    return "\n".join(o) + "\n"


def cmd_gates(a, R):
    t = gates_text(R, a.mode)
    print(t, end="")
    open(f"{R.st}/gates_{a.mode}.txt", "w").write(t)


def cmd_final(a, R):
    """host_c-side re-check (independent of the remote run): bbatch check --input against host_c's own shard files"""
    mode = a.mode
    BB = SRC["bbatch.py"]
    allok = {}; nfail = 0; nerr = 0; seen = {}
    for sh in sorted(R.shards()):
        d = f"{R.res}/{sh}/{mode}"
        if not R.ok(sh, mode):
            if mode == "s3" or (os.path.exists(f"{R.res}/{sh}/s3/s4in.txt") and a.require_all):
                print(f"MISSING {sh}.{mode}"); nerr += 1
            continue
        tmp = tempfile.mkdtemp(prefix=f"fin{sh}", dir=R.st)
        try:
            os.makedirs(f"{tmp}/c/r")
            subprocess.run(["tar", "xzf", f"{d}/coq_v.tar.gz", "-C", f"{tmp}/c"], check=True)
            subprocess.run(["tar", "xzf", f"{d}/coq_logs.tar.gz", "-C", f"{tmp}/c/r"], check=True)
            for x in ("files.tsv", "lemmas.tsv"):
                shutil.copy(f"{d}/{x}", f"{tmp}/c/r/{x}")
            shutil.copy(f"{d}/dec.certs", f"{tmp}/dec.certs")
            r = subprocess.run(["python3", BB, "check", f"{tmp}/c/v", f"{tmp}/c/r", f"{tmp}/dec.certs",
                                "--input", f"{R.shd}/{sh}.txt", "--decided", f"{tmp}/decided.txt"],
                               capture_output=True, text=True)
            last = ([x for x in r.stdout.split("\n") if x.startswith("files OK")] or [r.stdout.strip()[-300:]])[-1]
            m = re.search(r"FAILED (\d+); missing (\d+); errors (\d+)", last)
            if r.returncode != 0 or not m or int(m.group(2)) or int(m.group(3)):
                print(f"BAD {sh}.{mode}: {last}"); nerr += 1
            nfail += int(m.group(1)) if m else 0
            dec = [l.strip() for l in open(f"{tmp}/decided.txt")]
            remote = [l.strip() for l in open(f"{d}/decided.txt")]
            if dec != remote:
                print(f"BAD {sh}.{mode}: decided.txt differs from the remote one"); nerr += 1
            for tm in dec:
                if tm in seen:
                    print(f"BAD duplicate {tm} in {sh} and {seen[tm]}"); nerr += 1
                seen[tm] = sh
            allok[sh] = dec
        finally:
            shutil.rmtree(tmp)
    out = f"{R.res}/decided_{mode}.txt"
    with open(out, "w") as f:
        for tm in sorted(seen):
            f.write(tm + "\n")
    txt = (f"final {mode} {now()}: shards {len(allok)}, Coq-proven machines {len(seen):,}, FAILED lemmas {nfail}, "
           f"errors {nerr} -> {out}\n")
    open(f"{R.res}/final_{mode}.txt", "w").write(txt)
    print(txt, end="")
    sys.exit(1 if nerr else 0)


def cmd_stop(a, R):
    open(f"{R.st}/FEED.STOP", "w").write(now() + "\n")
    ret = R.retired()
    for h in R.hosts.values():
        if ret.get(h.name) == "RETIRED":
            continue
        cmd = f"touch {h.base}/STOP"
        if a.hard and h.nosystemd:
            cmd += f"; {h.base}/bin/m3kill.sh {h.base}; true"
        elif a.hard:
            cmd += "; systemctl --user stop 'm3j-*' 2>/dev/null; true"
        try:
            h.sh(cmd, timeout=60); print(f"[{h.name}] {'hard ' if a.hard else ''}stop sent")
        except Exception as e:
            print(f"[{h.name}] {e}")


def cmd_retry(a, R):
    sh, mode = a.job.split(".")
    with open(f"{R.st}/failed.tsv", "a") as f:
        f.write(f"{a.job}\tCLEARED\t{now()}\n")
    ret = R.retired()
    for h in R.hosts.values():
        if ret.get(h.name) == "RETIRED":
            continue
        try:
            h.sh(f"rm -f {h.base}/done/{a.job}.FAILED {h.base}/run/{a.job}.try", timeout=60)
        except Exception:
            pass
    R.set_assign(a.job, None)
    print(f"{a.job} cleared; the feeder will send it again (work dir on the old host resumes from .done markers)")


def cmd_retire(a, R):
    """take HOST out of the run without losing work (see the module doc). Safe to run while the feeder runs: it holds
    state/host_HOST.lock, which the feeder (2026-12-04 version) also takes for each poll of that host."""
    name = a.host
    h = R.hosts.get(name)
    if h is None and not a.gone:
        sys.exit(f"{name} is not in hosts.conf (use --gone to return its jobs to the pool without contacting it)")
    lk = R.hostlock(name, block=True)
    log = lambda m: R.log(f"[{name}] retire: {m}")
    def mine():  # jobs whose latest assignment is this host and that are neither collected nor FAILED
        f = R.failed()
        return sorted(j for j, hn in R.assign().items() if hn == name and not R.ok(*j.split(".")) and j not in f)
    gone = a.gone
    if not gone:
        try:
            h.sh("true", timeout=60)
        except Exception as e:
            log(f"host unreachable ({' '.join(str(e).split())[:160]}) -> treat as gone"); gone = True
    if gone:
        back = mine()
        for j in back:
            R.set_assign(j, None)
        R.set_retired(name, "RETIRED")
        log(f"GONE: returned {len(back)} unfinished jobs to the pool: {' '.join(back)}")
        print(f"RETIRE {name}: GONE, {len(back)} jobs returned to the pool, nothing collected")
        lk.close(); return
    B = h.base
    # 1. STOP, then wait until hostd has passed its STOP check (a new hostd.alive stamp) or is not running
    h.sh(f"touch {B}/STOP; t=$(date +%s); for i in $(seq 90); do "
         f"[ \"$(cat {B}/hostd.alive 2>/dev/null || echo 0)\" -gt $t ] && break; "
         f"flock -n {B}/hostd.lock true 2>/dev/null && break; sleep 2; done", timeout=300)
    st = parse_stat(h.sh(f"{B}/bin/m3stat.sh {B}", timeout=120).stdout)
    if a.drain:
        # return the not-yet-started jobs; running ones finish and are collected by the feeder (DRAIN state)
        back = sorted(j for j in st["Q"] if j in mine())
        if back:
            h.sh("; ".join(f"rm -f {B}/queue/{j}" for j in back) + "; true", timeout=120)
            st2 = parse_stat(h.sh(f"{B}/bin/m3stat.sh {B}", timeout=120).stdout)
            started = [j for j in back if j in st2["R"]]
            if started:   # hostd launched it just before STOP took effect: keep it on this host
                log(f"started meanwhile, kept: {started}"); back = [j for j in back if j not in started]
            for j in back:
                R.set_assign(j, None)
        R.set_retired(name, "DRAIN")
        log(f"DRAIN: no new jobs; returned {len(back)} queued jobs; running {sorted(st['R'])} finish here")
        print(f"RETIRE {name}: DRAIN, returned {len(back)} queued jobs, {len(st['R'])} running jobs left "
              f"(the feeder collects them; then run 'm3.py retire {name}')")
        lk.close(); return
    # 2. kill running jobs (they cannot finish before the instance is destroyed; another host redoes them)
    if st["R"]:
        log(f"killing running jobs {sorted(st['R'])}")
        h.sh(f"if [ -x {B}/bin/m3kill.sh ]; then {B}/bin/m3kill.sh {B}; else systemctl --user stop 'm3j-*'; sleep 5; fi",
             timeout=180, check=False)   # hosts deployed before 2026-12-04 have no m3kill.sh
        st = parse_stat(h.sh(f"{B}/bin/m3stat.sh {B}", timeout=120).stdout)
        if st["R"]:
            log(f"WARNING still running after kill: {sorted(st['R'])}")
    # 3. collect every finished job; record FAILED ones like the feeder does
    ncol = 0; bad = []
    failed = R.failed()
    for job in sorted(st["D"]):
        if R.ok(*job.split(".")):
            continue
        try:
            s = collect(R, h, job); ncol += 1
            log(f"collected {job}: decided {s['decided']} coq_ok {s['coq_ok']} coq_failed {s['coq_failed']} "
                f"check_errors {s['check_errors']}")
        except Exception as e:
            log(f"collect {job} failed: {str(e)[:300]}"); bad.append(job)
    for job, why in st["F"].items():
        if R.ok(*job.split(".")) or job in failed:
            continue
        sh, mode = job.split(".")
        fd = f"{R.d}/failed/{job}"; os.makedirs(fd, exist_ok=True)
        for src in (f"{B}/work/{sh}/{mode}/job.log", f"{B}/logs/{job}.log"):
            try: h.pull(src, fd + "/")
            except Exception: pass
        with open(f"{R.st}/failed.tsv", "a") as f:
            f.write(f"{job}\t{name}\t{now()}\t{why}\n")
        log(f"FAILED {job}: {why}")
    if bad and not a.force:
        log(f"NOT retired: {len(bad)} finished jobs could not be collected ({bad}); fix, or rerun with --force "
            f"(they are then recomputed elsewhere)")
        print(f"RETIRE {name}: INCOMPLETE ({len(bad)} uncollectable), host left in STOP"); lk.close(); sys.exit(1)
    # 4. everything still assigned here goes back to the pool; clear the host queue (hostd is STOPped) so that a host that
    #    is deployed again later does not run stale entries
    h.sh(f"rm -f {B}/queue/*", timeout=60, check=False)
    back = mine()
    for j in back:
        R.set_assign(j, None)
    R.set_retired(name, "RETIRED")
    log(f"RETIRED: collected {ncol}, returned {len(back)} unfinished jobs to the pool: {' '.join(back)}")
    print(f"RETIRE {name}: OK, collected {ncol}, returned {len(back)} jobs to the pool -> safe to destroy")
    lk.close()


def cmd_sshadd(a, R):
    """add/replace 'Host NAME' (root@IP:PORT) in RUNDIR/vast/ssh_config; drop stale known_hosts lines of IP:PORT"""
    vd = f"{R.d}/vast"; os.makedirs(vd, exist_ok=True)
    cfg = f"{vd}/ssh_config"; kh = f"{vd}/known_hosts"
    key = os.path.expanduser(a.key)
    blocks = []
    if os.path.exists(cfg):
        cur = None
        for l in open(cfg):
            if l.startswith("Host "):
                cur = [l]; blocks.append(cur)
            elif cur is not None:
                cur.append(l)
    blocks = [b for b in blocks if b[0].split()[1] not in (a.name, "*")]
    blocks.append([f"Host {a.name}\n", f"  HostName {a.ip}\n", f"  Port {a.port}\n", f"  IdentityFile {key}\n"])
    common = ["Host *\n", "  User root\n", "  IdentitiesOnly yes\n",
              "  StrictHostKeyChecking accept-new\n", f"  UserKnownHostsFile {kh}\n", "  ServerAliveInterval 30\n",
              "  ServerAliveCountMax 6\n", "  ConnectTimeout 20\n", "  LogLevel ERROR\n", "  SendEnv -LANG -LC_*\n",
              "  SetEnv LANG=C.UTF-8\n"]
    with open(cfg + ".tmp", "w") as f:
        f.write("# ssh config for rented M3 hosts (m3.py sshadd; used as ssh -F with '@NAME' in hosts.conf)\n")
        for b in blocks:
            f.write("".join(b))
        f.write("".join(common))
    os.replace(cfg + ".tmp", cfg)
    if os.path.exists(kh):   # Vast reuses ip:port for new instances -> the old host key would block accept-new
        subprocess.run(["ssh-keygen", "-R", f"[{a.ip}]:{a.port}", "-f", kh], capture_output=True)
    print(f"{cfg}: Host {a.name} -> root@{a.ip}:{a.port} (key {key}). Test: ssh -F {cfg} {a.name} nproc")


R_GLOBAL = None


def main():
    global R_GLOBAL
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rundir", default=os.environ.get("M3RUN", HERE))
    sp = ap.add_subparsers(dest="cmd", required=True)
    s = sp.add_parser("shard"); s.add_argument("input"); s.add_argument("--nshard", type=int, default=1000)
    s = sp.add_parser("deploy"); s.add_argument("host"); s.add_argument("--selftest", action="store_true")
    s.add_argument("--rebuild", action="store_true")
    s = sp.add_parser("feed"); s.add_argument("--mode", default="s3", choices=["s3", "s4"]); s.add_argument("--hosts")
    s.add_argument("--limit", type=int); s.add_argument("--shards"); s.add_argument("--interval", type=int, default=60)
    s.add_argument("--keep-remote", action="store_true")
    s = sp.add_parser("status"); s.add_argument("--brief", action="store_true"); s.add_argument("--mode")
    s.add_argument("--exit-code", action="store_true", help="exit 0 RUNNING / 10 DONE / 20 FAILED / 30 IDLE or STOPPED")
    s = sp.add_parser("gates"); s.add_argument("--mode", default="s3")
    s = sp.add_parser("final"); s.add_argument("--mode", default="s3"); s.add_argument("--require-all", action="store_true")
    s = sp.add_parser("stop"); s.add_argument("--hard", action="store_true")
    s = sp.add_parser("retry"); s.add_argument("job")
    s = sp.add_parser("retire"); s.add_argument("host"); s.add_argument("--drain", action="store_true")
    s.add_argument("--gone", action="store_true"); s.add_argument("--force", action="store_true")
    s = sp.add_parser("sshadd"); s.add_argument("name"); s.add_argument("ip"); s.add_argument("port")
    s.add_argument("--key", default="~/.ssh/id_ed25519")
    a = ap.parse_args()
    R = R_GLOBAL = Run(a.rundir)
    {"shard": cmd_shard, "deploy": cmd_deploy, "feed": cmd_feed, "status": cmd_status, "gates": cmd_gates,
     "final": cmd_final, "stop": cmd_stop, "retry": cmd_retry, "retire": cmd_retire, "sshadd": cmd_sshadd}[a.cmd](a, R)


if __name__ == "__main__":
    main()
