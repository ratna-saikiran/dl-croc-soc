#!/usr/bin/env python3
"""faultsim.py netlist.json top liberty outdir patterns: stuck-at fault simulation with full scan assumed.

Every flop output is a controllable input and every flop data pin an observable output, as with a scan chain.
Faults sit on every cell pin. Random patterns run 64 at a time; the faults they miss go to a SAT solver, which
either finds a pattern or proves that the fault can never change anything (redundant logic)."""
import json, re, subprocess, sys
nf, top, lib, out, npat = sys.argv[1:6]
M = json.load(open(nf))['modules'][top]; L = open(lib).read()
func = {}; seq = set()
for c in re.split(r'\n\s*cell \("?', L)[1:]:
    n = re.match(r'([\w$]+)', c)[1]
    if re.search(r'\b(ff|latch|statetable) \(', c): seq.add(n); continue
    func[n] = {re.match(r'\s*"?(\w+)', p)[1]: f[1] for p in re.split(r'\n\s*pin \(', c)[1:] if (f := re.search(r'\bfunction : "([^"]*)"', p))}
gates = []; pis = [b for p in M['ports'].values() if p['direction'] == 'input' for b in p['bits']]; obs = [b for p in M['ports'].values() if p['direction'] == 'output' for b in p['bits']]
flops = 0; scan = 0; clkrst = 0
for n, c in M['cells'].items():
    t = c['type']; k = c['connections']
    if t in seq:
        flops += 1; scan += '__sdf' in t or '__sedf' in t; clkrst += sum(p in k for p in ('CLK', 'RESET_B', 'SET_B'))
        for q in ('Q', 'Q_N'):
            if q in k and k[q]: pis.append(k[q][0])
        for d in ('D', 'DE', 'SCD', 'SCE'):
            if d in k: obs.append(k[d][0])
    elif t in func and func[t]:
        for y, f in func[t].items():
            if y in k and k[y]: gates.append((n, t, y, f, {p: k[p][0] for p in dict.fromkeys(re.findall(r'[A-Za-z]\w*', f)) if p in k}, k[y][0]))
drv = {g[5]: i for i, g in enumerate(gates)}; order = []; seen = {}
for i in range(len(gates)):                       # topological order without recursion
    st = [(i, 0)]
    while st:
        j, ph = st.pop()
        if ph: seen[j] = 2; order.append(j); continue
        if j in seen: continue
        seen[j] = 1; st.append((j, 1)); st += [(drv[b], 0) for b in gates[j][4].values() if b in drv and drv[b] not in seen]
gates = [gates[i] for i in order]; bits = {}; idx = lambda b: bits.setdefault(b, len(bits))
types = {}; ex = lambda f, m: re.sub(r'[A-Za-z]\w*', lambda x: m[x[0]], f.replace('!', '~')) if f not in '01' else ('~0ULL' if f == '1' else '0ULL')
rows = []
for n, t, y, f, ins, o in gates:
    ps = list(ins); key = (f, tuple(ps)); types.setdefault(key, len(types)); rows.append((types[key], idx(o), [idx(ins[p]) if not isinstance(ins[p], str) else (-1 if ins[p] == '1' else -2) for p in ps]))
pi = [idx(b) for b in dict.fromkeys(pis) if not isinstance(b, str)]; po = sorted({idx(b) for b in obs if not isinstance(b, str)})
mx = max(len(r[2]) for r in rows)
cpp = f'''#include <cstdio>
#include <cstdint>
#include <vector>
#include <random>
#include <algorithm>
typedef uint64_t u; struct G{{int t,o,n;int i[{mx}];}};
static inline u ev(int t,const u*a){{switch(t){{{"".join("case %d:return %s;" % (i, ex(f, {p: "a[%d]" % j for j, p in enumerate(ps)})) for (f, ps), i in types.items())}}}return 0;}}
G g[]={{{",".join("{%d,%d,%d,{%s}}" % (t, o, len(i), ",".join(map(str, i))) for t, o, i in rows)}}};
int pi[]={{{",".join(map(str, pi))}}},po[]={{{",".join(map(str, po))}}}; const int NB={len(bits)},NG={len(rows)};
int main(){{std::mt19937_64 r(1);std::vector<u>v(NB),w(NB);std::vector<char>ob(NB),q(NG);std::vector<std::vector<int>>fan(NB);for(int x:po)ob[x]=1;
 for(int k=0;k<NG;k++)for(int j=0;j<g[k].n;j++)if(g[k].i[j]>=0)fan[g[k].i[j]].push_back(k);
 struct F{{int k,p,s;}};std::vector<F>f;for(int k=0;k<NG;k++)for(int p=-1;p<g[k].n;p++)for(int s=0;s<2;s++)f.push_back({{k,p,s}});size_t tot=f.size();
 auto in=[&](std::vector<u>&x,int b){{return b>=0?x[b]:b==-1?~0ULL:0ULL;}};
 for(long b=0;b<{npat}/64&&!f.empty();b++){{for(int x:pi){{u a=r();int m=b%4;v[x]=m==1?a&r():m==2?a|r():a;}}
  for(int k=0;k<NG;k++){{u a[{mx}];for(int j=0;j<g[k].n;j++)a[j]=in(v,g[k].i[j]);v[g[k].o]=ev(g[k].t,a);}} w=v;std::vector<F>left;std::vector<int>ch;
  for(auto&x:f){{bool hit=false;ch.clear();std::vector<int>h;auto push=[&](int n){{for(int k:fan[n])if(!q[k]){{q[k]=1;h.push_back(k);std::push_heap(h.begin(),h.end(),std::greater<int>());}}}};
   u a[{mx}];for(int j=0;j<g[x.k].n;j++)a[j]=in(v,g[x.k].i[j]);u y;if(x.p<0)y=x.s?~0ULL:0;else{{a[x.p]=x.s?~0ULL:0;y=ev(g[x.k].t,a);}}
   int o=g[x.k].o;if(y!=v[o]){{w[o]=y;ch.push_back(o);if(ob[o])hit=true;else push(o);}}
   while(!h.empty()){{std::pop_heap(h.begin(),h.end(),std::greater<int>());int k=h.back();h.pop_back();q[k]=0;if(hit)continue;for(int j=0;j<g[k].n;j++)a[j]=in(w,g[k].i[j]);y=ev(g[k].t,a);o=g[k].o;if(y!=w[o]){{w[o]=y;ch.push_back(o);if(ob[o])hit=true;else push(o);}}}}
   for(int n:ch)w[n]=v[n];if(!hit)left.push_back(x);}} f.swap(left);if(b%16==15)fprintf(stderr,"%ld patterns: %zu of %zu faults left\\n",(b+1)*64,f.size(),tot);}}
 printf("TOTAL %zu\\n",tot);for(auto&x:f)printf("%d %d %d\\n",x.k,x.p,x.s);}}'''
open(out + '/fs.cpp', 'w').write(cpp); subprocess.run(['g++', '-O2', '-w', '-o', out + '/fs', out + '/fs.cpp'], check=True)
r = subprocess.run([out + '/fs'], capture_output=True, text=True, check=True); open(out + '/faultsim.log', 'w').write(r.stderr)
ls = r.stdout.splitlines(); total = int(ls[0].split()[1]); left = [tuple(map(int, x.split())) for x in ls[1:]]
fan = {}
for k, (t, o, i) in enumerate(rows):
    for b in i: fan.setdefault(b, []).append(k)
form = {i: (f, ps) for (f, ps), i in types.items()}; pos = set(po); piset = set(pi); by = {o: k for k, (t, o, i) in enumerate(rows)}
res = dict(testable=0, redundant=0, open=0); names = []
if left:                                          # one combinational output per leftover fault: 1 when good and faulty differ
    v = [f'module good({", ".join("input i%d" % b for b in pi)}'.rstrip() ]; body = []; need = set(); outs = []
    def expr(k, m): f, ps = form[rows[k][0]]; return ex(f, dict(zip(ps, m))).replace('~0ULL', "1'b1").replace('0ULL', "1'b0")
    nm = lambda b: "1'b1" if b == -1 else "1'b0" if b == -2 else ('i%d' if b in piset else 'n%d') % b
    for q, (k, p, s) in enumerate(left):
        cone = {k}; st = [k]
        while st:
            for z in fan.get(rows[st.pop()][1], []):
                if z not in cone: cone.add(z); st.append(z)
        for z in sorted(cone):
            t, o, i = rows[z]; fv = lambda b: f'f{q}_{b}' if b in by and by[b] in cone and by[b] != z else nm(b)
            m = [fv(b) for b in i]; need.update(b for b in i if b in by); need.add(o)
            if z == k:
                m = [nm(b) for b in i]
                if p >= 0: m[p] = f"1'b{s}"
            body.append(f"wire f{q}_{o} = " + (f"1'b{s}" if z == k and p < 0 else expr(z, m)) + ';')
        d = [f'(f{q}_{rows[z][1]} ^ {nm(rows[z][1])})' for z in cone if rows[z][1] in pos]; outs.append(f'assign d{q} = {" | ".join(d) or chr(49) + chr(39) + "b0"};')
    st = list(need); allb = set(need)
    while st:
        for b in rows[by[st.pop()]][2]:
            if b in by and b not in allb: allb.add(b); st.append(b)
    good = [f'wire n{b} = {expr(by[b], [nm(x) for x in rows[by[b]][2]])};' for b in sorted(allb, key=lambda b: by[b])]
    open(out + '/left.v', 'w').write(f'module left({", ".join(["input i%d" % b for b in pi] + ["output d%d" % q for q in range(len(left))])});\n' + '\n'.join(good + body + outs) + '\nendmodule\n')
    subprocess.run(['yosys', '-q', '-p', f'read_verilog {out}/left.v; hierarchy -top left; proc; opt -fast; techmap; opt -fast; aigmap; write_aiger {out}/left.aig'], check=True, capture_output=True)
    open(out + '/left.abc', 'w').write(''.join(f'read {out}/left.aig; cone -O {q}; strash; print_stats; echo @@{q}@@; sat -C 200000\n' for q in range(len(left))))
    t = subprocess.run(['yosys-abc', '-f', out + '/left.abc'], capture_output=True, text=True).stdout; open(out + '/sat.log', 'w').write(t); ans = {}
    for q, part in re.findall(r'@@(\d+)@@(.*?)(?=@@|\Z)', t, re.S): ans[int(q)] = 'redundant' if 'UNSATISFIABLE' in part else 'testable' if 'SATISFIABLE' in part else 'open'
    for q in range(len(left)):
        k = ans.get(q, 'open'); res[k] += 1
        g = gates[left[q][0]]; pn = g[2] if left[q][1] < 0 else list(g[4])[left[q][1]]; names.append(f'{k:10s} stuck-at-{left[q][2]} on {g[0]}/{pn} ({g[1]})')
open(out + '/leftover_faults.txt', 'w').write('\n'.join(sorted(names)) + '\n')
det = total - len(left) + res['testable']
print(f"faults={total}; random={100 * (total - len(left)) / total:.2f}; atpg={100 * det / total:.2f}; test={100 * det / max(1, total - res['redundant']):.2f}; redundant={res['redundant']}; openf={res['open']}; flops={flops}; scan={scan}; clkrst={clkrst}")
