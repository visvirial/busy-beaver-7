// linref: CPU reference of the gpulin algorithm (byte tape, straightforward code).
// Detector = bb7sim.c's time-Brent Lin check (snapshot of the whole tape at steps 0,1,2,4,..,2^k < LINBUDGET,
// compared at every later step in the same state) PLUS two record slots (right / left):
//   a right record is a step after which h > R_old (new rightmost visited cell). The right slot holds the
//   configuration at the right record number 1,2,4,..,2^j (K cells ending at the head); at every later right
//   record in the same state it checks tape_then[x] == tape_now[x+d] for x in [m, h_then], m = min head
//   position since the slot snapshot (needs m >= h_then-K+1). Cells right of a record head are blank in both
//   configurations, so this is exactly bb7sim's d>0 criterion with the snapshot taken at that record.
//   Left records symmetric. Record checks run while the time-Brent is on (step < first 2^k >= LINBUDGET).
// Order within one step: check time slot, take time snapshot, then (if record) check record slot, take record snapshot.
// Usage: linref MAXSTEPS LINBUDGET SPANMAX K < tms.txt   (SPANMAX 0 = unlimited; OUT as soon as R-L+1 > SPANMAX)
// Output: tm status steps t0 p d q a b L R hash src
//   src: T (time slot), R (right record slot), L (left record slot), - ; other fields as in bb7ref.c.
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
static inline uint8_t at(int64_t x, int64_t L, int64_t R) { return (x >= L && x <= R) ? tape[x + off] : 0; }

int main(int argc, char **argv) {
    int64_t maxsteps = argc > 1 ? atoll(argv[1]) : 100000000LL;
    int64_t linbudget = argc > 2 ? atoll(argv[2]) : 1000000LL;
    int64_t spanmax = argc > 3 ? atoll(argv[3]) : 0;
    int64_t K = argc > 4 ? atoll(argv[4]) : 4096;
    char line[512];
    cap = 1 << 20; tape = calloc(cap, 1);
    uint8_t *snap = NULL; int64_t snapcap = 0;
    uint8_t *rsn = malloc(K), *lsn = malloc(K);
    while (fgets(line, sizeof line, stdin)) {
        if (line[0] < '0' || line[0] > '9') continue;
        line[strcspn(line, " \t\r\n")] = 0;
        parse(line);
        off = cap / 2;
        int64_t h = 0, L = 0, R = 0; int q = 0; int64_t step = 0;
        const char *res = "UNKNOWN"; char src = '-';
        int64_t lpre = -1, lper = -1, lsh = 0, la = 0, lb = 0; int lq = -1;
        int64_t s_step = 0, s_h = 0, s_L = 0, s_R = 0, s_m = 0, s_M = 0; int s_q = 0; int64_t s_next = 1;
        // record slots: valid flag, snapshot step, head, state, extreme since, record counters
        int r_ok = 0, l_ok = 0; int64_t r_step = 0, r_h = 0, r_m = 0, l_step = 0, l_h = 0, l_M = 0; int r_q = 0, l_q = 0;
        int64_t nrR = 0, nrL = 0, r_next = 1, l_next = 1;
        int lin_on = linbudget > 0;
        if (lin_on) { if (snapcap < 1) { snapcap = 1 << 16; snap = realloc(snap, snapcap); } snap[0] = 0; }
        while (step < maxsteps) {
            uint8_t b = tape[h + off]; Tr tr = T[q][b];
            if (tr.ns == 255) { res = "HALT"; step++; break; }
            tape[h + off] = tr.w; h += tr.d ? 1 : -1; q = tr.ns; step++;
            int recR = 0, recL = 0;
            if (h < L) { L = h; recL = 1; if (h + off < 1) grow(h - 1, R); }
            if (h > R) { R = h; recR = 1; if (h + off >= cap - 1) grow(L, h + 1); }
            if (spanmax > 0 && R - L + 1 > spanmax) { res = "OUT"; break; }
            if (!lin_on) continue;
            if (h < s_m) s_m = h;
            if (h > s_M) s_M = h;
            if (h < r_m) r_m = h;
            if (h > l_M) l_M = h;
            if (q == s_q) {
                int64_t d = h - s_h, x0, x1; int ok = 1;
                if (d > 0) { x0 = s_m; x1 = s_R > R - d ? s_R : R - d; }
                else if (d < 0) { x0 = s_L < L - d ? s_L : L - d; x1 = s_M; }
                else { x0 = s_m; x1 = s_M; }
                for (int64_t x = x0; x <= x1; x++) {
                    uint8_t a = (x >= s_L && x <= s_R) ? snap[x - s_L] : 0;
                    if (a != at(x + d, L, R)) { ok = 0; break; }
                }
                if (ok) { res = d == 0 ? "CYCLER" : "TC"; src = 'T'; lpre = s_step; lper = step - s_step; lsh = d;
                          lq = s_q; la = s_m - s_h; lb = s_M - s_h; break; }
            }
            if (step == s_next) {
                if (step >= linbudget) { lin_on = 0; continue; }
                int64_t w = R - L + 1;
                if (w > snapcap) { while (snapcap < w) snapcap *= 2; snap = realloc(snap, snapcap); }
                memcpy(snap, tape + L + off, w);
                s_step = step; s_h = h; s_L = L; s_R = R; s_q = q; s_m = h; s_M = h; s_next = step * 2;
            }
            if (recR) {
                nrR++;
                if (r_ok && q == r_q && r_m >= r_h - K + 1) {
                    int64_t d = h - r_h; int ok = 1;
                    for (int64_t x = r_h; x >= r_m; x--) if (rsn[x - (r_h - K + 1)] != at(x + d, L, R)) { ok = 0; break; }
                    if (ok) { res = "TC"; src = 'R'; lpre = r_step; lper = step - r_step; lsh = d;
                              lq = r_q; la = r_m - r_h; lb = d; break; }
                }
                if (nrR == r_next) {
                    for (int64_t i = 0; i < K; i++) rsn[i] = at(h - K + 1 + i, L, R);
                    r_ok = 1; r_step = step; r_h = h; r_q = q; r_m = h; r_next *= 2;
                }
            }
            if (recL) {
                nrL++;
                if (l_ok && q == l_q && l_M <= l_h + K - 1) {
                    int64_t d = h - l_h; int ok = 1;
                    for (int64_t x = l_h; x <= l_M; x++) if (lsn[x - l_h] != at(x + d, L, R)) { ok = 0; break; }
                    if (ok) { res = "TC"; src = 'L'; lpre = l_step; lper = step - l_step; lsh = d;
                              lq = l_q; la = d; lb = l_M - l_h; break; }
                }
                if (nrL == l_next) {
                    for (int64_t i = 0; i < K; i++) lsn[i] = at(h + i, L, R);
                    l_ok = 1; l_step = step; l_h = h; l_q = q; l_M = h; l_next *= 2;
                }
            }
        }
        uint64_t hh = 1469598103934665603ULL;
        for (int64_t x = L; x <= R; x++) { hh ^= (uint64_t)('0' + tape[x + off]); hh *= 1099511628211ULL; tape[x + off] = 0; }
        printf("%s\t%s\t%lld\t%lld\t%lld\t%lld\t%d\t%lld\t%lld\t%lld\t%lld\t%016llx\t%c\n", line, res, (long long)step,
               (long long)lpre, (long long)lper, (long long)lsh, lq, (long long)la, (long long)lb, (long long)L, (long long)R,
               (unsigned long long)hh, src);
        fflush(stdout);
    }
    return 0;
}
