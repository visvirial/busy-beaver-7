// linref3 (M2 spec, 2026-11-30): CPU reference of the gpulin detector. Byte tape, straightforward code.
// All checks use bb7sim's Lin criterion ("tape_then[x] == tape_now[x+d] on the part the machine can read").
//  C  cycler slot: FULL-tape snapshot (visited range [L,R]) at steps 0,1,2,4,..,2^k < LINBUDGET; checked at
//     every step with the same state AND the same head position (d = 0): the whole current tape [L,R] must equal
//     the snapshot (cells outside the snapshot's range count as blank). This is exactly bb7sim's d==0 test
//     (cells outside the head range of the period are untouched), so every cycler with span <= SPANMAX whose
//     2^k snapshot recurs is found, at the same step as bb7sim. a, b reported as L-h, R-h (L, R at detection).
//     (M1 stored only KC cells around the head and missed cyclers wider than KC/2; KC is now ignored.)
//  R  right time slot: full-tape snapshot at the first right record (h > old R) at or after each 2^k step;
//     checked at every later right record in the same state: x in [m, h_then] (cells right of a record head
//     are blank in both configurations), m = min head position since the snapshot.
//  r  right count slot: snapshot of the K cells ending at the head at right record number 1,2,4,..,2^j;
//     checked like R, needs m >= h_then-K+1.
//  L, l  left mirror images.
//  Budget: snapshots (C, and the R/L requests) are taken only at steps < 2^K, 2^K = the first power of two
//     >= LINBUDGET. Grace (M2): all existing snapshots stay checked (and r/l count snapshots continue) until step
//     E = max(2^K, LINEND), LINEND defaults to MAXSTEPS. M1 stopped every check at 2^K, so a TC whose record
//     snapshot after 2^(K-1) needs more than 2^K - s steps to recur was lost; with MAXSTEPS >= 1.5*2^K every
//     TC that bb7sim(LINBUDGET) finds from its 2^(K-1) snapshot is found (record gap <= p, p <= 2^(K-1)).
// Per step: move, L/R update, OUT test, [lin on:] extremes update, C check, budget event at step == c_next
// (snapshot C + request R/L snapshots | budget reached: stop snapshots | E passed: detector off), then right
// record: R check, r check, R snapshot if requested, r snapshot if count is a power of 2; then a left record.
// Input: one TM per line (lines starting with neither a digit nor '-' are skipped as comments); up to 7 states, missing states are
// padded with halting transitions ("---"); a malformed line (more than 7 states, bad symbol/direction/state)
// gives status BADTM. Output keeps the input string as given.
// Usage: linref3 MAXSTEPS LINBUDGET SPANMAX K KC [LINEND] < tms.txt   (SPANMAX 0 = unlimited; KC ignored)
// Output: tm status steps t0 p d q a b L R hash src  (a = m - h_then, b = M - h_then over the period)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef struct { uint8_t w, d, ns; } Tr;
static Tr T[7][2];
// same rules as gpulin parse_tm
static int parse(const char *p) {
    for (int s = 0; s < 7; s++) for (int b = 0; b < 2; b++) { T[s][b].ns = 255; T[s][b].w = 1; T[s][b].d = 1; }
    int st = 0;
    while (*p && *p != ' ' && *p != '\t') {
        if (st >= 7) return 0;
        for (int b = 0; b < 2; b++) {
            if (!p[0] || !p[1] || !p[2]) return 0;
            if (p[0] == '-' || p[2] == 'Z' || p[2] == 'H' || p[2] == '-') { T[st][b].ns = 255; T[st][b].w = 1; T[st][b].d = 1; }
            else {
                int ns = p[2] - 'A';
                if (ns < 0 || ns > 6 || (p[0] != '0' && p[0] != '1') || (p[1] != 'L' && p[1] != 'R')) return 0;
                T[st][b].w = p[0] - '0'; T[st][b].d = (p[1] == 'R'); T[st][b].ns = ns;
            }
            p += 3;
        }
        st++; if (*p == '_') p++;
    }
    return st > 0;
}
static uint8_t *tape; static int64_t cap, off;
static void grow(int64_t lo, int64_t hi) {
    while (lo + off < 0 || hi + off >= cap) {
        int64_t ncap = cap * 2; uint8_t *nt = calloc(ncap, 1);
        memcpy(nt + cap / 2, tape, cap); free(tape); tape = nt; off += cap / 2; cap = ncap;
    }
}
static int64_t L, R;
static inline uint8_t at(int64_t x) { return (x >= L && x <= R) ? tape[x + off] : 0; }

typedef struct { int ok, q; int64_t step, h, ext, lo, hi; uint8_t *buf; int64_t cap; } Sl;  // buf[x-lo] for x in [lo,hi]
static void take(Sl *s, int64_t lo, int64_t hi, int64_t step, int64_t h, int q) {
    int64_t n = hi - lo + 1;
    if (n > s->cap) { while (s->cap < n) s->cap = s->cap ? s->cap * 2 : 4096; s->buf = realloc(s->buf, s->cap); }
    for (int64_t x = lo; x <= hi; x++) s->buf[x - lo] = at(x);
    s->ok = 1; s->q = q; s->step = step; s->h = h; s->ext = h; s->lo = lo; s->hi = hi;
}
static inline uint8_t sv(const Sl *s, int64_t x) { return s->buf[x - s->lo]; }
static inline uint8_t sv0(const Sl *s, int64_t x) { return (x >= s->lo && x <= s->hi) ? s->buf[x - s->lo] : 0; }

int main(int argc, char **argv) {
    int64_t maxsteps = argc > 1 ? atoll(argv[1]) : 100000000LL;
    int64_t linbudget = argc > 2 ? atoll(argv[2]) : 1000000LL;
    int64_t spanmax = argc > 3 ? atoll(argv[3]) : 0;
    int64_t K = argc > 4 ? atoll(argv[4]) : 4096;
    int64_t linend = argc > 6 ? atoll(argv[6]) : maxsteps;
    char line[512];
    cap = 1 << 20; tape = calloc(cap, 1);
    Sl C = {0}, RT = {0}, RC = {0}, LT = {0}, LC = {0};
    while (fgets(line, sizeof line, stdin)) {
        if ((line[0] < '0' || line[0] > '9') && line[0] != '-') continue;  // comments / blank lines
        line[strcspn(line, " \t\r\n")] = 0;
        if (!parse(line)) {
            printf("%s\tBADTM\t0\t-1\t-1\t0\t-1\t0\t0\t0\t0\t%016llx\t-\n", line, 0ULL); fflush(stdout); continue;
        }
        off = cap / 2;
        int64_t h = 0; L = 0; R = 0; int q = 0; int64_t step = 0;
        const char *res = "UNKNOWN"; char src = '-';
        int64_t lpre = -1, lper = -1, lsh = 0, la = 0, lb = 0; int lq = -1;
        C.ok = RT.ok = RC.ok = LT.ok = LC.ok = 0;
        int64_t c_next = 1, nrR = 0, nrL = 0, r_next = 1, l_next = 1; int pendR = 0, pendL = 0;
        int lin_on = linbudget > 0, snap_on = lin_on;
        if (lin_on) { take(&C, 0, 0, 0, 0, 0); pendR = pendL = 1; }
        while (step < maxsteps) {
            uint8_t b = tape[h + off]; Tr tr = T[q][b];
            if (tr.ns == 255) { res = "HALT"; step++; break; }
            tape[h + off] = tr.w; h += tr.d ? 1 : -1; q = tr.ns; step++;
            int recR = 0, recL = 0;
            if (h < L) { L = h; recL = 1; if (h + off < 1) grow(h - 1, R); }
            if (h > R) { R = h; recR = 1; if (h + off >= cap - 1) grow(L, h + 1); }
            if (spanmax > 0 && R - L + 1 > spanmax) { res = "OUT"; break; }
            if (!lin_on) continue;
            if (h < RT.ext) RT.ext = h;
            if (h < RC.ext) RC.ext = h;
            if (h > LT.ext) LT.ext = h;
            if (h > LC.ext) LC.ext = h;
            if (q == C.q && h == C.h) {  // full-tape comparison, outward from the head (result is order independent)
                int ok = 1;
                for (int64_t x = h; x >= L && ok; x--) if (sv0(&C, x) != tape[x + off]) ok = 0;
                for (int64_t x = h + 1; x <= R && ok; x++) if (sv0(&C, x) != tape[x + off]) ok = 0;
                if (ok) { res = "CYCLER"; src = 'C'; lpre = C.step; lper = step - C.step; lsh = 0; lq = C.q; la = L - C.h; lb = R - C.h; break; }
            }
            if (step == c_next) {
                if (snap_on) {
                    if (step < linbudget) { take(&C, L, R, step, h, q); c_next *= 2; pendR = pendL = 1; }
                    else { snap_on = 0; c_next = (linend > step ? linend : step) + 1; }
                } else { lin_on = 0; continue; }
            }
            if (recR) {
                nrR++;
                Sl *sl[2] = {&RT, &RC}; char nm[2] = {'R', 'r'}; int hit = 0;
                for (int i = 0; i < 2 && !hit; i++) {
                    Sl *s = sl[i];
                    if (!s->ok || q != s->q || s->ext < s->lo) continue;
                    int64_t d = h - s->h; int ok = 1;
                    for (int64_t x = s->h; x >= s->ext; x--) if (sv(s, x) != at(x + d)) { ok = 0; break; }
                    if (ok) { res = "TC"; src = nm[i]; lpre = s->step; lper = step - s->step; lsh = d; lq = s->q; la = s->ext - s->h; lb = d; hit = 1; }
                }
                if (hit) break;
                if (pendR) { take(&RT, L, R, step, h, q); pendR = 0; }
                if (nrR == r_next) { take(&RC, h - K + 1, h, step, h, q); r_next *= 2; }
            }
            if (recL) {
                nrL++;
                Sl *sl[2] = {&LT, &LC}; char nm[2] = {'L', 'l'}; int hit = 0;
                for (int i = 0; i < 2 && !hit; i++) {
                    Sl *s = sl[i];
                    if (!s->ok || q != s->q || s->ext > s->hi) continue;
                    int64_t d = h - s->h; int ok = 1;
                    for (int64_t x = s->h; x <= s->ext; x++) if (sv(s, x) != at(x + d)) { ok = 0; break; }
                    if (ok) { res = "TC"; src = nm[i]; lpre = s->step; lper = step - s->step; lsh = d; lq = s->q; la = d; lb = s->ext - s->h; hit = 1; }
                }
                if (hit) break;
                if (pendL) { take(&LT, L, R, step, h, q); pendL = 0; }
                if (nrL == l_next) { take(&LC, h, h + K - 1, step, h, q); l_next *= 2; }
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
