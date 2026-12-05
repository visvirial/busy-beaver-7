// qfeat: same loop as qsim_port.c (CPU port of gpu_quick_sim.cu @d5bec58 quick_sim_kernel, K=32), plus features.
// usage: qfeat MAXSTEPS < lines (TM [tab extra...]) ; output:
// tm status steps iters edge_iters full32 single_iters minblk maxblk mincell maxcell sigma nblk_touched
// blk = block_pos - TB/2 (kernel starts at TB/2, offset 16); cell = blk*32+offset-16 (start cell = 0)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#define K 32
#define HALT_STATE 255
#define TB (1<<22)
typedef struct { uint8_t w, m, ns; } Tr;
typedef struct { Tr t[7][2]; } TM;
static void parse_seed(const char *seed, TM *o) {
    memset(o, 0, sizeof *o);
    for (int s = 0; s < 7; s++) for (int y = 0; y < 2; y++) o->t[s][y].ns = HALT_STATE;
    char buf[512]; strncpy(buf, seed, 511); buf[511] = 0;
    for (char *p = buf; *p; p++) if (*p == '_') *p = ' ';
    int si = 0, yi = 0; char *p = buf;
    while (*p && si < 7) {
        while (*p == ' ' || *p == '\t') p++;
        if (!*p) break;
        char tok[4] = {0}; int ti = 0;
        while (*p && *p != ' ' && *p != '\t' && ti < 3) tok[ti++] = *p++;
        if (ti < 3) continue;
        uint8_t w = tok[0] == '1', m = tok[1] == 'R' || tok[1] == 'r', ns = HALT_STATE; char c = tok[2];
        if (c >= 'A' && c <= 'G') ns = c - 'A'; else if (c >= 'a' && c <= 'g') ns = c - 'a';
        o->t[si][yi].w = w; o->t[si][yi].m = m; o->t[si][yi].ns = ns;
        if (++yi >= 2) { yi = 0; si++; }
    }
}
int main(int argc, char **argv) {
    uint64_t max_steps = strtoull(argv[1], 0, 10);
    uint32_t *tape = malloc((size_t)TB * 4); char line[1024];
    while (fgets(line, sizeof line, stdin)) {
        size_t len = strlen(line); if (len && line[len - 1] == '\n') line[--len] = 0;
        char *tab = strchr(line, '\t'); if (tab) *tab = 0;
        if (!line[0] || line[0] == '#') continue;
        TM tmv, *tm = &tmv; parse_seed(line, tm); memset(tape, 0, (size_t)TB * 4);
        int block_pos = TB / 2, offset = K / 2, state = 0, status = 0;
        uint64_t steps = 0, rsteps = max_steps, iters = 0, edge = 0, full = 0, single = 0;
        int minb = block_pos, maxb = block_pos; int64_t minc = 0, maxc = 0;
        #define CELL(b,o) ((int64_t)((b) - TB/2) * K + (o) - K/2)
        while (steps < max_steps) {
            iters++;
            int at_edge = offset == 0 || offset == K - 1;
            if (at_edge) {
                edge++;
                uint32_t pat = tape[block_pos]; int pos = offset, s = state, exited = 0, halted = 0;
                for (int j = 0; j < K; j++) {
                    uint8_t sym = (pat >> pos) & 1u; Tr tr = tm->t[s][sym];
                    if (tr.ns == HALT_STATE) { status = 1; rsteps = steps + j + 1; halted = 1; break; }
                    pat = (pat & ~(1u << pos)) | ((uint32_t)tr.w << pos); pos += tr.m ? 1 : -1; s = tr.ns;
                    if (pos >= 0 && pos < K) { int64_t c = CELL(block_pos, pos); if (c < minc) minc = c; if (c > maxc) maxc = c; }
                    if (pos < 0) { tape[block_pos] = pat; block_pos--; offset = K - 1; state = s; steps += j + 1; exited = 1; break; }
                    if (pos >= K) { tape[block_pos] = pat; block_pos++; offset = 0; state = s; steps += j + 1; exited = 1; break; }
                }
                if (halted) break;
                if (!exited) { full++; tape[block_pos] = pat; offset = pos; state = s; steps += K; }
            } else {
                single++;
                uint8_t sym = (tape[block_pos] >> offset) & 1u; Tr tr = tm->t[state][sym];
                if (tr.ns == HALT_STATE) { status = 1; rsteps = steps + 1; break; }
                tape[block_pos] = (tape[block_pos] & ~(1u << offset)) | ((uint32_t)tr.w << offset);
                offset += tr.m ? 1 : -1; state = tr.ns; steps++;
                if (offset < 0) { offset = K - 1; block_pos--; } else if (offset >= K) { offset = 0; block_pos++; }
            }
            { int64_t c = CELL(block_pos, offset); if (c < minc) minc = c; if (c > maxc) maxc = c; }
            if (block_pos < minb) minb = block_pos; if (block_pos > maxb) maxb = block_pos;
            if (block_pos < 1 || block_pos >= TB - 1) { status = 2; rsteps = steps; break; }
        }
        uint64_t sigma = 0; for (int b = minb; b <= maxb; b++) sigma += __builtin_popcount(tape[b]);
        printf("%s\t%d\t%llu\t%llu\t%llu\t%llu\t%llu\t%d\t%d\t%lld\t%lld\t%llu\n", line, status, (unsigned long long)rsteps,
               (unsigned long long)iters, (unsigned long long)edge, (unsigned long long)full, (unsigned long long)single,
               minb - TB / 2, maxb - TB / 2, (long long)minc, (long long)maxc, (unsigned long long)sigma);
        fflush(stdout);
    }
    return 0;
}
