import re,glob,os,numpy as np
g=np.load('golden.npz'); ok=cor=0; cyc=set(); n=0
for i in open('ids.txt').read().split():
    t=open(f'logs/{i}.log').read(); i=int(i); n+=1
    m=re.search(r'UART\] digit (\d) label (\d)',t); c=re.search(r'cycles (\d+) (\d+) (\d+) total (\d+)',t)
    p=int(m[1]); assert int(m[2])==g['y'][i]; exact='LOGITS OK' in t and 'SUCCESS' in t and p==g['logits'][i].argmax()
    ok+=exact; cor+=p==g['y'][i]; cyc.add(tuple(map(int,c.groups())))
    if p!=g['y'][i]: print('image',i,'label',g['y'][i],'NPU said',p)
print(n,'images; logits bit-exact',ok,'; correct digit',cor); a=np.array(list(cyc)); print('cycles min',a.min(0),'max',a.max(0))
