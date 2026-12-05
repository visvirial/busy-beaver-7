/* Emulates BusyCoq TC.v TC_state (records + check_TC) without hashing (exact segment compare).
   usage: tcemu TM T step K  -> prints result of each check */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
typedef struct { int64_t dt; int dir; int64_t seg_start, seg_len; } Rec;
static int nx[7][2], wr[7][2], mv[7][2];
static uint8_t *tape; static int64_t OFF;
static uint64_t *trlog; static int64_t ntr, captr;
static Rec *recs; static int64_t nrec, caprec;
int main(int argc,char**argv){
  const char*s=argv[1]; int64_t T=atoll(argv[2]), st=atoll(argv[3]); int K=atoi(argv[4]);
  for(int q=0;q<7;q++)for(int b=0;b<2;b++){const char*c=s+q*7+b*3; if(c[0]=='-'){nx[q][b]=-1;continue;} wr[q][b]=c[0]-'0'; mv[q][b]=c[1]=='R'?1:-1; nx[q][b]=c[2]-'A';}
  int64_t SZ=1LL<<27; tape=calloc(SZ,1); OFF=SZ/2; int64_t h=0,L=0,R=0; int q=0; int dir=1; /* sgn starts R; visited [L,R]=[0,0]? T0 has l=[] r=[] */
  /* Coq T0: l=[], r=[] : r nil -> first upd records immediately, appends [s0]. visited cells = cells in l and r lists */
  int64_t vl=0, vr=-1; /* visited interval empty */
  captr=1<<20; trlog=malloc(captr*8); caprec=1<<16; recs=malloc(caprec*sizeof(Rec));
  int64_t segstart=0, dt=0; int64_t t=0;
  int64_t checks[200]; int nc=0; int64_t acc=T; checks[nc++]=acc; for(int i=0;i<K;i++){acc+=st;checks[nc++]=acc;}
  int ci=0; int64_t iter=0;
  /* iterate upd: each upd either a step or a record (record does not count as step? In Coq upds counts upd calls, each upd is one iteration of N) */
  while(ci<nc){
    /* ahead cell exists? head h, direction dir; in Coq bc: r is list ahead including head cell when sgn... */
    /* Coq BoundedConfig: config l {{s}}> r with head on first of r (sgn R). r nil => head cell unvisited. */
    int64_t hc=h; int inside = (hc>=vl && hc<=vr);
    if(!inside){ /* record */
      if(nrec==caprec){caprec*=2;recs=realloc(recs,caprec*sizeof(Rec));}
      recs[nrec].dt=dt; recs[nrec].dir=dir; recs[nrec].seg_start=segstart; recs[nrec].seg_len=ntr-segstart; nrec++;
      segstart=ntr; dt=0;
      if(vr<vl){vl=vr=hc;} else if(hc<vl) vl=hc; else vr=hc;
    } else {
      int b=tape[OFF+h]; if(nx[q][b]<0){printf("HALT\n");return 0;}
      if(ntr==captr){captr*=2;trlog=realloc(trlog,captr*8);}
      trlog[ntr++]=q*2+b; tape[OFF+h]=wr[q][b]; int nd=mv[q][b]; q=nx[q][b]; h+=nd;
      if(nd!=dir){ dir=nd; } dt++; t++;
    }
    iter++;
    if(iter==checks[ci]){
      /* check_TC_2: hs most-recent-first; find smallest n>=1 with hs[0..n-1]==hs[n..2n-1] */
      int64_t found=-1; for(int64_t n=1; 2*n<=nrec; n++){ int ok=1; for(int64_t i=0;i<n&&ok;i++){Rec*a=&recs[nrec-1-i],*c=&recs[nrec-1-n-i]; if(a->dt!=c->dt||a->dir!=c->dir||a->seg_len!=c->seg_len) ok=0; else if(memcmp(trlog+a->seg_start,trlog+c->seg_start,a->seg_len*8)) ok=0;} if(ok){found=n;break;} }
      int64_t p=0; if(found>0) for(int64_t i=0;i<found;i++) p+=recs[nrec-1-i].dt;
      printf("check iter=%lld steps=%lld nrec=%lld n=%lld p=%lld lastdir=%d curdir=%d span=%lld\n",(long long)iter,(long long)t,(long long)nrec,(long long)found,(long long)p,nrec?recs[nrec-1].dir:0,dir,(long long)(vr-vl+1));
      ci++;
    }
  }
  return 0;
}
