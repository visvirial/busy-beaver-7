/* tcplan: choose the smallest single-check budget T for BusyCoq TC.v (decide_TC_spec tm [([T],O)]).
   Emulates TC.v TC_state exactly (upd = one step, or one record event when the head enters an unvisited cell;
   both count as one iteration of upds), and at each record event that is a candidate, emulates check_TC in full:
     check_TC_2  : smallest n >= 1 with hs[0..n-1] == hs[n..2n-1] (records compared as (dt, dir, transition
                   segment); segments by 64-bit polynomial hash + length; Coq uses its own hash, so a Coq hash
                   collision could only make Coq pick another n -> Coq fails -> fallback, never unsound)
     p           : sum of dt of the n most recent records
     steps'      : literal emulation of the (ld1,rd1,ld2,rd2) counters over p steps
     progress    : p steps on the bounded config c1 (l1 = firstn ld1 l, r1 = r ++ s0^n), failing when the head leaves it
     compare     : s2 = s, sgn2 = sgn, r2 = r, l1 prefix of l2  (or the mirrored branch when sgn != sgn0)
   Candidates: record k with the last 2|d| records periodic with period |d| (|d| from the gpulin certificate);
   only then is the full check run. The first record event whose full check passes gives T = its iteration number.
   usage: tcplan < rows      rows: TM t0 p d L R   (gpulin fields; span = R-L+1)
   output (tab): TM t0 p d span T_m1 T_min n_found p_found status sim_s
     status OK = full emulated check passes at T_min; NF = none found up to iteration limit T_m1 (use T_m1 then). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>
typedef struct { int64_t dt; int dir; int64_t len; uint64_t h; } Rec;
static int nx[7][2], wr[7][2], mv[7][2];
#define SZ (1LL<<25)
#define OFF (SZ/2)
static uint8_t *tape, *tp2;
static Rec *recs; static int64_t nrec, caprec;
static int receq(const Rec*a,const Rec*b){return a->dt==b->dt&&a->dir==b->dir&&a->len==b->len&&a->h==b->h;}

/* full check_TC emulation at the current state. h head, dir current sgn, q state, [vl,vr] visited */
static int check_full(int64_t h,int dir,int q,int64_t vl,int64_t vr,int64_t *pn,int64_t *pp){
  int64_t n=-1;
  for(int64_t m=1;2*m<=nrec;m++){int ok=1;for(int64_t i=0;i<m;i++){if(!receq(&recs[nrec-1-i],&recs[nrec-1-m-i])){ok=0;break;}} if(ok){n=m;break;}}
  *pn=n; *pp=0; if(n<0) return 0;
  int64_t p=0; for(int64_t i=0;i<n;i++) p+=recs[nrec-1-i].dt; *pp=p;
  if(p==0) return 0;
  if(nrec==0) return 0;
  int sgn0=recs[nrec-1].dir;
  /* steps' p steps on the unbounded config (blank beyond visited) -> ld1, rd1 (of final orientation) */
  int64_t ld1=0,rd1=0,ld2=0,rd2=0; {
    int64_t lo=vl-n-64, hi=vr+n+64; if(lo<-OFF+1||hi>OFF-2) return 0;
    memcpy(tp2+OFF+lo,tape+OFF+lo,hi-lo+1);
    int64_t hh=h; int dd=dir, qq=q;
    for(int64_t t=0;t<p;t++){if(hh<lo||hh>hi) return 0; /* outside the copy: not a TC step pattern, give up */
      int b=tp2[OFF+hh]; if(nx[qq][b]<0) break; /* halted: x unchanged forever */
      int m=mv[qq][b]; tp2[OFF+hh]=wr[qq][b]; qq=nx[qq][b];
      if(m==dd){ if(rd2==0){rd1++;ld2++;} else {ld2++;rd2--;} }
      else { int64_t a=ld1,b1=rd1,c=ld2,e=rd2; if(e==0){ld1=b1+1;rd1=a;ld2=1;rd2=c;} else {ld1=b1;rd1=a;ld2=e;rd2=c;} }
      dd=m; hh+=m;}
  }
  /* bounded region of c1 and progress p steps */
  int64_t lo,hi;
  if(dir==sgn0){
    if(dir>0){ int64_t ll=h-vl; if(ld1<ll) ll=ld1; lo=h-ll; hi=vr+n; }
    else     { int64_t ll=vr-h; if(ld1<ll) ll=ld1; hi=h+ll; lo=vl-n; }
  } else return 0; /* never happens: checks are made right after a record event, so sgn == sgn0 */
  if(lo<-OFF+1||hi>OFF-2) return 0;
  memcpy(tp2+OFF+lo,tape+OFF+lo,hi-lo+1);
  int64_t hh=h; int dd=dir,qq=q;
  for(int64_t t=0;t<p;t++){ if(hh<lo||hh>hi) return 0; int b=tp2[OFF+hh]; if(nx[qq][b]<0) return 0;
    int m=mv[qq][b]; tp2[OFF+hh]=wr[qq][b]; qq=nx[qq][b]; dd=m; hh+=m; }
  if(qq!=q||dd!=dir) return 0;
  if(dir==sgn0){
    if(dir>0){ if(hh!=h+n) return 0; for(int64_t i=0;h+i<=vr;i++) if(tp2[OFF+hh+i]!=tape[OFF+h+i]) return 0;
      int64_t ll=h-lo; for(int64_t i=0;i<ll;i++) if(tp2[OFF+hh-1-i]!=tape[OFF+h-1-i]) return 0; }
    else { if(hh!=h-n) return 0; for(int64_t i=0;h-i>=vl;i++) if(tp2[OFF+hh-i]!=tape[OFF+h-i]) return 0;
      int64_t ll=hi-h; for(int64_t i=0;i<ll;i++) if(tp2[OFF+hh+1+i]!=tape[OFF+h+1+i]) return 0; }
  }
  return 1;
}

int main(void){
  tape=calloc(SZ,1); tp2=calloc(SZ,1); caprec=1<<16; recs=malloc(caprec*sizeof(Rec));
  char tm[256]; long long t0,p,d,L,R;
  while(scanf("%255s %lld %lld %lld %lld %lld",tm,&t0,&p,&d,&L,&R)==6){
    clock_t c0=clock();
    for(int q=0;q<7;q++)for(int b=0;b<2;b++){const char*c=tm+q*7+b*3; if(c[0]=='-'){nx[q][b]=-1;continue;} wr[q][b]=c[0]-'0'; mv[q][b]=c[1]=='R'?1:-1; nx[q][b]=c[2]-'A';}
    int64_t span=R-L+1, Tm1=t0+3*p+span+1000, nd=d<0?-d:d;
    memset(tape,0,SZ); nrec=0;
    int64_t h=0,vl=0,vr=-1,dt=0,len=0,iter=0,run=0,Tmin=-1,fn=-1,fp=-1; uint64_t hs=0; int q=0,dir=1,halted=0;
    int64_t minpos=-OFF+nd+1000, maxpos=OFF-nd-1000;
    while(iter<Tm1){
      if(h<vl||h>vr){
        if(nrec==caprec){caprec*=2;recs=realloc(recs,caprec*sizeof(Rec));}
        recs[nrec].dt=dt;recs[nrec].dir=dir;recs[nrec].len=len;recs[nrec].h=hs;nrec++;
        dt=0;len=0;hs=0; if(vr<vl){vl=vr=h;} else if(h<vl) vl=h; else vr=h;
        iter++;
        if(nd>0&&nrec>nd){ if(receq(&recs[nrec-1],&recs[nrec-1-nd])) run++; else run=0; }
        if(nd>0&&run>=nd){ int64_t an,ap; if(check_full(h,dir,q,vl,vr,&an,&ap)){Tmin=iter;fn=an;fp=ap;break;} }
        if(vl<minpos||vr>maxpos) break;
      } else {
        int b=tape[OFF+h]; if(nx[q][b]<0){halted=1;break;}
        hs=hs*0x9E3779B97F4A7C15ULL+(uint64_t)(q*2+b+1); len++; dt++;
        tape[OFF+h]=wr[q][b]; int m=mv[q][b]; q=nx[q][b]; dir=m; h+=m; iter++;
      }
    }
    double s=(double)(clock()-c0)/CLOCKS_PER_SEC;
    printf("%s\t%lld\t%lld\t%lld\t%lld\t%lld\t%lld\t%lld\t%lld\t%s\t%.2f\n",tm,t0,p,d,(long long)span,(long long)Tm1,
      (long long)(Tmin>0?Tmin:Tm1),(long long)fn,(long long)fp,halted?"HALT":(Tmin>0?"OK":"NF"),s);
    fflush(stdout);
  }
  return 0;
}
