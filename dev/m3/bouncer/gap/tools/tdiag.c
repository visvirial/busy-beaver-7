// tdiag: simple TM simulator for gap diagnosis.
// tdiag rec TM T          -> lines: side step state left right   (one per record = new cell visited)
// tdiag tape TM t1 t2 ... -> lines: step state headpos-left tape(visited range)  (t ascending)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#define TAPE (1L<<26)
static uint8_t *tape; static int wr[8][2], mv[8][2], nx[8][2];
static void parse(const char*s){int q=0,i=0;while(s[i]&&q<8){for(int b=0;b<2;b++){const char*t=s+i+3*b;
 if(t[0]=='-'||t[2]=='Z'||t[2]=='H'||t[2]=='-'){wr[q][b]=1;mv[q][b]=1;nx[q][b]=-1;}else{wr[q][b]=t[0]-'0';mv[q][b]=t[1]=='R'?1:-1;nx[q][b]=t[2]-'A';}}
 i+=6;q++;if(s[i]=='_')i++;else break;}}
int main(int argc,char**argv){
 tape=calloc(TAPE,1); parse(argv[2]); long p=TAPE/2,L=p,R=p; int q=0;
 if(!strcmp(argv[1],"rec")){ long T=atol(argv[3]);
  for(long t=1;t<=T;t++){int b=tape[p];if(nx[q][b]<0){printf("HALT %ld\n",t);return 0;}
   tape[p]=wr[q][b];p+=mv[q][b];q=nx[q][b];
   if(p<1||p>=TAPE-1){printf("SPACE %ld\n",t);return 0;}
   if(p>R){R=p;printf("R %ld %c %ld %ld\n",t,'A'+q,L,R);} else if(p<L){L=p;printf("L %ld %c %ld %ld\n",t,'A'+q,L,R);} }
  return 0;}
 int k=3; long t=0;
 while(k<argc){long tt=atol(argv[k++]);
  while(t<tt){int b=tape[p];if(nx[q][b]<0){printf("HALT %ld\n",t);return 0;}tape[p]=wr[q][b];p+=mv[q][b];q=nx[q][b];t++;if(p>R)R=p;if(p<L)L=p;}
  printf("%ld %c %ld ",t,'A'+q,p-L);for(long i=L;i<=R;i++)putchar('0'+tape[i]);putchar('\n');}
 return 0;}
