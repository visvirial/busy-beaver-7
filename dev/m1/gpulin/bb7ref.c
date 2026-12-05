// bb7ref: CPU reference for gpulin. Same Lin-recurrence criterion and step semantics as
// tools_bb7/sample/bb7sim.c (Brent snapshots at steps 0,1,2,4,..,2^k < LINBUDGET), plus
//  - optional span limit SPANMAX: status OUT as soon as R-L+1 > SPANMAX (0 = unlimited),
//  - per-machine certificate fields and an FNV-1a hash of the final tape [L..R].
// Usage: bb7ref MAXSTEPS LINBUDGET SPANMAX < tms.txt
// Output (tab separated), identical to gpulin:
//   tm status steps t0 p d q a b L R hash
//   status HALT|TC|CYCLER|OUT|UNKNOWN ; steps = steps executed (HALT: halting step incl. the halting transition)
//   t0,p,d = Lin pre-period, period, shift (-1,-1,0 if none); q = state at t0 (A=0);
//   a = s_m - s_h <= 0, b = s_M - s_h >= 0 (head range during the period relative to head at t0);
//   L,R = visited range at the end (head starts at 0); hash = FNV-1a 64 over tape cells L..R ('0'/'1').
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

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
static uint8_t *tape; static int64_t cap, off;
static void grow(int64_t lo, int64_t hi) {
    while (lo + off < 0 || hi + off >= cap) {
        int64_t ncap = cap * 2; uint8_t *nt = calloc(ncap, 1);
        memcpy(nt + cap / 2, tape, cap); free(tape); tape = nt; off += cap / 2; cap = ncap;
    }
}
int main(int argc, char **argv) {
    int64_t maxsteps = argc > 1 ? atoll(argv[1]) : 100000000LL;
    int64_t linbudget = argc > 2 ? atoll(argv[2]) : 1000000LL;
    int64_t spanmax = argc > 3 ? atoll(argv[3]) : 0;
    char line[512];
    cap = 1 << 20; tape = calloc(cap, 1);
    uint8_t *snap = NULL; int64_t snapcap = 0;
    while (fgets(line, sizeof line, stdin)) {
        if (line[0] < '0' || line[0] > '9') continue;
        line[strcspn(line, " \t\r\n")] = 0;
        parse(line);
        off = cap / 2;
        int64_t h = 0, L = 0, R = 0; int q = 0; int64_t step = 0;
        const char *res = "UNKNOWN";
        int64_t lpre = -1, lper = -1, lsh = 0, la = 0, lb = 0; int lq = -1;
        int64_t s_step = 0, s_h = 0, s_L = 0, s_R = 0, s_m = 0, s_M = 0; int s_q = 0; int64_t s_next = 1;
        int lin_on = linbudget > 0;
        if (lin_on) { if (snapcap < 1) { snapcap = 1 << 16; snap = realloc(snap, snapcap); } snap[0] = 0; }
        while (step < maxsteps) {
            uint8_t b = tape[h + off]; Tr tr = T[q][b];
            if (tr.ns == 255) { res = "HALT"; step++; break; }
            tape[h + off] = tr.w; h += tr.d ? 1 : -1; q = tr.ns; step++;
            if (h < L) { L = h; if (h + off < 1) grow(h - 1, R); }
            if (h > R) { R = h; if (h + off >= cap - 1) grow(L, h + 1); }
            if (spanmax > 0 && R - L + 1 > spanmax) { res = "OUT"; break; }
            if (lin_on) {
                if (h < s_m) s_m = h;
                if (h > s_M) s_M = h;
                if (q == s_q) {
                    int64_t d = h - s_h; int ok = 1;
                    if (d > 0) {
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
                        res = d == 0 ? "CYCLER" : "TC"; lpre = s_step; lper = step - s_step; lsh = d;
                        lq = s_q; la = s_m - s_h; lb = s_M - s_h; break;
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
        uint64_t hh = 1469598103934665603ULL;
        for (int64_t x = L; x <= R; x++) { hh ^= (uint64_t)('0' + tape[x + off]); hh *= 1099511628211ULL; tape[x + off] = 0; }
        printf("%s\t%s\t%lld\t%lld\t%lld\t%lld\t%d\t%lld\t%lld\t%lld\t%lld\t%016llx\n", line, res, (long long)step,
               (long long)lpre, (long long)lper, (long long)lsh, lq, (long long)la, (long long)lb, (long long)L, (long long)R,
               (unsigned long long)hh);
        fflush(stdout);
    }
    return 0;
}
