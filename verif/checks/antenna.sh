#!/bin/bash
# Antenna rule (charge collected by long wires during manufacture) with two tools: OpenROAD on the database, Magic on the GDS (RUN=)
. "$(dirname "$0")/../lib/common.sh" antenna; tool openroad magic; . "$VERIF/lib/block.sh"
ODB=${ODB:-$RUN/final/odb/$D.odb}; GDS=${GDS:-$RUN/final/gds/$D.gds}; [ -s "$ODB" ] || blocked "no routed layout yet in $RUN/final"; clean st; mkdir -p "$OUT/work"
ro() { printf 'read_db %s\ncheck_antennas -report_file %s\nputs "@END"\n' "$ODB" "$OUT/openroad.rpt" > "$OUT/o.tcl"; openroad -exit -no_splash "$OUT/o.tcl" > "$OUT/openroad.log" 2>&1; sed -nE 's/.*Found ([0-9]+) net violations.*/\1/p' "$OUT/openroad.log" | tail -1 > "$OUT/openroad.st"; [ -s "$OUT/openroad.st" ] || echo ERROR > "$OUT/openroad.st"; }
mg() { cat > "$OUT/m.tcl" <<T
crashbackups disable
drc off
gds read $GDS
load ${D_TOP:-$D} -dereference
select top cell
expand
cd $OUT/work
extract do local
extract no all
extract
antennacheck debug
antennacheck
set f [open $OUT/magic.txt w]; puts \$f [feedback why]; puts \$f "COUNT [feedback count]"; close \$f
quit -noprompt
T
  rm -f "${OUT:?}/magic.txt"; magic -dnull -noconsole -rcfile $PDK/libs.tech/magic/sky130A.magicrc "$OUT/m.tcl" > "$OUT/magic.log" 2>&1 < /dev/null; grep -ciE 'antenna (violation|error)' "$OUT/magic.log" > "$OUT/magic.st"; grep -q COUNT "$OUT/magic.txt" 2>/dev/null || echo ERROR > "$OUT/magic.st"; }
ro & if [ -s "$GDS" ]; then mg & else echo ERROR > "$OUT/magic.st"; fi; wait
o=$(cat "$OUT/openroad.st"); m=$(cat "$OUT/magic.st"); s=PASS; [ "$o" = 0 ] && [ "$m" = 0 ] || s=FAIL
result $s "$D antenna rule: OpenROAD $o nets, Magic $m violations" openroad=$o magic=$m report=$OUT/openroad.rpt run=$RUN
