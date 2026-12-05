// bb7sim: simple 2-symbol TM simulator for holdout sampling statistics.
// Usage: bb7sim MAXSTEPS LINBUDGET < tms.txt > results.tsv
// Input: one TM per line in standard text format (e.g. 1RB0LF_..., "---" or 1RZ = halt).
// Output (tab separated):
//   tm  result  halt_step  lin_kind  lin_pre  lin_period  lin_shift  span@1e4 .. span@1e8 (per decade)  nonzero_final  secs
// result: H (halted within MAXSTEPS), LIN (Lin recurrence found within LINBUDGET: cycler or translated cycler), RUN (none).
// Lin recurrence (Brent style): snapshot full config at steps 2^k; for each later step t' <= 2^(k+1) with same state,
// let d = head shift and [m,M] = head range since snapshot. If d>0 compare tape[m..R] (R = rightmost visited) with
// shifted tape at t'; if d<0 symmetric with L; if d==0 compare [m..M]. Equal => provably non-halting.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>

typedef struct { uint8_t w, d, ns; } Tr; // ns = 255: halt
static Tr T[32][2];
static int nstates;

static int parse(const char *s) {
    nstates = 0;
    const char *p = s;
    int st = 0;
    while (*p && *p != '\n' && *p != ' ' && *p != '\t') {
        for (int b = 0; b < 2; b++) {
            if (p[0] == '-' || p[2] == 'Z' || p[2] == 'H' || p[2] == '-') { T[st][b].ns = 255; T[st][b].w = 1; T[st][b].d = 1; }
            else {
                T[st][b].w = p[0] - '0';
                T[st][b].d = (p[1] == 'R');
                T[st][b].ns = p[2] - 'A';
            }
            p += 3;
        }
        st++;
        if (*p == '_') p++;
    }
    nstates = st;
    return st;
}

static uint8_t *tape; static int64_t cap; // tape index = head + off
static int64_t off;
static void grow(int64_t need_lo, int64_t need_hi) { // ensure indices need_lo..need_hi (absolute positions) are valid
    while (need_lo + off < 0 || need_hi + off >= cap) {
        int64_t ncap = cap * 2;
        uint8_t *nt = calloc(ncap, 1);
        int64_t noff = off + cap / 2;
        memcpy(nt + cap / 2, tape, cap);
        free(tape); tape = nt; cap = ncap; off = noff;
    }
}

int main(int argc, char **argv) {
    int64_t maxsteps = argc > 1 ? atoll(argv[1]) : 100000000LL;
    int64_t linbudget = argc > 2 ? atoll(argv[2]) : 1000000LL;
    char line[512];
    cap = 1 << 20; tape = calloc(cap, 1);
    uint8_t *snap = NULL; int64_t snapcap = 0;
    while (fgets(line, sizeof line, stdin)) {
        if (line[0] < '0' || line[0] > '9') continue;
        line[strcspn(line, " \t\r\n")] = 0;
        parse(line);
        struct timespec t0, t1; clock_gettime(CLOCK_MONOTONIC, &t0);
        off = cap / 2;
        int64_t h = 0, L = 0, R = 0; int q = 0; int64_t step = 0;
        int64_t spans[10]; int ns = 0; int64_t nextck = 10000;
        const char *res = "RUN"; int64_t hstep = -1;
        const char *lk = "-"; int64_t lpre = -1, lper = -1, lsh = 0;
        // snapshot state
        int64_t s_step = 0, s_h = 0, s_L = 0, s_R = 0, s_m = 0, s_M = 0; int s_q = 0; int64_t s_next = 1;
        int lin_on = linbudget > 0;
        if (lin_on) { // snapshot at step 0
            if (snapcap < 1) { snapcap = 1 << 16; snap = realloc(snap, snapcap); }
            s_step = 0; s_h = 0; s_L = 0; s_R = 0; s_q = 0; s_m = 0; s_M = 0; snap[0] = 0; s_next = 1;
        }
        while (step < maxsteps) {
            uint8_t b = tape[h + off];
            Tr tr = T[q][b];
            if (tr.ns == 255) { res = "H"; hstep = step + 1; step++; break; }
            tape[h + off] = tr.w;
            h += tr.d ? 1 : -1;
            q = tr.ns;
            step++;
            if (h < L) { L = h; if (h + off < 1) grow(h - 1, R); }
            if (h > R) { R = h; if (h + off >= cap - 1) grow(L, h + 1); }
            if (step == nextck) { spans[ns++] = R - L + 1; nextck *= 10; }
            if (lin_on) {
                if (h < s_m) s_m = h;
                if (h > s_M) s_M = h;
                if (q == s_q) {
                    int64_t d = h - s_h; int ok = 1;
                    if (d > 0) {
                        // compare [s_m .. s_R] at snap with [s_m+d .. s_R+d] now
                        for (int64_t x = s_m; x <= s_R; x++) {
                            uint8_t a = (x >= s_L && x <= s_R) ? snap[x - s_L] : 0; int64_t y = x + d;
                            uint8_t c = (y >= L && y <= R) ? tape[y + off] : 0;
                            if (a != c) { ok = 0; break; }
                        }
                        if (ok) for (int64_t y = s_R + d + 1; y <= R; y++) if (tape[y + off]) { ok = 0; break; }
                    } else if (d < 0) {
                        for (int64_t x = s_M; x >= s_L; x--) {
                            uint8_t a = (x >= s_L && x <= s_R) ? snap[x - s_L] : 0; int64_t y = x + d;
                            uint8_t c = (y >= L && y <= R) ? tape[y + off] : 0;
                            if (a != c) { ok = 0; break; }
                        }
                        if (ok) for (int64_t y = s_L + d - 1; y >= L; y--) if (tape[y + off]) { ok = 0; break; }
                    } else {
                        for (int64_t x = s_m; x <= s_M; x++) {
                            uint8_t a = (x >= s_L && x <= s_R) ? snap[x - s_L] : 0;
                            if (a != tape[x + off]) { ok = 0; break; }
                        }
                    }
                    if (ok) {
                        res = "LIN"; lk = d == 0 ? "CYC" : "TCYC"; lpre = s_step; lper = step - s_step; lsh = d;
                        break;
                    }
                }
                if (step == s_next) {
                    if (step >= linbudget) lin_on = 0;
                    else {
                        int64_t w = R - L + 1;
                        if (w > snapcap) { while (snapcap < w) snapcap *= 2; snap = realloc(snap, snapcap); }
                        memcpy(snap, tape + L + off, w);
                        s_step = step; s_h = h; s_L = L; s_R = R; s_q = q; s_m = h; s_M = h; s_next = step * 2;
                    }
                }
            }
        }
        while (ns < 5 && step >= nextck) { spans[ns++] = R - L + 1; nextck *= 10; }
        int64_t nz = 0; for (int64_t x = L; x <= R; x++) { nz += tape[x + off]; tape[x + off] = 0; }
        clock_gettime(CLOCK_MONOTONIC, &t1);
        double secs = (t1.tv_sec - t0.tv_sec) + 1e-9 * (t1.tv_nsec - t0.tv_nsec);
        printf("%s\t%s\t%lld\t%s\t%lld\t%lld\t%lld", line, res, (long long)hstep, lk, (long long)lpre, (long long)lper, (long long)lsh);
        for (int i = 0; i < 5; i++) { if (i < ns) printf("\t%lld", (long long)spans[i]); else printf("\t-"); }
        printf("\t%lld\t%lld\t%.4f\n", (long long)nz, (long long)step, secs);
        fflush(stdout);
    }
    return 0;
}
