#!/bin/bash
# Metal, poly and diffusion density in 700 um windows stepped by 70 um, against the Sky130 limits (RUN= or GDS= TOP=)
. "$(dirname "$0")/../lib/common.sh" density; tool klayout
if [ -n "${GDS:-}" ]; then TOP=${TOP:?give TOP=<top cell>}; else . "$VERIF/lib/block.sh"; GDS=$RUN/final/gds/$D.gds; TOP=$D; [ -s "$GDS" ] || blocked "no GDS yet in $RUN/final (layout run not finished)"; fi
need "$GDS"; rm -f "${OUT:?}/density.json"
klayout -b -r "$VERIF/lib/gdscheck.py" -rd mode=density -rd gds="$GDS" -rd top="$TOP" -rd out="$OUT/density.json" -rd threads="$JOBS" > "$OUT/klayout.log" 2>&1
[ -s "$OUT/density.json" ] || { result FAIL "density script stopped: $(tail -1 "$OUT/klayout.log")"; exit 1; }
eval "$(python3 - "$OUT/density.json" "$OUT/table.txt" <<'P'
import json,sys
d=json.load(open(sys.argv[1])); o=open(sys.argv[2],'w'); bad=[]
print('%-10s %8s %8s %14s %6s %6s'%('layer','min','max','limits','low','high'),file=o)
for n,v in d['layers'].items():
    print('%-10s %7.1f%% %7.1f%% %14s %6d %6d'%(n,100*v['min'][0],100*v['max'][0],'-'.join('%d%%'%(100*x) if x else '' for x in v['limits']),v['low'],v['high']),file=o)
    if v['low'] or v['high']: bad.append(n)
print(f"bad='{','.join(bad)}'; win={d['windows']}; W={d['width']:.0f}; H={d['height']:.0f}; small={int(min(d['width'],d['height'])<700)}")
P
)"; cat "$OUT/table.txt"
s=PASS; txt="all layers inside the limits"; [ -n "$bad" ] && { s=FAIL; txt="outside the limits: $bad (fill cells are added at chip level)"; }
[ "$small" = 1 ] && [ $s = FAIL ] && { s=WARN; txt="$txt; block is smaller than one 700 um window, so this is a preview for the chip"; }
result $s "$TOP density in $win windows: $txt" windows=$win size_um=${W}x$H layers_out_of_range=${bad:-none} table=$OUT/table.txt gds=$GDS
