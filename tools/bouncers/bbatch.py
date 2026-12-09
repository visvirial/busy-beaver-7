#!/usr/bin/env python3
"""bbatch.py: batched Coq checking of bouncer certificates (BB(7)).

List literals longer than 1500 pairs are split into Definitions name_0, name_1, ... joined by ++ (a single
34k-pair literal overflows coqc's default 8 MB stack). Checker "pf": coq/framework/BouncersPF.v
(verify_bouncer_pf72i_correct, the chunked n0 prefix); its certificate lines carry the four prefix parameters after
n1 (bouncer7 --certs ... --pf, or tools/bouncers/pfparams.c):  `tm dir n0 n1 m k nl nr [(w, r); ...] [(k, n); ...]`.

Subcommands
  gen   CERTS OUTDIR --n N [--checker t72|vm] [--prefix b]
        certs (bouncer7 --certs: `tm dir n0 n1 [(w, r); ...] [(k, n); ...]`;
               checker pf: `tm dir n0 n1 m k nl nr [...] [...]`, see pfparams.c)
        -> OUTDIR/<prefix>NNNNN.v, N lemmas per file, plus OUTDIR/index.tsv
           (file, lemma, tm, first_line, last_line).
  run   OUTDIR RESDIR [--jobs J] [--mem 3G] [--timeout S] [--coqc C] [--lib L]
        [--keep-vo] [--files f1,f2] [--resume]
        compile every batch file of OUTDIR (index.tsv), J at a time, each in its
        own memory-capped systemd scope.  On failure the batch is split:
          * Coq error with a line number -> that lemma is FAILED, the batch is
            regenerated without it (file <name>_r<k>.v) and recompiled;
          * no line number (timeout, OOM kill, ...) -> bisection into halves
            (<name>_a / <name>_b), down to single lemmas.
        Writes RESDIR/files.tsv (one row per coqc run) and RESDIR/lemmas.tsv
        (tm, status OK/FAILED, final file, Qed seconds).
  check OUTDIR RESDIR CERTS
        independent consistency check of the final OK set: each lemma's text is
        regenerated from CERTS and compared byte-for-byte with the .v file,
        statement is `~halts (TM_from_str "<tm>") c0` for the cert's own tm,
        each tm appears in exactly one compiled file, and every compiled file's
        log has one "Closed under the global context" per lemma and no "Axioms:".
"""
import sys, re, os, argparse, subprocess, time, threading
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
DEF_LIB = os.path.normpath(os.path.join(HERE, "..", "lib"))
DEF_COQC = os.path.expanduser("~/.opam/bb/bin/coqc")

CHECKERS = {
    # name: (Require line, correctness theorem)
    "t72": ("From BusyCoq Require Import Individual72 BouncersVMT72.", "verify_bouncer_t72_correct"),
    "vm":  ("From BusyCoq Require Import Individual72 BouncersVM72.", "verify_bouncer_v_correct"),
    # production (review C1): conclusion is Individual72's halts/c0 (bridge lemma halts_IV in BouncersT72I.v).
    # Individual72 is imported last, so `halts`/`c0` in the statement are Individual72's; the proof only
    # type-checks if that is so (TI.halts and the BouncersVM72 instance's halts are not convertible).
    "t72i": ("From BusyCoq Require Import BouncersT72I.\nFrom BusyCoq Require Import Individual72.",
             "verify_bouncer_t72i_correct"),
    # plan A: chunked n0 prefix (ChunkRun.v / BouncersPF.v), same Individual72 statement as t72i
    "pf": ("From BusyCoq Require Import BouncersPF.\nFrom BusyCoq Require Import Individual72.",
           "verify_bouncer_pf72i_correct"),
}

CERT_RE = re.compile(r"(\S+) ([LR]) (\d+) (\d+) (\[.*?\]) (\[.*\])$")
# pf certificates: tm dir n0 n1 m k nl nr sp sh
CERT_RE_PF = re.compile(r"(\S+) ([LR]) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\[.*?\]) (\[.*\])$")


def pad(tm):
    g = tm.split('_')
    return '_'.join(g + ['------'] * (7 - len(g)))


def ident(tm):
    return "nh_" + pad(tm).replace('-', 'H')


def nlist(s):
    pairs = re.findall(r"\((\d+), (\d+)\)", s)
    return "[" + "; ".join(f"({x}, {y})" for x, y in pairs) + "]"


def read_certs(path, checker="t72i"):
    rx = CERT_RE_PF if checker == "pf" else CERT_RE
    out = []
    for line in open(path):
        m = rx.match(line.strip())
        if m:
            out.append(m.groups())
    return out


CHUNK = 1500  # max list-literal length per Definition (a 34k-element literal overflows the 8 MB stack)


def list_defs(name, s):
    """Definition(s) of `name : list (N * N)`; long literals are split into name_0, name_1, ...
    joined with ++, so the elaboration recursion depth stays bounded."""
    pairs = re.findall(r"\((\d+), (\d+)\)", s)
    if len(pairs) <= CHUNK:
        return f"Definition {name} : list (N * N) := {nlist(s)}%N.\n"
    out, parts = "", []
    for j, i in enumerate(range(0, len(pairs), CHUNK)):
        body = "; ".join(f"({x}, {y})" for x, y in pairs[i:i + CHUNK])
        out += f"Definition {name}_{j} : list (N * N) := [{body}]%N.\n"
        parts.append(f"{name}_{j}")
    return out + f"Definition {name} : list (N * N) := " + " ++ ".join(parts) + ".\n"


def lemma_text(c, checker, pa="each"):
    if checker == "pf":
        tm, d, n0, n1, m, k, nl, nr, sp, sh = c
        nums = f"{m}%N {k}%N {nl}%N {nr}%N {n1}%N"
        cmt = f"(* {pad(tm)} dir={d} n0={n0} n1={n1} m={m} k={k} nl={nl} nr={nr} *)\n"
    else:
        tm, d, n0, n1, sp, sh = c
        nums = f"{n0}%N {n1}%N"
        cmt = f"(* {pad(tm)} dir={d} n0={n0} n1={n1} *)\n"
    nm = ident(tm)
    thm = CHECKERS[checker][1]
    return (cmt
            + list_defs(f"sp_{nm}", sp)
            + list_defs(f"sh_{nm}", sh) +
            f"Lemma {nm} : ~halts (TM_from_str \"{pad(tm)}\") c0.\n"
            f"Proof.\n"
            f"  apply ({thm} _ {d} {nums} sp_{nm} sh_{nm}).\n"
            f"  vm_cast_no_check (eq_refl true).\n"
            f"Time Qed.\n"
            + (f"Print Assumptions {nm}.\n" if pa == "each" else ""))


def footer(certs, pa):
    if pa != "all":
        return ""
    return "Definition ALL := (" + ", ".join(ident(c[0]) for c in certs) + ").\nPrint Assumptions ALL.\n"


def header(checker):
    return (f"(** Batch of bouncer certificates (bouncer7), checked by vm_compute. Generated by bbatch.py. *)\n"
            f"{CHECKERS[checker][0]}\n"
            f"Require Import String NArith List. Import ListNotations. Open Scope string.\n\n")


def write_batch(path, certs, checker, pa="each"):
    """write one batch file; return [(lemma, tm, first_line, last_line)]"""
    txt = header(checker)
    line = txt.count("\n") + 1
    rows = []
    for c in certs:
        lt = lemma_text(c, checker, pa)
        n = lt.count("\n")
        rows.append((ident(c[0]), c[0], line, line + n - 1))
        txt += lt + "\n"
        line += n + 1
    txt += footer(certs, pa)
    with open(path, "w") as f:
        f.write(txt)
    return rows


def cmd_gen(a):
    certs = read_certs(a.certs, a.checker)
    os.makedirs(a.outdir, exist_ok=True)
    seen = set()
    for c in certs:
        if c[0] in seen:
            sys.exit(f"duplicate tm {c[0]}")
        seen.add(c[0])
    with open(os.path.join(a.outdir, "index.tsv"), "w") as idx:
        # certs path relative to OUTDIR (review: index.tsv must not pin absolute paths across hosts)
        idx.write(f"#checker\t{a.checker}\n#pa\t{a.pa}\n#certs\t{os.path.relpath(os.path.abspath(a.certs), os.path.abspath(a.outdir))}\n")
        k = 0
        for i in range(0, len(certs), a.n):
            name = f"{a.prefix}{k:05d}"
            for lem, tm, l0, l1 in write_batch(os.path.join(a.outdir, name + ".v"), certs[i:i + a.n], a.checker, a.pa):
                idx.write(f"{name}\t{lem}\t{tm}\t{l0}\t{l1}\n")
            k += 1
    print(f"{len(certs)} certs -> {k} files (N={a.n}, checker={a.checker}) in {a.outdir}", file=sys.stderr)


def read_index(outdir):
    meta, files = {}, {}
    for line in open(os.path.join(outdir, "index.tsv")):
        p = line.rstrip("\n").split("\t")
        if p[0].startswith("#"):
            meta[p[0][1:]] = p[1]
            continue
        files.setdefault(p[0], []).append((p[1], p[2], int(p[3]), int(p[4])))
    if "certs" in meta:  # relative paths are relative to OUTDIR; absolute (old index files) are kept
        meta["certs"] = os.path.normpath(os.path.join(os.path.abspath(outdir), meta["certs"]))
    return meta, files


class Runner:
    def __init__(self, a, meta):
        self.a = a
        self.checker = meta["checker"]
        self.pa = meta.get("pa", "each")
        self.certs = {c[0]: c for c in read_certs(meta["certs"], self.checker)}
        self.lock = threading.Lock()
        self.ftsv = open(os.path.join(a.resdir, "files.tsv"), "a")
        self.ltsv = open(os.path.join(a.resdir, "lemmas.tsv"), "a")

    def log_file(self, row):
        with self.lock:
            self.ftsv.write("\t".join(map(str, row)) + "\n"); self.ftsv.flush()

    def log_lemma(self, row):
        with self.lock:
            self.ltsv.write("\t".join(map(str, row)) + "\n"); self.ltsv.flush()

    def compile(self, name):
        a = self.a
        d = a.outdir
        log = os.path.join(a.resdir, name + ".log")
        tf = os.path.join(a.resdir, name + ".time")
        scope = ([] if a.noscope else
                 ["systemd-run", "--user", "--scope", "-q", "-p", f"MemoryMax={a.mem}", "-p", "MemorySwapMax=0"])
        cmd = (["/usr/bin/time", "-f", "RSS_KB %M WALL_S %e", "-o", tf] + scope +
               ["timeout", str(a.timeout), a.coqc, "-Q", a.lib, "BusyCoq", "-noglob", name + ".v"])
        t0 = time.time()
        with open(log, "w") as lf:
            rc = subprocess.call(cmd, cwd=d, stdout=lf, stderr=subprocess.STDOUT)
        wall = time.time() - t0
        rss = 0
        try:
            m = re.search(r"RSS_KB (\d+) WALL_S ([\d.]+)", open(tf).read())
            rss, wall = int(m.group(1)), float(m.group(2))
        except Exception:
            pass
        text = open(log, errors="replace").read()
        qeds = [float(x) for x in re.findall(r"Finished transaction in ([0-9.]+) secs", text)]
        closed = text.count("Closed under the global context")
        axioms = text.count("Axioms:")
        if not a.keep_vo:
            for ext in (".vo", ".vok", ".vos", ".glob"):
                try: os.remove(os.path.join(d, name + ext))
                except FileNotFoundError: pass
        return rc, wall, rss, qeds, closed, axioms, text

    def process(self, name, lemmas, depth=0):
        """lemmas: [(lemma, tm, l0, l1)] as written in OUTDIR/name.v"""
        rc, wall, rss, qeds, closed, axioms, text = self.compile(name)
        n = len(lemmas)
        ok = (rc == 0 and closed == (n if self.pa == "each" else 1) and axioms == 0 and len(qeds) == n)
        self.log_file([name, n, rc, "OK" if ok else "FAIL", f"{wall:.2f}", rss, f"{sum(qeds):.3f}", closed, axioms])
        if ok:
            for (lem, tm, _, _), q in zip(lemmas, qeds):
                self.log_lemma([tm, "OK", name, f"{q:.3f}"])
            return
        if rc in (125, 126, 127) or (rc != 0 and "Finished transaction" not in text and "Error" not in text
                                      and rc not in (124, 137, -9)):
            raise RuntimeError(f"infrastructure failure on {name}: rc={rc}: {text[:300]}")
        if n == 1:
            self.log_lemma([lemmas[0][1], "FAILED", name, f"rc={rc}"])
            return
        # locate the failing lemma from the first error position
        bad = None
        ei = text.find("\nError:")
        ms = list(re.finditer(r'File "\./' + re.escape(name) + r'\.v", line (\d+)', text[:ei])) if ei >= 0 else []
        if rc not in (124, 137, -9) and ms:
            ln = int(ms[-1].group(1))
            for i, (lem, tm, l0, l1) in enumerate(lemmas):
                if l0 <= ln <= l1:
                    bad = i
        certs = [self.certs[tm] for (_, tm, _, _) in lemmas]
        if bad is not None:
            self.log_lemma([lemmas[bad][1], "FAILED", name, f"rc={rc};line"])
            rest = certs[:bad] + certs[bad + 1:]
            nn = f"{name}_r{depth}"
            rows = write_batch(os.path.join(self.a.outdir, nn + ".v"), rest, self.checker, self.pa)
            self.process(nn, rows, depth + 1)
        else:  # bisection
            h = n // 2
            for suf, part in (("a", certs[:h]), ("b", certs[h:])):
                nn = f"{name}_{suf}"
                rows = write_batch(os.path.join(self.a.outdir, nn + ".v"), part, self.checker, self.pa)
                self.process(nn, rows, depth + 1)


def _owner(name, tops):
    """top-level file a (possibly derived) batch name belongs to: name itself or name_<suffix>"""
    if name in tops:
        return name
    i = name.find("_", 0)
    while i >= 0:
        if name[:i] in tops:
            return name[:i]
        i = name.find("_", i + 1)
    return None


def purge_rows(resdir, tops):
    """--resume: remove the lemmas.tsv / files.tsv rows written by an interrupted run of the top-level files
    `tops` (rows of the file itself and of its _a/_b/_r<k> children), so the re-run does not duplicate them."""
    if not tops:
        return
    for fn, col in (("lemmas.tsv", 2), ("files.tsv", 0)):
        p = os.path.join(resdir, fn)
        if not os.path.exists(p):
            continue
        keep, drop = [], 0
        for line in open(p):
            f = line.rstrip("\n").split("\t")
            if len(f) > col and _owner(f[col], tops) is not None:
                drop += 1
            else:
                keep.append(line)
        if drop:
            with open(p + ".tmp", "w") as o:
                o.writelines(keep)
            os.replace(p + ".tmp", p)
            print(f"resume: dropped {drop} stale rows of unfinished files from {fn}", file=sys.stderr)


def cmd_run(a):
    a.outdir, a.resdir, a.lib = map(os.path.abspath, (a.outdir, a.resdir, a.lib))
    os.makedirs(a.resdir, exist_ok=True)
    meta, files = read_index(a.outdir)
    if a.files:
        keep = set(a.files.split(","))
        files = {k: v for k, v in files.items() if k in keep}
    if a.resume and os.path.exists(os.path.join(a.resdir, "lemmas.tsv")):
        done = {l.split("\t")[0] for l in open(os.path.join(a.resdir, "lemmas.tsv"))}
        n0 = len(files)
        files = {k: v for k, v in files.items() if not all(tm in done for (_, tm, _, _) in v)}
        print(f"resume: skip {n0 - len(files)} finished files", file=sys.stderr)
        purge_rows(a.resdir, set(files))
    r = Runner(a, meta)
    t0 = time.time()
    with ThreadPoolExecutor(max_workers=a.jobs) as ex:
        futs = [ex.submit(r.process, name, lem) for name, lem in sorted(files.items())]
        for f in futs:
            f.result()
    print(f"done {len(files)} files in {time.time() - t0:.1f} s", file=sys.stderr)


def cmd_check(a):
    meta, _ = read_index(a.outdir)
    checker = meta["checker"]
    pa = meta.get("pa", "each")
    certs = {c[0]: c for c in read_certs(a.certs, checker)}
    okfiles = {}
    for line in open(os.path.join(a.resdir, "files.tsv")):
        p = line.rstrip("\n").split("\t")
        if p[3] == "OK":
            okfiles[p[0]] = int(p[1])
    status = {}
    for line in open(os.path.join(a.resdir, "lemmas.tsv")):
        p = line.rstrip("\n").split("\t")
        status.setdefault(p[0], []).append((p[1], p[2]))
    errs = 0
    seen = {}
    hdr = header(checker)
    for fn, n in okfiles.items():
        if not os.path.exists(os.path.join(a.outdir, fn + ".v")) or not os.path.exists(os.path.join(a.resdir, fn + ".log")):
            print(f"BAD missing .v or .log for OK file {fn}"); errs += 1; continue
        src = open(os.path.join(a.outdir, fn + ".v")).read()
        if not src.startswith(hdr):
            print(f"BAD header {fn}"); errs += 1
        body = src[len(hdr):]
        # split lemmas; regenerate from certs and compare
        tms = re.findall(r'^Lemma (nh_\S+) : ~halts \(TM_from_str "([^"]+)"\) c0\.$', body, re.M)
        if len(tms) != n or body.count("\nLemma ") + body.startswith("Lemma ") != n:
            print(f"BAD lemma count {fn}"); errs += 1
        expect = ""
        cl = []
        for nm, ptm in tms:
            raw = ptm
            while raw.endswith("_------"): raw = raw[:-7]
            c = certs.get(raw) or certs.get(ptm)
            if c is None:
                print(f"BAD unknown tm {ptm} in {fn}"); errs += 1; continue
            if nm != ident(c[0]) or ptm != pad(c[0]):
                print(f"BAD name/tm mismatch {nm} {ptm}"); errs += 1
            if c[0] in seen:
                print(f"BAD duplicate {c[0]} in {fn} and {seen[c[0]]}"); errs += 1
            seen[c[0]] = fn
            expect += lemma_text(c, checker, pa) + "\n"
            cl.append(c)
        expect += footer(cl, pa)
        if body != expect:
            print(f"BAD body differs from regenerated text: {fn}"); errs += 1
        log = open(os.path.join(a.resdir, fn + ".log"), errors="replace").read()
        if log.count("Closed under the global context") != (n if pa == "each" else 1) or "Axioms:" in log:
            print(f"BAD assumptions {fn}"); errs += 1
    ok = set(seen)
    failed = {tm for tm, st in status.items() if all(s != "OK" for s, _ in st)}
    missing = set(certs) - ok - failed
    if a.input:  # review C5: every Coq-proven statement's TM string must be, byte for byte, a line of the shard input
        inp = set(l.rstrip("\n") for l in open(a.input))
        for tm in sorted(ok):
            if pad(tm) != tm or tm not in inp:
                print(f"BAD not an input line: {tm}"); errs += 1
    if a.decided:
        with open(a.decided, "w") as o:
            for tm in sorted(ok):
                o.write(tm + "\n")
    print(f"files OK {len(okfiles)}; lemmas OK {len(ok)}; FAILED {len(failed)}; missing {len(missing)}; errors {errs}")
    for tm in sorted(failed):
        print(f"FAILED\t{tm}")
    for tm in sorted(missing):
        print(f"MISSING\t{tm}")
    sys.exit(1 if errs or missing else 0)


def main():
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="cmd", required=True)
    g = sp.add_parser("gen"); g.add_argument("certs"); g.add_argument("outdir")
    g.add_argument("--n", type=int, default=30); g.add_argument("--checker", default="t72i", choices=CHECKERS)
    g.add_argument("--prefix", default="b")
    g.add_argument("--pa", default="each", choices=["each", "all"], help="Print Assumptions per lemma or once on a tuple ALL")
    r = sp.add_parser("run"); r.add_argument("outdir"); r.add_argument("resdir")
    r.add_argument("--jobs", type=int, default=2); r.add_argument("--mem", default="3G")
    r.add_argument("--timeout", type=int, default=3600); r.add_argument("--coqc", default=DEF_COQC)
    r.add_argument("--lib", default=DEF_LIB); r.add_argument("--keep-vo", action="store_true")
    r.add_argument("--files", default=None)
    r.add_argument("--noscope", action="store_true",
                   help="run coqc directly (the caller's cgroup, e.g. a per-job MemoryMax scope, caps memory; OOM kill -> rc 137 -> bisection)")
    r.add_argument("--resume", action="store_true", help="skip top-level files whose lemmas all have a row in lemmas.tsv")
    c = sp.add_parser("check"); c.add_argument("outdir"); c.add_argument("resdir"); c.add_argument("certs")
    c.add_argument("--input", default=None, help="shard input list: each OK statement's TM must equal one of its lines")
    c.add_argument("--decided", default=None, help="write the Coq-proven TM strings (sorted) to this file")
    a = ap.parse_args()
    {"gen": cmd_gen, "run": cmd_run, "check": cmd_check}[a.cmd](a)


if __name__ == "__main__":
    main()
