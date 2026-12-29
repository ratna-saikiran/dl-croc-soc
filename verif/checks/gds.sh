#!/bin/bash
# Final GDS integrity: one top cell, no empty references, known layers, on grid, pins labelled, die size, Magic = KLayout (RUN=)
. "$(dirname "$0")/../lib/common.sh" gds; tool klayout sha256sum; . "$VERIF/lib/block.sh"
GDS=${GDS:-$RUN/final/gds/$D.gds}; [ -s "$GDS" ] || blocked "no GDS yet in $RUN/final (layout run not finished)"
A=$RUN/final/mag_gds/$D.magic.gds; B=$RUN/final/klayout_gds/$D.klayout.gds; [ -s "$A" ] || A=$(ls "$RUN"/final/mag_gds/*.gds 2>/dev/null | head -1); [ -s "$B" ] || B=$(ls "$RUN"/final/klayout_gds/*.gds 2>/dev/null | head -1)
rm -f "${OUT:?}/gds.json"; klayout -b -r "$VERIF/lib/gdscheck.py" -rd mode=gds -rd gds="$GDS" -rd top="$D" -rd out="$OUT/gds.json" -rd deffile="$RUN/final/def/$D.def" -rd lyp="$PDK/libs.tech/klayout/tech/sky130A.lyp" ${B:+-rd gds2="$B"} > "$OUT/klayout.log" 2>&1
[ -s "$OUT/gds.json" ] || { result FAIL "GDS script stopped: $(tail -1 "$OUT/klayout.log")"; exit 1; }
eval "$(python3 - "$OUT/gds.json" "$D" "${CHIP:-0}" <<'P'
import json,sys
r=json.load(open(sys.argv[1])); d=sys.argv[2]; bad=[]; warn=[]
if r['tops']!=[d]: bad.append(f"top cells {r['tops']}")
if abs(r['dbu']-.001)>1e-9: bad.append(f"database unit {r['dbu']}")
if r['ghost']: bad.append(f"{len(r['ghost'])} empty cells")
if r['unknown_layers']: warn.append('unknown layers '+' '.join(r['unknown_layers'][:5]))
if r['off_grid_boxes']: bad.append(f"{r['off_grid_boxes']} off-grid shapes")
if r['unlabelled_pins']: bad.append(f"{len(r['unlabelled_pins'])} pins without a label")
if r['die'] and any(abs(a-b)>.01 for a,b in zip(r['die'],r['boundary'])): bad.append(f"boundary {r['boundary']} is not the die {r['die']}")
x=r.get('xor'); 
if x: bad.append(f"Magic and KLayout streams differ on {x}")
if x is None: warn.append('no second GDS to compare')
if sys.argv[3]=='1' and not r['seal_ring']: bad.append('no seal ring')
q=lambda l: '; '.join(l).replace("'",'').replace('"','')
print(f"bad=\"{q(bad)}\"; warn=\"{q(warn)}\"; pins={r['pins']}; seal={'yes' if r['seal_ring'] else 'no'}")
P
)"
s=PASS; [ -n "$warn" ] && s=WARN; [ -n "$bad" ] && s=FAIL
result $s "$D GDS: ${bad:-structure, grid, pins and die size are right}${warn:+ ($warn)}" pins=$pins seal_ring=$seal sha256=$(sha256sum "$GDS" | cut -d' ' -f1) details=$OUT/gds.json gds=$GDS
