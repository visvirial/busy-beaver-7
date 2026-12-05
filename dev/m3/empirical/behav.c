// behav: empirical behaviour classifier for 2-symbol TMs (BB7 residual sample). NOT a decider: heuristics only.
// Usage: behav MAXSTEPS < tms.txt > out.tsv
// For each side (R = right records, L = left records) the sequence of record events (step at which the head first
// visits a new cell, and the state after that step) is analysed on its last events:
//   LIN  : exists P<=PMAX with q_i==q_{i+P} and t_{i+P}-t_i == t_{i+2P}-t_{i+P} on the window   (translated-cycler-like)
//   QUAD : exists P<=PMAX with q_i==q_{i+P} and second difference D2_P t_i constant (>0) on the window (bouncer-like)
//   GEO  : exists P<=16, a in 2..9 with q periodic and (t_{i+2P}-t_{i+P}) - a*(t_{i+P}-t_i) constant on last events
//          (exact counter-like recurrence)
//   NONE : none of the above; STALE: side had no record in the last 50% of the run (side frozen)
// window: last M+2P events, M = max(4P,24) (QUAD/LIN); last 4 relations (GEO).
// Output: tm  steps  span  R:{nrec,kind,P,C,lastrec}  L:{...}  colR colL  secs
// colX: for a QUAD side, the tape (trimmed to visited range) at records n-3P,n-2P,n-P,n of that side is re-simulated and
// collapsed (maximal runs w^k, |w|<=64, k>=4 -> token (w)); 1 if all 4 collapsed skeletons are identical and contain a
// repeated block, 0 otherwise, - if not QUAD.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>

typedef struct { uint8_t w, d, ns; } Tr;
static Tr T[32][2];
static void parse(const char *s) {
    const char *p = s; int st = 0;
    while (*p && *p != '\n' && *p != ' ' && *p != '\t') {
        for (int b = 0; b < 2; b++) {
            if (p[0] == '-' || p[2] == 'Z' || p[2] == 'H' || p[2] == '-') { T[st][b].ns = 255; T[st][b].w = 1; T[st][b].d = 1; }
            else { T[st][b].w = p[0] - '0'; T[st][b].d = (p[1] == 'R'); T[st][b].ns = p[2] - 'A'; }
            p += 3;
        }
        st++; if (*p == '_') p++;
    }
}
#define RING 16384
#define PMAX 512
typedef struct { int64_t t[RING]; uint8_t q[RING]; int64_t n; int64_t last; int64_t ext; uint64_t bursts; uint64_t fullmask; int nb; } Side;
// ext = extreme head position (opposite direction) since the previous record of this side; bursts/fullmask: last 64 bursts
static Side SR, SLf;
static inline void push(Side *s, int64_t t, int q) { s->t[s->n % RING] = t; s->q[s->n % RING] = q; s->n++; s->last = t; }
#define TT(s, i) ((s)->t[(i) % RING])
#define QQ(s, i) ((s)->q[(i) % RING])

typedef struct { const char *kind; int P; int64_t C; } Res;
static Res analyse(Side *s, int64_t steps) {
    Res r = {"NONE", 0, 0};
    int64_t n = s->n; // events 0..n-1
    if (n < 8) { r.kind = "FEW"; return r; }
    if (s->last < steps / 2) { r.kind = "STALE"; return r; }
    for (int P = 1; P <= PMAX; P++) {
        int64_t M = 4 * P > 24 ? 4 * P : 24;
        if (n < M + 2 * P + 1 || M + 2 * P + 1 > RING) break;
        int64_t i0 = n - 1 - 2 * P - M + 1, i1 = n - 1 - 2 * P; // i in [i0,i1]: uses i, i+P, i+2P
        int ok = 1, lin = 1; int64_t C0 = 0;
        for (int64_t i = i0; i <= i1 && ok; i++) {
            if (QQ(s, i) != QQ(s, i + P) || QQ(s, i + P) != QQ(s, i + 2 * P)) { ok = 0; break; }
            int64_t d2 = TT(s, i + 2 * P) - 2 * TT(s, i + P) + TT(s, i);
            if (d2 != 0) lin = 0;
            if (i - i0 >= P) { // compare with same phase one period earlier
                int64_t d2p = TT(s, i + P) - 2 * TT(s, i) + TT(s, i - P);
                if (d2 != d2p) ok = 0;
            }
            if (i == i1) C0 = d2;
        }
        if (ok) { r.kind = lin ? "LIN" : "QUAD"; r.P = P; r.C = C0; return r; }
    }
    for (int P = 1; P <= 16; P++) {
        if (n < 3 * P + 4) break;
        for (int a = 2; a <= 9; a++) {
            int ok = 1; int64_t b0 = 0;
            for (int k = 0; k < 4 && ok; k++) {
                int64_t i = n - 1 - 2 * P - k;
                if (i < 0) { ok = 0; break; }
                if (QQ(s, i) != QQ(s, i + P)) { ok = 0; break; }
                int64_t d1 = TT(s, i + P) - TT(s, i), d2 = TT(s, i + 2 * P) - TT(s, i + P);
                int64_t b = d2 - a * d1;
                if (k == 0) b0 = b; else if (b != b0) ok = 0;
            }
            if (ok) { r.kind = "GEO"; r.P = P; r.C = a; return r; }
        }
    }
    return r;
}

static uint8_t *tape; static int64_t cap, off;
static void grow(int64_t lo, int64_t hi) {
    while (lo + off < 0 || hi + off >= cap) {
        int64_t nc = cap * 2; uint8_t *nt = calloc(nc, 1); int64_t no = off + cap / 2;
        memcpy(nt + cap / 2, tape, cap); free(tape); tape = nt; cap = nc; off = no;
    }
}
// collapse s[0..n) into token string out (returns length); tokens: '0','1', or "(w)"
static int collapse(const uint8_t *s, int64_t n, char *out, int outcap, int *nrep) {
    int64_t p = 0; int o = 0; *nrep = 0;
    while (p < n && o < outcap - 70) {
        int found = 0;
        for (int l = 1; l <= 64 && p + 4 * l <= n; l++) {
            int64_t e = p + l;
            while (e < n && s[e] == s[e - l]) e++;
            if (e - p >= 4 * l) {
                out[o++] = '(';
                for (int j = 0; j < l; j++) out[o++] = '0' + s[p + j];
                out[o++] = ')';
                p += l * ((e - p) / l); (*nrep)++; found = 1; break;
            }
        }
        if (!found) { out[o++] = '0' + s[p]; p++; }
    }
    out[o] = 0; return o;
}
// irreducibility of a tape: literals left after collapsing maximal runs w^k (|w|<=64, k>=4) and number of runs;
// sk gets the first ~150 chars of the skeleton
static void collapse_count(const uint8_t *s, int64_t n, int64_t *lit, int64_t *reps, char *sk, int skcap) {
    int64_t p = 0; int o = 0; *lit = 0; *reps = 0;
    while (p < n) {
        int found = 0;
        for (int l = 1; l <= 64 && p + 4 * l <= n; l++) {
            int64_t e = p + l;
            while (e < n && s[e] == s[e - l]) e++;
            if (e - p >= 4 * l) {
                if (o + l + 2 < skcap) { sk[o++] = '('; for (int j = 0; j < l; j++) sk[o++] = '0' + s[p + j]; sk[o++] = ')'; }
                p += l * ((e - p) / l); (*reps)++; found = 1; break;
            }
        }
        if (!found) { if (o + 1 < skcap) sk[o++] = '0' + s[p]; p++; (*lit)++; }
    }
    sk[o] = 0;
}
// simulate from scratch to collect tapes at the record indices idx[0..3] of side (1=R,0=L)
static int shape_check(int64_t steps, int right, int64_t *idx) {
    off = cap / 2;
    int64_t h = 0, L = 0, R = 0, step = 0, nr = 0; int q = 0, got = 0;
    static char tok[4][1 << 16]; int ok = 1, nrep = 0;
    while (step < steps && got < 4) {
        uint8_t b = tape[h + off]; Tr tr = T[q][b];
        if (tr.ns == 255) break;
        tape[h + off] = tr.w; h += tr.d ? 1 : -1; q = tr.ns; step++;
        int ev = 0;
        if (h < L) { L = h; if (h + off < 1) grow(h - 1, R); if (!right) ev = 1; }
        if (h > R) { R = h; if (h + off >= cap - 1) grow(L, h + 1); if (right) ev = 1; }
        if (ev) {
            if (nr == idx[got]) {
                int nrp; collapse(tape + L + off, R - L + 1, tok[got], 1 << 16, &nrp);
                if (got == 0) nrep = nrp;
                got++;
            }
            nr++;
        }
    }
    for (int64_t x = L; x <= R; x++) tape[x + off] = 0;
    if (got < 4) ok = 0;
    else for (int k = 1; k < 4; k++) if (strcmp(tok[k], tok[0])) ok = 0;
    if (nrep == 0) ok = 0;
    return ok;
}

int main(int argc, char **argv) {
    int64_t maxsteps = argc > 1 ? atoll(argv[1]) : 100000000LL;
    char line[512];
    cap = 1 << 22; tape = calloc(cap, 1);
    while (fgets(line, sizeof line, stdin)) {
        if (line[0] < '0' || line[0] > '9') continue;
        line[strcspn(line, " \t\r\n")] = 0;
        parse(line);
        struct timespec t0, t1; clock_gettime(CLOCK_MONOTONIC, &t0);
        off = cap / 2;
        SR.n = SLf.n = 0; SR.last = SLf.last = 0; SR.ext = SLf.ext = 0; SR.fullmask = SLf.fullmask = 0; SR.nb = SLf.nb = 0;
        int64_t h = 0, L = 0, R = 0, step = 0; int q = 0; int halted = 0;
        int64_t ck = 1000000, cR[4] = {0}, cL[4] = {0}; int nck = 0;
        while (step < maxsteps) {
            if (step == ck && nck < 4) { cR[nck] = SR.n; cL[nck] = SLf.n; nck++; ck *= 10; }
            uint8_t b = tape[h + off]; Tr tr = T[q][b];
            if (tr.ns == 255) { halted = 1; step++; break; }
            tape[h + off] = tr.w; h += tr.d ? 1 : -1; q = tr.ns; step++;
            if (h < SR.ext) SR.ext = h;
            if (h > SLf.ext) SLf.ext = h;
            if (h < L) { L = h; if (h + off < 1) grow(h - 1, R);
                int64_t sp = R - L + 1;
                if (step - SLf.last > sp / 4 && sp >= 40) { int full = (R - SLf.ext) * 10 <= sp; SLf.fullmask = (SLf.fullmask << 1) | full; SLf.nb++; }
                push(&SLf, step, q); SLf.ext = h; }
            if (h > R) { R = h; if (h + off >= cap - 1) grow(L, h + 1);
                int64_t sp = R - L + 1;
                if (step - SR.last > sp / 4 && sp >= 40) { int full = (SR.ext - L) * 10 <= sp; SR.fullmask = (SR.fullmask << 1) | full; SR.nb++; }
                push(&SR, step, q); SR.ext = h; }
        }
        int64_t lit, reps; static char sk[160];
        collapse_count(tape + L + off, R - L + 1, &lit, &reps, sk, sizeof sk);
        for (int64_t x = L; x <= R; x++) tape[x + off] = 0;
        Res rr = analyse(&SR, step), rl = analyse(&SLf, step);
        const char *cr = "-", *cl = "-";
        if (!halted && !strcmp(rr.kind, "QUAD")) {
            int64_t n = SR.n - 1, P = rr.P, idx[4] = {n - 3 * P, n - 2 * P, n - P, n};
            cr = shape_check(step, 1, idx) ? "1" : "0";
        }
        if (!halted && !strcmp(rl.kind, "QUAD")) {
            int64_t n = SLf.n - 1, P = rl.P, idx[4] = {n - 3 * P, n - 2 * P, n - P, n};
            cl = shape_check(step, 0, idx) ? "1" : "0";
        }
        clock_gettime(CLOCK_MONOTONIC, &t1);
        double secs = (t1.tv_sec - t0.tv_sec) + 1e-9 * (t1.tv_nsec - t0.tv_nsec);
        int nbR = SR.nb < 64 ? SR.nb : 64, nbL = SLf.nb < 64 ? SLf.nb : 64;
        uint64_t mR = nbR == 64 ? ~0ULL : ((1ULL << nbR) - 1), mL = nbL == 64 ? ~0ULL : ((1ULL << nbL) - 1);
        printf("%s\t%lld\t%lld\t%lld\t%s\t%d\t%lld\t%lld\t%lld\t%s\t%d\t%lld\t%lld\t%s\t%s\t%d\t%d/%d\t%d/%d\t%lld,%lld,%lld\t%lld,%lld,%lld\t%lld\t%lld\t%s\t%.3f\n", line,
               (long long)step, (long long)(R - L + 1),
               (long long)SR.n, rr.kind, rr.P, (long long)rr.C, (long long)SR.last,
               (long long)SLf.n, rl.kind, rl.P, (long long)rl.C, (long long)SLf.last, cr, cl, halted, __builtin_popcountll(SR.fullmask & mR), nbR, __builtin_popcountll(SLf.fullmask & mL), nbL,
               (long long)cR[0], (long long)cR[1], (long long)SR.n, (long long)cL[0], (long long)cL[1], (long long)SLf.n, (long long)lit, (long long)reps, sk, secs);
        fflush(stdout);
    }
    return 0;
}
