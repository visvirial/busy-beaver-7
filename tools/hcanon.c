// hcanon: exact simulator + canonical (TNF) form for 2-symbol TMs with <= 7 states.
// usage: hcanon MAXSTEPS [EARLY] < lines        (first field of each line = TM in std text format)
//   MAXSTEPS : simulation cap.
//   EARLY    : 1 = stop as soon as every state has been visited (canonical form only; used for big lists).
// output (tab separated):
//   tm  status  steps  sigma  sigma1RZ  span  halt_tr  canon  usedkey
//   status   HALT (reached an undefined/halting transition) | RUN (cap reached) | EARLY (all states seen) | BADTM
//   steps    number of transitions INCLUDING the halting one (bbchallenge / bb7sim / hsim convention)
//   sigma    number of 1s on the tape when the halting transition is reached (before it is applied)
//   sigma1RZ sigma if the halting transition is taken as 1RZ (bbchallenge sigma score convention)
//   span     number of distinct cells visited (max head pos - min head pos + 1)
//   halt_tr  halting transition in canonical names, e.g. E1
//   canon    TNF / lexicographic normal form: if A0 moves L the machine is mirrored; states renamed in order of
//            first entry during simulation (A first), never-entered states follow in their original order;
//            every undefined / halting transition (---, 1RZ, 1RH, 0LZ, ...) is written '---'.
//   usedkey  canon with every transition that was never executed replaced by '...' (two TMs with the same usedkey
//            have identical runs from the blank tape, so this is the right key to match halters across lists that
//            fill unreached transitions differently). Only meaningful for HALT rows.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#define CAP (1LL << 31)
static int parse(const char *s, int n_max, int w[7][2], int mv[7][2], int ns[7][2], int *nst) {
    int n = 0;
    while (n < n_max) {
        for (int b = 0; b < 2; b++) {
            if (!s[0] || !s[1] || !s[2]) return -1;
            if (s[0] == '-' && s[1] == '-' && s[2] == '-') ns[n][b] = -1, w[n][b] = 1, mv[n][b] = 1;
            else {
                if (s[0] != '0' && s[0] != '1') return -1;
                if (s[1] != 'L' && s[1] != 'R') return -1;
                w[n][b] = s[0] - '0'; mv[n][b] = s[1] == 'R' ? 1 : -1;
                ns[n][b] = (s[2] >= 'A' && s[2] <= 'G') ? s[2] - 'A' : -1;  // Z, H, ... = halt
            }
            s += 3;
        }
        n++;
        if (*s == '_') s++; else break;
    }
    *nst = n;
    for (int q = 0; q < n; q++) for (int b = 0; b < 2; b++) if (ns[q][b] >= n) ns[q][b] = -1;
    return 0;
}
int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: hcanon MAXSTEPS [EARLY]\n"); return 2; }
    long long maxs = atoll(argv[1]); int early = argc > 2 ? atoi(argv[2]) : 0;
    uint8_t *t = calloc(CAP, 1); if (!t) { perror("calloc"); return 1; }
    int64_t O = CAP / 2;
    static char line[4096]; char tm[512];
    while (fgets(line, sizeof line, stdin)) {
        if (sscanf(line, "%511s", tm) != 1) continue;
        int w[7][2], mv[7][2], ns[7][2], n;
        if (parse(tm, 7, w, mv, ns, &n) < 0 || n < 1) { printf("%s\tBADTM\n", tm); continue; }
        int mir = ns[0][0] >= 0 && mv[0][0] < 0;  // mirror if A0 moves left
        int used[7][2] = {{0}}; int order[7], rank[7], nv = 0; for (int q = 0; q < 7; q++) rank[q] = -1;
        rank[0] = 0; order[nv++] = 0;
        int64_t h = 0, mn = 0, mx = 0; long long i; int q = 0, status = 0;  // 0 RUN 1 HALT 2 EARLY
        long long ones = 0; int hq = -1, hb = -1; long long sig = 0, sig1 = 0;
        for (i = 0; i < maxs; i++) {
            if (early && nv == n) { status = 2; break; }
            int c = t[h + O];
            if (ns[q][c] < 0) { status = 1; hq = q; hb = c; used[q][c] = 1; sig = ones; sig1 = ones + (c == 0); i++; break; }
            used[q][c] = 1;
            int nw = w[q][c]; ones += nw - c; t[h + O] = nw; h += mv[q][c]; q = ns[q][c];
            if (rank[q] < 0) { rank[q] = nv; order[nv++] = q; }
            if (h < mn) mn = h; if (h > mx) mx = h;
            if (h + O <= 0 || h + O >= CAP - 1) { fprintf(stderr, "tape overflow %s\n", tm); exit(1); }
        }
        memset(t + mn + O, 0, mx - mn + 1);
        for (int s = 0; s < n; s++) if (rank[s] < 0) { rank[s] = nv; order[nv++] = s; }
        char canon[64], key[64]; int k = 0;
        for (int r = 0; r < n; r++) {
            int s = order[r];
            for (int b = 0; b < 2; b++) {
                if (ns[s][b] < 0) { memcpy(canon + k, "---", 3); }
                else {
                    canon[k] = '0' + w[s][b];
                    int d = mv[s][b]; if (mir) d = -d;
                    canon[k + 1] = d > 0 ? 'R' : 'L';
                    canon[k + 2] = 'A' + rank[ns[s][b]];
                }
                if (used[s][b] || ns[s][b] < 0 && status == 1 && s == hq && b == hb) memcpy(key + k, canon + k, 3);
                else memcpy(key + k, "...", 3);
                k += 3;
            }
            if (r < n - 1) { canon[k] = '_'; key[k] = '_'; k++; }
        }
        canon[k] = key[k] = 0;
        const char *st = status == 1 ? "HALT" : status == 2 ? "EARLY" : "RUN";
        char htr[8] = "-";
        if (status == 1) { htr[0] = 'A' + rank[hq]; htr[1] = '0' + hb; htr[2] = 0; }
        if (status == 1)
            printf("%s\t%s\t%lld\t%lld\t%lld\t%lld\t%s\t%s\t%s\n", tm, st, i, sig, sig1, (long long)(mx - mn + 1), htr, canon, key);
        else
            printf("%s\t%s\t%lld\t-1\t-1\t%lld\t-\t%s\t%s\n", tm, st, i, (long long)(mx - mn + 1), canon, key);
        fflush(stdout);
    }
    return 0;
}
