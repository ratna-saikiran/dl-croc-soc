# Run by KLayout: klayout -b -r gdscheck.py -rd mode=density|gds -rd gds=.. -rd top=.. -rd out=.. [-rd gds2=.. -rd deffile=.. -rd lyp=.. -rd threads=..]
import json, re, pya
g = globals(); thr = int(g.get('threads', 2)); res = {}
def load(p):
    ly = pya.Layout(); ly.read(p); return ly
def tiles(ly, cell, layers, box, step):
    """area of the merged union of layers in each step x step tile, as a matrix [ix][iy] of um2"""
    tp = pya.TilingProcessor(); tp.dbu = ly.dbu; tp.threads = thr; tp.tile_size(step, step); tp.tile_origin(box.left * ly.dbu, box.bottom * ly.dbu)
    nx = -(-box.width() * ly.dbu // step); ny = -(-box.height() * ly.dbu // step); tp.tiles(int(nx), int(ny)); acc = [[0.0] * int(ny) for _ in range(int(nx))]
    class R(pya.TileOutputReceiver):
        def put(self, ix, iy, tile, obj, dbu, clip): acc[ix][iy] = obj * dbu * dbu
    r = R(); tp.output('a', r); names = []
    for i, (l, d) in enumerate(layers):
        k = ly.find_layer(l, d)
        if k is not None: tp.input(f'l{i}', cell.begin_shapes_rec(k)); names.append(f'l{i}')
    if not names: return acc
    tp.queue('_output(a, ((%s) & _tile).merged.area, false)' % ' + '.join(names)); tp.execute('density'); return acc
ly = load(gds); cell = ly.cell(top); pr = ly.find_layer(235, 4)
if cell is None: raise SystemExit(f'top cell {top} not in {gds}: {[c.name for c in ly.top_cells()]}')
box = cell.bbox_per_layer(pr) if pr is not None and not cell.bbox_per_layer(pr).empty() else cell.bbox()
if mode == 'density':
    L = dict(diffusion=([(65, 20), (65, 44), (23, 28)], .33, .57), poly=([(66, 20), (28, 28)], None, None), li1=([(67, 20), (56, 28)], .35, .60), met1=([(68, 20), (36, 28)], .35, .60),
             met2=([(69, 20), (41, 28)], .35, .60), met3=([(70, 20), (34, 28)], .35, .60), met4=([(71, 20), (51, 28)], .35, .60), met5=([(72, 20), (59, 28)], .45, .76))
    W = box.width() * ly.dbu; H = box.height() * ly.dbu; res = dict(width=W, height=H, layers={}, windows=0)
    for n, (ls, lo, hi) in L.items():
        a = tiles(ly, cell, ls, box, 70.0); nx, ny = len(a), len(a[0]); v = []
        for x in range(max(1, nx - 9)):
            for y in range(max(1, ny - 9)):
                s = sum(a[i][j] for i in range(x, min(nx, x + 10)) for j in range(y, min(ny, y + 10))); w = min(700.0, W - 70.0 * x); h = min(700.0, H - 70.0 * y); v.append((s / (w * h), 70 * x, 70 * y))
        res['windows'] = len(v); low = sum(lo is not None and d < lo for d, *_ in v); high = sum(hi is not None and d > hi for d, *_ in v)
        res['layers'][n] = dict(min=min(v), max=max(v), low=low, high=high, limits=[lo, hi])
else:
    res['tops'] = [c.name for c in ly.top_cells()]; res['dbu'] = ly.dbu
    res['ghost'] = [c.name for c in ly.each_cell() if c.is_ghost_cell() or (c.is_empty() and not c.is_top())]
    known = {tuple(map(int, m)) for m in re.findall(r'<source>[^<]*?(\d+)/(\d+)(?:@\d+)?</source>', open(lyp).read())}
    res['unknown_layers'] = [f'{i.layer}/{i.datatype}' for i in ly.layer_infos() if (i.layer, i.datatype) not in known]
    bb = cell.bbox(); res['bbox'] = [x * ly.dbu for x in (bb.left, bb.bottom, bb.right, bb.top)]; res['boundary'] = [x * ly.dbu for x in (box.left, box.bottom, box.right, box.top)]
    grid = round(0.005 / ly.dbu); off = 0
    for li in ly.layer_indexes():
        if ly.get_info(li).datatype in (20, 44): off += sum(1 for s in cell.shapes(li).each() if s.is_box() and any(v % grid for v in (s.box.left, s.box.bottom, s.box.right, s.box.top)))
    res['off_grid_boxes'] = off
    t = {s.text.string for li in ly.layer_indexes() for s in cell.shapes(li).each() if s.is_text()}
    d = open(deffile).read() if g.get('deffile') else ''; m = re.search(r'DIEAREA \( (-?\d+) (-?\d+) \) \( (-?\d+) (-?\d+) \)', d); u = re.search(r'UNITS DISTANCE MICRONS (\d+)', d)
    res['die'] = [int(x) / int(u[1]) for x in m.groups()] if m else None
    pins = [x.replace('\\', '') for x in re.findall(r'^\s*- (\S+) \+ NET', d, re.M)]; res['pins'] = len(pins); res['unlabelled_pins'] = [p for p in pins if p not in t]
    res['seal_ring'] = ly.find_layer(81, 1) is not None and not cell.bbox_per_layer(ly.find_layer(81, 1)).empty()
    if g.get('gds2'):
        l2 = load(gds2); c2 = l2.cell(top); x = {}
        for i in {(i.layer, i.datatype) for q in (ly, l2) for i in q.layer_infos() if i.datatype in (20, 44)}:
            r = [pya.Region(c.begin_shapes_rec(k)) if (k := q.find_layer(*i)) is not None else pya.Region() for q, c in ((ly, cell), (l2, c2))]; n = (r[0] ^ r[1]).count()
            if n: x['%d/%d' % i] = n
        res['xor'] = x
json.dump(res, open(out, 'w'), indent=1)
