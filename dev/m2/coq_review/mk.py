import sys,os
sys.path.insert(0,os.path.expanduser('~/bb7coq/revtest/bin'))
import gen_coq
def rd(p): return [(x[0],x[1],int(x[2]),int(x[3]),int(x[4])) for x in (l.split() for l in open(p)) if x]
c=rd('cheap4.plan'); m=rd('mid4.plan')
def mk(base,name,rows,vrows=None,extra=None):
    q=os.path.join(base,'queue'); os.makedirs(q,exist_ok=True)
    p=os.path.join(q,name); gen_coq.write(p,rows)
    if vrows is not None:   # write .v from vrows, keep .idx of rows
        gen_coq.write(p+'.tmpv',vrows); os.rename(p+'.tmpv.v',p+'.v'); os.remove(p+'.tmpv.idx')
    if extra:
        s=open(p+'.v').read(); s=extra(s); open(p+'.v','w').write(s)
A,B,C,D=c
# T1 wrong T on lemma 2
mk('T1','t1',[A,(B[0],B[1],B[2]-700000,B[3],B[4]),C])
# T2 .v lemma 2 proves D, idx claims B
mk('T2','t2',[A,B,C],vrows=[A,D,C])
# T3 corrupted TM char in both .v and idx (flip one transition direction of B)
tm=B[1]; i=tm.index('R'); bad=tm[:i]+'L'+tm[i+1:]
mk('T3','t3',[A,(B[0],bad,B[2],B[3],B[4]),C])
# T3b truncated TM string (6 groups) in both
mk('T3b','t3b',[A,(B[0],B[1][:41],B[2],B[3],B[4]),C])
# T4 kill mid-run
mk('T4','t4',m)
# T5 Admitted injection
mk('T5','t5',[A,B],extra=lambda s:s.replace('vm_cast_no_check (eq_refl true). Time Qed.','Admitted.',1))
# T6 drop Print Assumptions of lemma 2 / change it to print lemma 1
mk('T6','t6',[A,B,C],extra=lambda s:s.replace('Print Assumptions nh_2.','Print Assumptions nh_1.',1))
print(bad)
