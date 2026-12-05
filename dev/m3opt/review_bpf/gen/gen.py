import random, sys
# gen.py SEED N MODE -> random TMs. MODE: bb7 (7 states, exactly 1 halt), nohalt7, small (2-5 states, 0-1 halt), anyhalt (7 states, p_halt 0.1)
seed, N, mode = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
rng = random.Random(seed)
def tr(ns): return rng.choice('01') + rng.choice('LR') + chr(65 + rng.randrange(ns))
for _ in range(N):
    ns = 7 if mode != 'small' else rng.randint(2, 5)
    t = [tr(ns) for _ in range(2 * ns)]
    t[0] = '1R' + 'B'  # standard start
    if mode == 'bb7' or (mode == 'small' and rng.random() < 0.5):
        t[rng.randrange(1, 2 * ns)] = '---'
    elif mode == 'anyhalt':
        for i in range(1, 2 * ns):
            if rng.random() < 0.1: t[i] = '---'
    print('_'.join(t[2*i] + t[2*i+1] for i in range(ns)))
