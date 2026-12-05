// vsim: independent plain simulator (skeptical check). usage: vsim MAXSTEPS < tms
// output: tm status steps(incl. halting transition) sigma(ones on tape at halt, counted by scanning) span(head range) halt_state halt_sym
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
typedef struct { unsigned char wr, dir, nx; } T; // nx 255 = halt
int main(int argc,char**argv){
  long long maxs=atoll(argv[1]); char tm[256];
  while(scanf("%255s",tm)==1){
    T tab[8][2]; int ns=(strlen(tm)+1)/7; int ok=1;
    for(int q=0;q<ns;q++)for(int b=0;b<2;b++){const char*c=tm+q*7+b*3;
      if(c[0]=='-'){tab[q][b].nx=255;tab[q][b].wr=1;tab[q][b].dir=1;continue;}
      tab[q][b].wr=c[0]-'0'; tab[q][b].dir=(c[1]=='R'); int s=c[2]-'A'; tab[q][b].nx=(s>=0&&s<ns)?s:255; if(c[1]!='L'&&c[1]!='R')ok=0;}
    if(!ok){printf("%s\tBAD\n",tm);continue;}
    size_t len=1<<16; unsigned char*tp=calloc(len,1); size_t pos=len/2, lo=pos, hi=pos;
    long long st=0; int q=0; int halted=0; int hq=-1,hb=-1;
    while(st<maxs){
      if(pos==0||pos==len-1){ // grow both sides
        size_t nl=len*2; unsigned char*n2=calloc(nl,1); memcpy(n2+len/2,tp,len); free(tp); tp=n2; pos+=len/2; lo+=len/2; hi+=len/2; len=nl; }
      int b=tp[pos]; T t=tab[q][b]; st++;
      if(t.nx==255){halted=1;hq=q;hb=b;break;}
      tp[pos]=t.wr; if(t.dir)pos++; else pos--; q=t.nx;
      if(pos<lo)lo=pos; if(pos>hi)hi=pos;
    }
    long long ones=0; for(size_t i=0;i<len;i++)ones+=tp[i];
    printf("%s\t%s\t%lld\t%lld\t%zu\t%c%d\n",tm,halted?"HALT":"RUN",st,ones,hi-lo+1,halted?'A'+hq:'-',hb);
    fflush(stdout); free(tp);
  }
}
