import random,sys
random.seed(int(sys.argv[1])); n_rand=int(sys.argv[2]); n_shard=int(sys.argv[3]); nst=int(sys.argv[4]) if len(sys.argv)>4 else 7
S='ABCDEFG'
def rnd():
    slots=[]
    for q in range(7):
        for s in range(2):
            if q>=nst: slots.append('---'); continue
            slots.append(f"{random.randint(0,1)}{random.choice('LR')}{random.choice(S[:nst])}")
    h=random.randrange(1,2*nst)
    if random.random()<0.8: slots[h]='---'
    if random.random()<0.5: slots[0]='1R'+random.choice(S[1:nst])
    return '_'.join(slots[2*q]+slots[2*q+1] for q in range(7))
out=[rnd() for _ in range(n_rand)]
sh=[f'$WORK/tools_bb7/m3/run/shards/s{i:04d}.txt' for i in range(500,1000)]
pool=[]
for f in random.sample(sh,3): pool+=open(f).read().split()
out+=random.sample(pool,n_shard)
random.shuffle(out)
print('\n'.join(out))
