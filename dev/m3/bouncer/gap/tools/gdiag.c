// gdiag: independent simulator for gap diagnostics (shares no code with beaver/bouncer7).
// usage: gdiag TM T SIDE(R|L) P OUTPREFIX
//  Takes the sequence of records (first visits to a new cell) on side SIDE up to T steps, and counts
//  "quadratic phases" (maximal intervals with constant d2, length >= 3 periods) using the stride-P second difference d2 and matching states.
//  Output (one line on stdout): tm nrec phases final_start_t final_len(in periods) d2 halted span
//  OUTPREFIX.t0/.t1/.t2 = the tape at the last records n-1-2P, n-1-P, n-1 (visited range, right after the record).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#define TAPE (1L<<25)
#ifndef PMAXQ
#define PMAXQ 4096
#endif
static int wr[8][2], mv[8][2], nx[8][2];
static void parse(const char*s){int q=0,i=0;while(s[i]&&q<8){for(int b=0;b<2;b++){const char*t=s+i+3*b;
 if(t[0]=='-'||t[2]=='Z'||t[2]=='H'||t[2]=='-'){wr[q][b]=1;mv[q][b]=1;nx[q][b]=-1;}else{wr[q][b]=t[0]-'0';mv[q][b]=t[1]=='R'?1:-1;nx[q][b]=t[2]-'A';}}
 i+=6;q++;if(s[i]=='_')i++;else break;}}
typedef struct{uint8_t*tape;long p,L,R;int q;long t;} Sim;
static void sinit(Sim*s){s->tape=calloc(TAPE,1);s->p=TAPE/2;s->L=s->R=s->p;s->q=0;s->t=0;}
// 1 step; return value 0=halt/space, 1=normal, 2=right record, 3=left record
static int sstep(Sim*s){int b=s->tape[s->p];if(nx[s->q][b]<0)return 0;s->tape[s->p]=wr[s->q][b];s->p+=mv[s->q][b];s->q=nx[s->q][b];s->t++;
 if(s->p<2||s->p>=TAPE-2)return 0; if(s->p>s->R){s->R=s->p;return 2;} if(s->p<s->L){s->L=s->p;return 3;} return 1;}
int main(int argc,char**argv){
 if(argc<6){fprintf(stderr,"usage\n");return 1;}
 const char*tm=argv[1]; long T=atol(argv[2]); int want=argv[3][0]=='R'?2:3; int P=atoi(argv[4]);
 parse(tm); Sim s; sinit(&s);
 long cap=1<<22,n=0; int64_t*rt=malloc(cap*8); uint8_t*rq=malloc(cap);
 int halted=0;
 while(s.t<T){int r=sstep(&s); if(!r){halted=1;break;} if(r==want){ if(n<cap){rt[n]=s.t;rq[n]=s.q;n++;} }}
 long span=s.R-s.L+1;
 // P==0: find the smallest P (<=256) for which d2 stays constant for >= 4 periods at the end
 if(P==0){ for(int Q=1;Q<=PMAXQ && 4*Q<n;Q++){ long i=n-1; int64_t d2=rt[i]-2*rt[i-Q]+rt[i-2*Q]; long c=0;
     if(d2<=0) continue;
     while(i-3*Q>=0 && rq[i]==rq[i-Q] && (rt[i]-2*rt[i-Q]+rt[i-2*Q])==d2){i-=Q;c++;}
     if(c>=3){P=Q;break;} }
   if(P==0){ printf("%s\t%ld\tNOP\t-1\t0\t0\t%d\t%ld\t0\n",tm,n,halted,span); return 0; } }
 // phases
 long phases=0, run=0, fstart=-1, flen=0; int64_t d2last=0;
 for(long i=2*P;i<n;i++){
   int64_t d2=rt[i]-2*rt[i-P]+rt[i-2*P];
   int ok = rq[i]==rq[i-P] && rq[i-P]==rq[i-2*P] && i-P>=2*P && d2==(rt[i-P]-2*rt[i-2*P]+rt[i-3*P]) && d2>0;
   if(ok){ run++; if(run==3*P) phases++; } else run=0;
 }
 // final phase: scan backwards from the end
 if(n>3*P){ long i=n-1; int64_t d2=rt[i]-2*rt[i-P]+rt[i-2*P]; d2last=d2;
   while(i-3*P>=0 && rq[i]==rq[i-P] && (rt[i]-2*rt[i-P]+rt[i-2*P])==d2) i-=P;
   fstart=rt[i]; flen=(n-1-i)/P; }
 printf("%s\t%ld\t%ld\t%ld\t%ld\t%lld\t%d\t%ld\t%d\n",tm,n,phases,fstart,flen,(long long)d2last,halted,span,P);
 if(n>2*P+1 && !halted){
   long idx[3]={n-1-2*P,n-1-P,n-1}; Sim u; sinit(&u); int k=0; char fn[4096];
   while(k<3){ int r=sstep(&u); if(!r)break; if(u.t==rt[idx[k]]){
       snprintf(fn,sizeof fn,"%s.t%d",argv[5],k); FILE*f=fopen(fn,"w");
       fprintf(f,"%ld %c %ld\n",u.t,'A'+u.q,u.p-u.L); for(long j=u.L;j<=u.R;j++)fputc('0'+u.tape[j],f); fputc('\n',f); fclose(f); k++; } }
   free(u.tape);
 }
 return 0;}
