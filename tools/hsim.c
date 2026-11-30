// hsim: independent plain simulator (review). usage: hsim MAXSTEPS < lines (tm first field)
// prints: tm HALT steps | tm RUN maxsteps   (steps counts the halting transition, as bb7sim)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#define CAP (1LL << 32)
int main(int argc, char **argv) {
    long long maxs = atoll(argv[1]); uint8_t *t = calloc(CAP, 1); int64_t O = CAP / 2;
    char line[1024], tm[256];
    while (fgets(line, sizeof line, stdin)) {
        if (sscanf(line, "%255s", tm) != 1) continue;
        int w[7][2], mv[7][2], ns[7][2]; char *s = tm;
        for (int n = 0; n < 7; n++) { for (int b = 0; b < 2; b++, s += 3) { if (s[0] == '-' || s[2] < 'A' || s[2] > 'G') ns[n][b] = -1;
            else { w[n][b] = s[0] - '0'; mv[n][b] = s[1] == 'R' ? 1 : -1; ns[n][b] = s[2] - 'A'; } } if (*s == '_') s++; }
        int64_t h = 0, mn = 0, mx = 0; int q = 0; long long i; int halted = 0;
        for (i = 0; i < maxs; i++) { int c = t[h + O]; if (ns[q][c] < 0) { halted = 1; i++; break; }
            t[h + O] = w[q][c]; h += mv[q][c]; q = ns[q][c]; if (h < mn) mn = h; if (h > mx) mx = h;
            if (h + O <= 0 || h + O >= CAP - 1) { fprintf(stderr, "tape\n"); exit(1); } }
        printf("%s %s %lld\n", tm, halted ? "HALT" : "RUN", i); fflush(stdout);
        memset(t + mn + O, 0, mx - mn + 1);
    }
    return 0;
}
