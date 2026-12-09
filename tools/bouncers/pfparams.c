/* pfparams.c -- plan-A parameters (m, k, nl, nr) for the chunked n0 prefix of the bouncer checker
   (ChunkRun.prefix0 / BouncersPF.verify_bouncer_pf72).

   usage: pfparams CERTS [OUT]
     CERTS: bouncer7 certificate lines  `tm dir n0 n1 [(w, r); ...] [(k, n); ...]`
     OUT  : (default stdout) the same lines with the four numbers inserted after n1:
            `tm dir n0 n1 m k nl nr [(w, r); ...] [(k, n); ...]`
   Lines that do not parse are copied unchanged to stderr with a "SKIP" prefix.
   Exit status 1 if any certificate halts / runs off the simulated tape / fails to parse.

   Plain TM simulation of n0 steps (dir R = mirrored machine), independent of Coq.  The tape is cut
   into chunks of KN = 10 cells, chunk 0 = cells 0..9, the head starts on cell 0 (as
   ChunkRun.MS0_start).  m = number of chunk exits at cumulative step <= n0 (every exit is one
   macro step of ChunkRun.mloop0), k = n0 - (step of the m-th exit), nl / nr = busycoq ctape list
   lengths at that exit (head - min visited cell, max visited cell - head).  These are exactly the
   lengths [iter_N (cstep_o t) T starting] has after T steps, so ChunkRun.to_ct rebuilds the same
   ctape and the rest of the check sees the same list as the old checker.  Wrong values cannot
   make a false lemma provable (they only make the check fail). */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define KN 10
#define TS (1L << 28) /* simulated cells */

static unsigned char *tape;

/* returns 0 on success */
static int params(const char *s, int flip, unsigned long long n0, unsigned long long *pm,
                  unsigned long long *pk, long *pnl, long *pnr) {
  int wr[7][2], mv[7][2], nx[7][2];
  if (strlen(s) < 7 * 7 - 1) return 2;
  for (int q = 0; q < 7; q++)
    for (int b = 0; b < 2; b++) {
      const char *t = s + q * 7 + b * 3;
      if (t[0] == '-') { nx[q][b] = -1; wr[q][b] = mv[q][b] = 0; continue; }
      if ((t[0] != '0' && t[0] != '1') || (t[1] != 'L' && t[1] != 'R') || t[2] < 'A' || t[2] > 'G') return 2;
      wr[q][b] = t[0] - '0';
      mv[q][b] = (t[1] == 'R') ? 1 : -1;
      if (flip) mv[q][b] = -mv[q][b];
      nx[q][b] = t[2] - 'A';
    }
  long o = TS / 2; /* tape index of cell 0 */
  long pos = 0, mn = 0, mx = 0, chunk = 0;
  int q = 0;
  unsigned long long T = 0, Tm = 0, m = 0;
  long nl = 0, nr = 0;
  while (T < n0) {
    int b = tape[o + pos];
    if (nx[q][b] < 0) { memset(tape + o + mn, 0, mx - mn + 1); return 3; } /* halts */
    tape[o + pos] = wr[q][b];
    pos += mv[q][b];
    q = nx[q][b];
    T++;
    if (pos < mn) mn = pos;
    if (pos > mx) mx = pos;
    if (pos < -TS / 2 + 16 || pos > TS / 2 - 16) { memset(tape + o + mn, 0, mx - mn + 1); return 4; }
    long ch = (pos >= 0) ? pos / KN : -((-pos + KN - 1) / KN);
    if (ch != chunk) { chunk = ch; m++; Tm = T; nl = pos - mn; nr = mx - pos; }
  }
  memset(tape + o + mn, 0, mx - mn + 1); /* the tape is all blank again for the next certificate */
  *pm = m; *pk = n0 - Tm; *pnl = nl; *pnr = nr;
  return 0;
}

int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "usage: pfparams CERTS [OUT]\n"); return 2; }
  FILE *in = fopen(argv[1], "r");
  if (!in) { perror(argv[1]); return 2; }
  FILE *out = argc > 2 ? fopen(argv[2], "w") : stdout;
  if (!out) { perror(argv[2]); return 2; }
  tape = calloc(TS, 1);
  if (!tape) { fprintf(stderr, "out of memory\n"); return 2; }
  char *line = NULL; size_t cap = 0; ssize_t len;
  int bad = 0;
  while ((len = getline(&line, &cap, in)) > 0) {
    if (line[len - 1] == '\n') line[--len] = 0;
    char tm[64], d[4];
    unsigned long long n0, n1;
    int off = 0;
    if (sscanf(line, "%63s %3s %llu %llu %n", tm, d, &n0, &n1, &off) != 4 || off == 0 ||
        (d[0] != 'L' && d[0] != 'R') || d[1] || line[off] != '[') {
      fprintf(stderr, "SKIP %.200s\n", line); bad = 1; continue;
    }
    unsigned long long m, k; long nl, nr;
    int rc = params(tm, d[0] == 'R', n0, &m, &k, &nl, &nr);
    if (rc) { fprintf(stderr, "FAIL rc=%d %s\n", rc, tm); bad = 1; continue; }
    fprintf(out, "%s %s %llu %llu %llu %llu %ld %ld %s\n", tm, d, n0, n1, m, k, nl, nr, line + off);
  }
  if (out != stdout) fclose(out);
  return bad;
}
