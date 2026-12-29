#!/usr/bin/env python3
"""cdc.py <flat netlist.json> <top> <outdir> <allow file> <clock ports,> <asynchronous input ports,>: structural clock and reset domain crossing check.

For every flop: which clock root drives it (through buffers, gates and muxes), and which flops in other
domains reach its D pin. A crossing is:
  synced     one source flop, no logic, and the receiving flop only feeds one more flop of its own domain
  converging several source flops, or logic, before the receiving flop (glitch / incoherence risk)
Handshake protected crossings (two-phase CDC data, gray pointers) look 'converging' to a structural tool;
they belong in the allow file with a reason. Also lists flops without reset and flops whose reset
comes straight from logic."""
import json, sys, re, collections
sys.setrecursionlimit(10**6)
f, top, out, allow = sys.argv[1:5]; clocks, asyncs = (set(x.split(',')) for x in sys.argv[5:7])
mod = json.load(open(f))['modules'][top]
cells, ports, nets = mod['cells'], mod['ports'], mod['netnames']
name = {}
for n, d in nets.items():
    for i, b in enumerate(d['bits']):
        if isinstance(b, int) and (b not in name or (len(n), n) < (len(name[b]), name[b])): name[b] = n if len(d['bits']) == 1 else f'{n}[{i}]'
driver = {}; inport = {}
for p, d in ports.items():
    if d['direction'] == 'input':
        for b in d['bits']: inport[b] = p
isff = lambda c: re.match(r'\$_?(S?DFF|ALDFF|DFFSR|SDFFCE|ADFF)', c['type'].upper()) or re.match(r'\$(a|s|al)?dff', c['type'])
for cn, c in cells.items():
    for p, bs in c['connections'].items():
        if c['port_directions'].get(p) == 'output':
            for b in bs: driver[b] = (cn, c)
def comb_in(c, only=None):
    for p, bs in c['connections'].items():
        if c['port_directions'].get(p) == 'input' and (only is None or p in only):
            for b in bs:
                if isinstance(b, int): yield b
def roots(b, seen=None):
    """clock roots of a net: input ports or flop outputs, walking back through any logic"""
    seen = seen if seen is not None else set(); st = [b]; r = set()
    while st:
        x = st.pop()
        if x in seen or not isinstance(x, int): continue
        seen.add(x)
        if x in inport: r.add(inport[x]); continue
        if x not in driver: r.add('undriven:' + name.get(x, '?')); continue
        cn, c = driver[x]
        if isff(c): r.add('flop:' + name.get(x, cn))
        elif 'sram' in c['type']: r.add('macro:' + cn)
        else:
            clkp = [p for p in ('CLK', 'GATE_CLK') if p in c['connections']] if 'dlclk' in c['type'] else None
            st += list(comb_in(c, clkp))
    return frozenset(r)
ffs = {cn: c for cn, c in cells.items() if isff(c)}
ck = {}; cache = {}
dom = {}
for cn, c in ffs.items():
    p = 'CLK' if 'CLK' in c['connections'] else 'C'
    b = c['connections'][p][0]
    if b not in cache:
        r = roots(b) & clocks   # test mode, gate enables and dividers are not clocks
        cache[b] = '+'.join(sorted(r)) or 'UNKNOWN:' + name.get(b, '?')
    dom[cn] = cache[b]
srcdom = lambda x: 'async:' + inport[x] if x in inport else dom[driver[x][0]]
fan = collections.defaultdict(set)        # net -> consumers
for cn, c in cells.items():
    for b in comb_in(c): fan[b].add(cn)
# Which clock domains can reach each net: one forward pass (bit masks), so cones are only walked where needed
bit = {}
def mask_of(d): return bit.setdefault(d, 1 << len(bit))
reach = {}
def reach_of(b):
    st = [b]
    while st:
        x = st[-1]
        if x in reach or not isinstance(x, int): st.pop(); continue
        if x in inport: reach[x] = mask_of('async:' + inport[x]) if inport[x] in asyncs else 0; st.pop(); continue
        if x not in driver: reach[x] = 0; st.pop(); continue
        cn, c = driver[x]
        if isff(c): reach[x] = mask_of(dom[cn]); st.pop(); continue
        todo = [y for y in comb_in(c) if y not in reach]
        if todo and not (x in busy): busy.add(x); st += todo; continue
        m = 0
        for y in comb_in(c): m |= reach.get(y, 0)     # .get: a combinational loop just closes
        reach[x] = m; st.pop()
    return reach.get(b, 0)
busy = set()
memo = {}
def cone(b):
    """flop/port start points of a net, and whether any logic sits in between"""
    seen = set(); st = [(b, False)]; starts = set(); logic = False
    while st:
        x, l = st.pop()
        if x in seen or not isinstance(x, int): continue
        seen.add(x)
        if x in inport:
            if inport[x] in asyncs: starts.add(('ff', x)); logic |= l
            continue
        if x not in driver: continue
        cn, c = driver[x]
        if isff(c): starts.add(('ff', x)); logic |= l
        else: st += [(y, True) for y in comb_in(c)]
    return starts, logic
rules = []
for l in open(allow):
    l = l.strip()
    if l and not l.startswith('#'):
        rx, why = l.split(None, 1); rules.append((re.compile(rx), why))
ports_async = collections.Counter(); rep = collections.defaultdict(list)
for cn, c in ffs.items():
    Q = [b for b in c['connections']['Q'] if isinstance(b, int)]
    dpins = [b for p in ('D', 'EN', 'E', 'AD', 'AL') for b in c['connections'].get(p, [])]
    for i, b in enumerate(dpins):
        if not isinstance(b, int): continue
        if not reach_of(b) & ~mask_of(dom[cn]): continue
        st, logic = cone(b) if b not in memo else memo[b]; memo[b] = (st, logic)
        other = [x for k, x in st if k == 'ff' and srcdom(x) != dom[cn]]
        if not other: continue
        q = c['connections']['Q'][i] if i < len(c['connections']['Q']) else None
        fo = fan.get(q, set())
        chained = len(fo) == 1 and next(iter(fo)) in ffs and dom[next(iter(fo))] == dom[cn]
        dst = name.get(q, cn); srcs = sorted({name.get(x, '?') for x in other})
        kind = 'synced' if len(st) == 1 and not logic and chained else 'converging' if (len(st) > 1 or logic) else 'single_unsynced'
        why = next((w for r, w in rules if r.search(dst) or any(r.search(s) for s in srcs)), None)
        rep['allowed:' + kind if why and kind != 'synced' else kind].append(
            dict(dst=dst, dst_clk=dom[cn], src_clk=sorted({srcdom(x) for x in other}), srcs=srcs[:6], n_src=len(srcs), reason=why))
noreset = [name.get(c['connections']['Q'][0], cn) for cn, c in ffs.items() if not any(p in c['connections'] for p in ('ARST', 'SRST', 'R', 'S', 'ALOAD', 'CLR', 'SET'))]
rst = collections.Counter(); rcache = {}
rst_logic = set()
for cn, c in ffs.items():
    for p in ('ARST', 'ALOAD', 'CLR', 'R'):
        for b in c['connections'].get(p, [])[:1]:
            if b not in rcache: r = sorted(roots(b)); rcache[b] = '+'.join(r[:6]) + (f' +{len(r)-6} more' if len(r) > 6 else '')
            rst[dom[cn], rcache[b]] += 1
unsafe = rep['converging'] + rep['single_unsynced']
json.dump(dict(domains=collections.Counter(dom.values()), crossings=rep, no_reset=sorted(noreset),
               resets=[dict(clk=k[0], source=k[1], flops=v) for k, v in rst.items()]), open(out + '/cdc.json', 'w'), indent=1)
g = collections.defaultdict(set)
for x in unsafe:
    g[','.join(sorted({re.sub(r'(\[\d+\])+$', '', s) for s in x['srcs']})), ','.join(x['src_clk']), x['dst_clk']].add(x['dst'])
with open(out + '/unsafe.txt', 'w') as o:      # one line per source: that is what a reviewer has to judge
    for (s, sc, dc), d in sorted(g.items(), key=lambda t: -len(t[1])):
        named = sorted(x for x in d if '$auto' not in x) or sorted(d)
        print(f'{s}  [{sc} -> {dc}]  reaches {len(d)} flops, e.g. {", ".join(named[:3])}', file=o)
print(f"unsafe={len(unsafe)}\nunsafe_groups={len(g)}\nsynced={len(rep['synced'])}\nallowed={sum(len(v) for k,v in rep.items() if k.startswith('allowed'))}\ndomains={len(set(dom.values()))}\nnoreset={len(noreset)}", file=open(out + '/cdc.env', 'w'))
for d, n in collections.Counter(dom.values()).most_common(): print(f'{n:7} flop groups on clock {d}')
