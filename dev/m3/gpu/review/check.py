import csv, sys
M='$WORK/tools_bb7/m3/bouncer/measure/results/'
T='$WORK/tools_bb7/m3/bouncer/port/tests/'
O='$WORK/tools_bb7/m3/gpu/review/out/'
def rd(f):
    L=[l for l in open(f) if not l.startswith('#')]
    return {r['tm']:r for r in csv.DictReader(L,delimiter='\t')}
def cmp(name, bf, lf, decided_only=False, resmap=None):
    try: B=rd(O+bf)
    except FileNotFoundError: print(name,'(not run yet)'); return
    L=rd(lf); n=0; mism=[]; dec=miss=und=rej=closed=0; halt_rows=0
    for tm,b in B.items():
        l=L.get(tm)
        if l is None: mism.append((tm,'nolabel')); continue
        n+=1; c=int(b['candidates'])
        if 'cand_forward' in b and b['cand_forward'] and int(b['cand_forward'])!=c: closed+=1
        res=l['result'] if 'result' in l else 'DECIDED'
        if res=='DECIDED':
            dec+=1
            if c==0: miss+=1; mism.append((tm,'MISS'))
            if 'records' in l and (b['records']!=l['records'] or b['sim_steps']!=l['sim_steps'] or c<int(l['candidates'])): mism.append((tm,'decfield',b['records'],l['records'],b['sim_steps'],l['sim_steps'],c,l['candidates']))
        elif res=='HALT':
            halt_rows+=1
            if b['reason']!='Halted': mism.append((tm,'halt',b['reason']))
        else:
            und+=1; rej+=(c==0)
            if (b['records'],b['sim_steps'],c,b['reason'])!=(l['records'],l['sim_steps'],int(l['candidates']),l['reason']): mism.append((tm,'und',b['reason'],l['reason'],b['records'],l['records'],c,l['candidates']))
    print(f'{name}: n={n} decided={dec} missed={miss} undecided={und} (cand=0: {rej}) halt={halt_rows} closed!=forward={closed} mismatches={len(mism)}')
    for m in mism[:8]: print('   ',m)
cmp('S3-decided 563 (S3 settings)','dec_S3.tsv',M+'S3_all.tsv')
cmp('S2-decided 299 (S2 settings)','dec_S2.tsv',M+'S2_all.tsv')
cmp('S1-decided 36 (upstream settings)','dec_S1.tsv',M+'S1_all.tsv')
cmp('BB5 known bouncers 971 (upstream)','bb5known.tsv',T+'bb5_known.port.tsv')
cmp('random 2000 residual (S3)','r2000_S3.tsv',M+'S3_all.tsv')
cmp('random 2000 residual (S3, --first)','r2000_S3first.tsv',M+'S3_all.tsv')
cmp('rand5 200k (upstream)','rand5.tsv',T+'rand5.port.tsv')
cmp('rand6 200k (1e5/4096)','rand6.tsv',T+'rand6.tsv')
cmp('big5 2M (upstream)','big5.tsv',T+'big5.port.tsv')
