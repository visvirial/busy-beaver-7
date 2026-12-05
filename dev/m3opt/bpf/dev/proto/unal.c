// prototype: count lookups/time for 8-cell windows with offset D (no record logic, big tape)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>
static uint8_t tr[14];
static int parse_tm(const char *s) { for (int i=0;i<14;i++) tr[i]=0xff; int g=0,p=0,len=strlen(s);
  while(p<len){ for(int b=0;b<2;b++){const char*c=s+p; uint8_t t=0xff; if(!(c[0]=='-'||c[1]=='-'||c[2]=='-')) t=(c[0]-'0')|((c[1]=='R')<<1)|((c[2]-'A')<<2); tr[g*2+b]=t; p+=3;} g++; p++;} return 0;}
static uint32_t tbl[8*2048];
static void build(void){ for(unsigned st0=0;st0<7;st0++)for(unsigned w0=0;w0<256;w0++)for(unsigned h0=0;h0<8;h0++){unsigned st=st0,w=w0;int h=h0;unsigned n=0;uint32_t e=0;
 for(;;){uint8_t c=tr[st*2+((w>>h)&1)]; if(c==0xff)break; w=(w&~(1u<<h))|((c&1u)<<h); h+=(c&2)?1:-1; st=c>>2; n++; if(h<0||h>7){e=w|(st<<8)|((h>7?0u:1u)<<11)|(n<<22);break;} if(n>=1000)break;}
 tbl[(h0<<11)|(st0<<8)|w0]=e;}}
int main(int argc,char**argv){ int D=atoi(argv[1]); char buf[256];
 while(scanf("%255s",buf)==1){ parse_tm(buf); build(); size_t N=1<<20; uint8_t *tape=calloc(N/8+16,1);
  uint64_t steps=0, look=0; size_t x=N/2; unsigned st=0, h0=0; // window start x (cell), entry offset h0
  struct timespec a,b; clock_gettime(CLOCK_MONOTONIC,&a);
  while(steps<100000000ull){ size_t base=x; uint64_t v; memcpy(&v,tape+(base>>3),8); unsigned sh=base&7; unsigned w=(v>>sh)&255;
    uint32_t e=tbl[(h0<<11)|(st<<8)|w]; if(!e) break; look++;
    v=(v&~(255ull<<sh))|((uint64_t)(e&255)<<sh); memcpy(tape+(base>>3),&v,8); st=(e>>8)&7; steps+=e>>22;
    size_t np = (e&(1u<<11)) ? base-1 : base+8;  // new head cell
    if (e&(1u<<11)) { x = np - 7 + D; h0 = 7 - D; } else { x = np - D; h0 = D; }
    if (x < 64 || x > N-64) break; }
  clock_gettime(CLOCK_MONOTONIC,&b);
  printf("D=%d steps %llu look %llu spl %.2f time %.4f\n",D,(unsigned long long)steps,(unsigned long long)look,(double)steps/look,(b.tv_sec-a.tv_sec)+(b.tv_nsec-a.tv_nsec)*1e-9); free(tape);}
}
