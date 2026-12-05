import gzip,glob,os,re
def norm(tm): return re.sub(r"[01][LR]Z","---",tm)
def tms(path):
    op=gzip.open if path.endswith(".gz") else open
    with op(path,"rt",errors="replace") as f:
        for ln in f:
            t=ln.split()
            if t and t[0][0] in "01-": yield norm(t[0])
def files(d): return [p for p in glob.glob("unz/"+d+"/**/*.txt",recursive=True) if "__MACOSX" not in p]
S5=set(tms("dl/bb7_holdouts_20405295.txt.gz")); print("S5",len(S5),flush=True)
cur=set(S5); allrem=set()
order=["s6_enum_bm20_halt_153649.txt","s6_enum_bm20_inf_121398.txt","s6_enum_bm18_halt_313430.txt","s6_enum_bm18_inf_152797.txt","s6_enum_bm21_halt_48321.txt","s6_enum_bm21_inf_63637.txt","s6_FAR_CPS_LRUH2_inf_477494.txt","s6_FAR_CPS_LRUH3_n31_997304.txt","s6_FAR_CPS_LRUH1_inf_51950.txt","s6_FAR_CPS_rem_LRUH2_inf_58831.txt","s6_FAR_CPS_rem_LRUH3_inf_158299.txt","s6_FAR_CPS_LRUH4_inf_214157.txt","s7_gpu_simmed_halters_873703.txt","s7_FAR_RWL_inf_1206293.txt","s7_decider_inf_3050135.txt","s7_decider_halt_37807.txt"]
for d in order:
    R=set()
    for p in files(d): R.update(tms(p))
    allrem|=R
    inS5=len(R&S5); incur=len(R&cur); cur-=R
    print(d,"n",len(R),"inS5",inS5,"removed_now",incur,"cur",len(cur),flush=True)
nov=set();[nov.update(tms(p)) for p in files("s7_novel_holdouts_6758.txt")]
ch=set();[ch.update(tms(p)) for p in files("s7_gpu_children_holdouts_66136.txt")]
print("novel",len(nov),"in cur",len(nov&cur),"in allrem",len(nov&allrem),"children",len(ch),"in allrem",len(ch&allrem))
A=cur|nov
open("holdouts_A_main.txt","w").write("\n".join(sorted(A))+"\n")
open("holdouts_B_children.txt","w").write("\n".join(sorted(ch-A))+"\n")
print("A",len(A),"A+children",len(A|ch))
