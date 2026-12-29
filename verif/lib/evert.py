#!/usr/bin/env python3
"""evert.py gold.json gate.json <top> <outdir>: match registers by RTL name and cut both designs at them.

Every register becomes an input (its present value, shared by both designs) and up to three outputs (next
value, clock, reset), so sequential equivalence becomes one combinational question per register. A register the
netlist replaced by a constant is assumed to hold that constant and its next value must equal it. A gold
register the netlist no longer has is left completely free: the proof then only succeeds if no value it could
hold ever matters. A register that exists only in the netlist is reported as unmatched."""
import json, sys
gf, tf, top, out = sys.argv[1:5]
G, T = (json.load(open(f))['modules'][top] for f in (gf, tf))
def flops(m): return {n: c for n, c in m['cells'].items() if c['type'].startswith('$_DFF_')}
def aliases(m):
    a = {}
    for n, d in m['netnames'].items():
        if d.get('hide_name'): continue
        for i, b in enumerate(d['bits']): a.setdefault(b if isinstance(b, int) else (n, i, len(d['bits'])), []).append(n if len(d['bits']) == 1 else f'{n}[{i + d.get("offset", 0)}]')
    return a
norm = lambda n: n.replace(' ', '').lstrip('\\')
ga, ta = aliases(G), aliases(T)
bad = [c['type'] for m in (G, T) for c in m['cells'].values() if c['type'].startswith(('$_ALDFF', '$_DLATCH', '$_SR', '$_SDFF', '$_DFFE', '$mem', '$dff', '$adff', '$dlatch'))]
if bad: sys.exit(f'unsupported state element left: {sorted(set(bad))}')
name2bit = {}                                     # every public name in the gate netlist -> net or constant
for n, d in T['netnames'].items():
    if d.get('hide_name'): continue
    for i, b in enumerate(d['bits']): name2bit[norm(n if len(d['bits']) == 1 else f'{n}[{i + d.get("offset", 0)}]')] = b
gff, tff = flops(G), flops(T)
tq = {c['connections']['Q'][0]: n for n, c in tff.items()}
used = {b for c in G['cells'].values() for p, bs in c['connections'].items() if c['port_directions'][p] == 'input' for b in bs} | {b for p in G['ports'].values() if p['direction'] == 'output' for b in p['bits']}
groups, const, unmatched, dropped, removed = {}, [], [], [], []
for n, c in gff.items():
    q = c['connections']['Q'][0]; hits = {name2bit[norm(a)] for a in ga.get(q, []) if norm(a) in name2bit}
    f = [tq[h] for h in hits if h in tq]; k = [h for h in hits if h in ('0', '1')]
    if f: groups.setdefault(f[0], []).append(n)
    elif k: const.append((n, k[0]))
    elif q in used: removed.append((n, ga.get(q, ['?'])[0]))
    else: dropped.append(n)
extra = [n for n in tff if n not in groups]
def port(m, name, d, b): m['ports'][name] = dict(direction=d, bits=[b]); m['netnames'][name] = dict(hide_name=0, bits=[b], attributes={})
def drop(m, n): return m['cells'].pop(n)['connections']
for i, (t, gs) in enumerate(groups.items()):
    tc = T['cells'][t]; ty = tc['type']; c = drop(T, t)
    first = None
    for j, g in enumerate(gs):                    # registers merged by synthesis share one present value
        gt = G['cells'][g]['type']; d = drop(G, g)
        if first is None: first = d['Q'][0]; port(G, f'ffq_{i}', 'input', first)
        else: G['cells'][f'join_{i}_{j}'] = dict(hide_name=0, type='$_BUF_', parameters={}, attributes={}, port_directions={'A': 'input', 'Y': 'output'}, connections={'A': [first], 'Y': d['Q']})
        port(G, f'ffd_{i}_{j}', 'output', d['D'][0]); port(T, f'ffd_{i}_{j}', 'output', c['D'][0])
        port(G, f'ffc_{i}_{j}', 'output', d['C'][0]); port(T, f'ffc_{i}_{j}', 'output', c['C'][0])
        if 'R' in d and 'R' in c: port(G, f'ffr_{i}_{j}', 'output', d['R'][0]); port(T, f'ffr_{i}_{j}', 'output', c['R'][0])
        if gt != ty: unmatched.append((g, f'clock edge or reset value differs: {gt} {ty}'))
    port(T, f'ffq_{i}', 'input', c['Q'][0])
for i, (g, v) in enumerate(const):
    d = drop(G, g); G['cells'][f'const_{i}'] = dict(hide_name=0, type='$_BUF_', parameters={}, attributes={}, port_directions={'A': 'input', 'Y': 'output'}, connections={'A': [v], 'Y': d['Q']})
    port(G, f'ffk_{i}', 'output', d['D'][0]); port(T, f'ffk_{i}', 'output', v)
nets = [b for d in T['netnames'].values() for b in d['bits'] if isinstance(b, int)]; fresh = max(nets) + 1
for i, (g, _) in enumerate(removed):
    d = drop(G, g); port(G, f'fff_{i}', 'input', d['Q'][0]); port(T, f'fff_{i}', 'input', fresh + i)
open(out + '/removed.txt', 'w').writelines(f'{b}\n' for _, b in removed)
for g in dropped: drop(G, g)
for t in extra: unmatched.append((t, 'only in the netlist: ' + ta.get(T['cells'][t]['connections']['Q'][0], ['?'])[0]))
for m, n in ((G, 'gold'), (T, 'gate')): json.dump({'modules': {n: m}}, open(f'{out}/{n}_cut.json', 'w'))
open(out + '/unmatched.txt', 'w').writelines(f'{a}\t{b}\n' for a, b in unmatched)
print(f'compared={sum(map(len, groups.values()))}\nmerged={sum(len(g) - 1 for g in groups.values())}\nconstant={len(const)}\nremoved_and_harmless={len(removed) + len(dropped)}\nunmatched={len(unmatched)}', file=open(out + '/evert.env', 'w'))
