import random,sys,glob
random.seed(int(sys.argv[1])); n_rand=int(sys.argv[2]); n_shard=int(sys.argv[3])
S='ABCDEFG'
def rnd():
    while True:
        slots=[]
        for q in range(7):
            for s in range(2):
                slots.append(f"{random.randint(0,1)}{random.choice('LR')}{random.choice(S)}")
        h=random.randrange(1,14)
        if random.random()<0.9: slots[h]='---'
        if random.random()<0.5: slots[0]='1R'+random.choice(S[1:])
        return '_'.join(slots[2*q]+slots[2*q+1] for q in range(7))
out=[rnd() for _ in range(n_rand)]
sh=[f'$WORK/tools_bb7/m3/run/shards/s{i:04d}.txt' for i in range(100,1000)]
pool=[]
for f in random.sample(sh,5): pool+=open(f).read().split()
out+=random.sample(pool,n_shard)
random.shuffle(out)
print('\n'.join(out))
