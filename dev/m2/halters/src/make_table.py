# make_table.py claims.tsv sim.tsv list_hits.tsv wiki_hits.tsv > halters.tsv
# claims: tm claimed_steps sources ok ; sim: hcanon output ; list_hits: key list mode ; wiki_hits: tm totalhits titles
import sys
HALTER_LISTS = {"halt37807", "gpu_simmed_halters_873703", "gpu_tnf_complete_halt_861325", "halters_06.06.2026",
                "inductive_solved_halting_1599", "gpu_halting_base_for_enumeration", "inductive_ready_for_enum"}
claims = {l.split("\t")[0]: l.rstrip("\n").split("\t") for l in open(sys.argv[1]) if l.strip()}
sim = {l.split("\t")[0]: l.rstrip("\n").split("\t") for l in open(sys.argv[2]) if l.strip()}
hits = {}
for l in open(sys.argv[3]):
    if l.strip():
        k, lst, mode = l.rstrip("\n").split("\t")
        hits.setdefault(k, set()).add(lst + ":" + mode)
wiki = {}
for l in open(sys.argv[4]):
    if l.strip():
        f = l.rstrip("\n").split("\t"); wiki.setdefault(f[0].replace("1RZ", "---"), []).append(f[2] if len(f) > 2 else "?")
print("\t".join(["tm", "steps", "sigma", "sigma_1RZ", "span", "halt_tr", "source", "canon", "usedkey", "claimed_steps",
                 "step_check", "in_halter_lists", "in_holdout_lists", "wiki", "known"]))
rows = []
for tm, c in claims.items():
    s = sim.get(tm, [tm, "MISSING"] + ["-"] * 7)
    canon = s[7] if len(s) > 7 else "-"
    h = hits.get(tm, set()) | hits.get(canon, set())
    hl = sorted(x for x in h if x.split(":")[0] in HALTER_LISTS)
    ol = sorted(x for x in h if x.split(":")[0] not in HALTER_LISTS)
    w = sorted(set(wiki.get(tm, []) + wiki.get(canon, [])))
    chk = "ok" if s[1] == "HALT" and s[2] == c[1] and c[3] == "ok" else "MISMATCH"
    known = "yes" if hl or w else "no"
    rows.append((int(s[2]) if s[2].isdigit() else -1, [tm, s[2], s[3], s[4], s[5], s[6], c[2], canon, s[8] if len(s) > 8 else "-",
                 c[1], chk, ";".join(hl) or "-", ";".join(x.split(":")[0] for x in ol) or "-", "|".join(w) or "-", known]))
for _, r in sorted(rows):
    print("\t".join(r))
