// certcheck: independent checker of Lin certificates (t0, p, d), written from the definition (not sharing code
// with linref/gpulin). Simulates t0 steps from the blank tape, copies the tape, simulates p more steps
// (recording the head range [lo,hi]), and checks: same state, head shift == d, and
//   d>0: before[x] == after[x+d] for all x >= lo;  d<0: for all x <= hi;  d==0: for x in [lo,hi].
// Input lines: tm t0 p d  (whitespace separated). Output: OK/BAD tm, then a summary line.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#define CAP (1LL << 31)
int main(void) {
    uint8_t *A = calloc(CAP, 1), *B = calloc(CAP, 1); int64_t O = CAP / 2;
    char tm[256]; long long t0, p, d; int ok = 0, bad = 0;
    while (scanf("%255s %lld %lld %lld", tm, &t0, &p, &d) == 4) {
        int w[8][2], mv[8][2], ns[8][2]; int n = 0; char *s = tm; memset(ns, 0xff, sizeof ns);  // review: missing rows halt
        for (n = 0; *s; n++) { for (int b = 0; b < 2; b++, s += 3) { if (s[0] == '-' || s[2] < 'A' || s[2] > 'G') ns[n][b] = -1;
            else { w[n][b] = s[0] - '0'; mv[n][b] = s[1] == 'R' ? 1 : -1; ns[n][b] = s[2] - 'A'; } } if (*s == '_') s++; }
        int64_t h = 0, mn = 0, mx = 0; int q = 0, good = p > 0 && t0 >= 0;  // review fix: p <= 0 is no certificate
        for (long long i = 0; i < t0 && good; i++) { int c = A[h + O]; if (ns[q][c] < 0) { good = 0; break; }
            A[h + O] = w[q][c]; h += mv[q][c]; q = ns[q][c]; if (h < mn) mn = h; if (h > mx) mx = h;
            if (h + O <= 0 || h + O >= CAP - 1) good = 0; }
        int64_t h0 = h; int q0 = q; int64_t L0 = mn, R0 = mx;
        if (good) memcpy(B + L0 + O, A + L0 + O, R0 - L0 + 1);
        int64_t lo = h, hi = h;
        for (long long i = 0; i < p && good; i++) { int c = A[h + O]; if (ns[q][c] < 0) { good = 0; break; }
            A[h + O] = w[q][c]; h += mv[q][c]; q = ns[q][c]; if (h < lo) lo = h; if (h > hi) hi = h;
            if (h < mn) mn = h; if (h > mx) mx = h; if (h + O <= 0 || h + O >= CAP - 1) good = 0; }
        if (good && (q != q0 || h - h0 != d)) good = 0;
        if (good) { // B = before (zero outside [L0,R0]), A = after; cells outside [mn,mx] are zero in both
            int64_t x0, x1;
            if (d > 0) { x0 = lo; x1 = mx; } else if (d < 0) { x0 = mn - (-d); x1 = hi; } else { x0 = lo; x1 = hi; }
            for (int64_t x = x0; x <= x1 && good; x++) { int64_t y = x + d;
                int a = (x >= L0 && x <= R0) ? B[x + O] : 0; int c = (y >= mn && y <= mx) ? A[y + O] : 0; if (a != c) good = 0; }
        }
        printf("%s %s %lld %lld %lld\n", good ? "OK" : "BAD", tm, t0, p, d); fflush(stdout);
        good ? ok++ : bad++;
        memset(A + mn + O, 0, mx - mn + 1); memset(B + mn + O, 0, mx - mn + 1);
    }
    printf("summary ok %d bad %d\n", ok, bad); return 0;
}
