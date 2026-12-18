/* Plain step-by-step TM simulator (bbchallenge convention: halting transition counted).
   usage: plainsim TM MAXSTEPS ; prints: tm status steps halt_at ones_with_1RZ */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define TAPE (1L<<28)
int main(int c,char**v){
  const char*s=v[1]; long long lim=atoll(v[2]);
  int nw[7][2],mv[7][2],ns[7][2],ns_=0;
  for(int q=0;q<7;q++)for(int r=0;r<2;r++){const char*t=s+q*7+r*3;
    if(t[0]=='-'){ns[q][r]=-1;nw[q][r]=1;mv[q][r]=1;}
    else if(t[2]=='Z'||t[2]=='H'){ns[q][r]=-1;nw[q][r]=t[0]-'0';mv[q][r]=1;}
    else{nw[q][r]=t[0]-'0';mv[q][r]=t[1]=='R'?1:-1;ns[q][r]=t[2]-'A';}}
  unsigned char*tp=calloc(TAPE,1); long p=TAPE/2,lo=p,hi=p; int q=0; long long n=0;
  while(n<lim){int r=tp[p]; if(ns[q][r]<0){n++; long ones=0; tp[p]=nw[q][r];
      for(long i=lo;i<=hi;i++)ones+=tp[i];
      printf("%s\tHALT\t%lld\t%c%d\t%ld\n",s,n,'A'+q,r,ones);return 0;}
    tp[p]=nw[q][r]; p+=mv[q][r]; q=ns[q][r]; n++;
    if(p<lo)lo=p; if(p>hi)hi=p;
    if(p<=0||p>=TAPE-1){printf("%s\tOUT_OF_TAPE\t%lld\t-\t-\n",s,n);return 0;}}
  printf("%s\tNOHALT\t%lld\t-\t-\n",s,n); return 0;}
