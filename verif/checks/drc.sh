#!/bin/bash
# Design rules on the final GDS with two independent tools: KLayout deck and Magic, plus zero-area shapes (RUN= or GDS= TOP=)
. "$(dirname "$0")/../lib/common.sh" drc; tool klayout magic
if [ -n "${GDS:-}" ]; then TOP=${TOP:?give TOP=<top cell>}; else . "$VERIF/lib/block.sh"; GDS=$RUN/final/gds/$D.gds; TOP=$D; [ -s "$GDS" ] || blocked "no GDS yet in $RUN/final (layout run not finished)"; fi
need "$GDS"; clean st; clean lyrdb; DK=$PDK/libs.tech/klayout/drc; SKIP=${SKIP:-}
kl() { klayout -b -zz -r $DK/sky130A_mr.drc -rd input="$GDS" -rd topcell="$TOP" -rd report="$OUT/klayout.lyrdb" -rd feol=1 -rd beol=1 -rd offgrid=1 -rd seal=1 -rd floating_met=0 -rd threads=${DRC_JOBS:-2} -rd thr=${DRC_JOBS:-2} > "$OUT/klayout.log" 2>&1 && [ -s "$OUT/klayout.lyrdb" ] && grep -c '<item>' "$OUT/klayout.lyrdb" > "$OUT/klayout.st"; [ -s "$OUT/klayout.st" ] || echo ERROR > "$OUT/klayout.st"; }
za() { klayout -b -r $DK/zeroarea.rb.drc -rd input="$GDS" -rd top_cell_name="$TOP" -rd report="$OUT/zeroarea.lyrdb" > "$OUT/zeroarea.log" 2>&1; sed -n 's/^\([0-9]*\) zero-area shapes.*/\1/p' "$OUT/zeroarea.log" > "$OUT/zeroarea.st"; [ -s "$OUT/zeroarea.st" ] || echo ERROR > "$OUT/zeroarea.st"; }
mg() { cat > "$OUT/magic.tcl" <<T
crashbackups disable
locking disable
gds noduplicates true
gds readonly true
gds maskhints true
gds read $GDS
load $TOP
select top cell
drc euclidean on
drc style drc(full)
drc check
drc catchup
set f [open $OUT/magic.rpt w]
set n 0
foreach {why boxes} [drc listall why] { puts \$f "[llength \$boxes] \$why"; foreach b [lrange \$boxes 0 19] { puts \$f "    \$b" }; incr n [llength \$boxes] }
puts \$f "TOTAL \$n"
close \$f
quit -noprompt
T
  magic -dnull -noconsole -rcfile $PDK/libs.tech/magic/sky130A.magicrc "$OUT/magic.tcl" > "$OUT/magic.log" 2>&1 < /dev/null; sed -n 's/^TOTAL //p' "$OUT/magic.rpt" > "$OUT/magic.st" 2>/dev/null; [ -s "$OUT/magic.st" ] || echo ERROR > "$OUT/magic.st"; }
rm -f "${OUT:?}/magic.rpt"; echo skipped | tee "$OUT/klayout.st" "$OUT/magic.st" "$OUT/zeroarea.st" > /dev/null
for x in klayout:kl magic:mg zeroarea:za; do case " $SKIP " in *" ${x%%:*} "*) ;; *) : > "$OUT/${x%%:*}.st"; ${x##*:} & ;; esac; done; wait
k=$(cat "$OUT/klayout.st"); m=$(cat "$OUT/magic.st"); z=$(cat "$OUT/zeroarea.st")
[ -s "$OUT/klayout.lyrdb" ] && python3 - "$OUT/klayout.lyrdb" > "$OUT/klayout_rules.txt" <<'P'
import collections,re,sys
t=open(sys.argv[1]).read(); d=dict(re.findall(r"<name>'?([^<']+)'?</name>\s*<description>([^<]*)",t))
for r,n in collections.Counter(re.findall(r"<category>'?([^<']+)'?</category>",t)).most_common(): print(n,r,d.get(r,''))
P
s=PASS; for x in $k $m $z; do case $x in 0) ;; skipped) [ $s = PASS ] && s=WARN;; *) s=FAIL;; esac; done
result $s "$TOP: KLayout $k, Magic $m, zero-area $z design-rule errors" klayout=$k magic=$m zero_area=$z by_rule="$OUT/klayout_rules.txt $OUT/magic.rpt" gds=$GDS
