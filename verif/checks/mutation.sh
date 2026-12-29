#!/bin/bash
# Checker quality: plant N small bugs in the bridge and count how many the formal properties catch; arg: N
. "$(dirname "$0")/../lib/common.sh" mutation; tool sby yosys; need "$VERIF/out/formal/work/stub.sv"
N=${1:-40}; F=$VERIF/formal/bridge; R=$ROOT/rtl; W=$OUT/work; mkdir -p "$W"; cd "$W" || exit 1
SV="$R/common_cells/cf_math_pkg.sv $R/obi/obi_pkg.sv $R/croc_pkg.sv $VERIF/out/formal/work/stub.sv $R/user_domain/coral/coral_npu_obi.sv $F/bridge_props.sv"
yosys -m slang -q -p "read_slang --top bridge_props -I$R/obi/include -I$R/common_cells/include $SV; hierarchy -check -top bridge_props; proc -noopt; flatten; setundef -undriven -anyseq; prep -top bridge_props; write_rtlil base.il; mutate -list $((N*4)) -seed ${SEED:-1} -o all.txt" > list.log 2>&1 || { result FAIL "could not make mutants, see work/list.log"; exit 1; }
grep 'src [^ ]*coral_npu_obi.sv' all.txt | head -n "$N" > list.txt   # only bugs in the design itself
cat > one.sh <<'S'
i=$1; m=$(sed -n "${i}p" list.txt)
printf '[options]\nmode bmc\ndepth 12\nexpect pass,fail\n[engines]\nsmtbmc yices\n[script]\nread_rtlil base.il\n%s\nprep -top bridge_props\n[files]\nbase.il\n' "$m" > m$i.sby
timeout 120 sby -f m$i.sby > m$i.log 2>&1
r=$(sed -n 's/.*DONE (\([A-Z]*\).*/\1/p' m$i.log | tail -1); echo "${r:-NORESULT} $i $m"
S
seq 1 $(wc -l < list.txt) | xargs -P "$JOBS" -I{} bash one.sh {} > "$OUT/mutants.txt"
# Second stage: a bug the bounded search misses may only show after more cycles (a long burst). The proof without a cycle
# limit passes on the real design, so a survivor that breaks it is caught too; one that still passes changes nothing we check.
cat > two.sh <<'S'
i=$1; sed -e 's/^mode bmc/mode prove/; s/^depth .*/depth 2/; s/^expect .*/expect pass,fail,unknown/' m$i.sby > p$i.sby
timeout 120 sby -f p$i.sby > p$i.log 2>&1
r=$(sed -n 's/.*DONE (\([A-Z]*\).*/\1/p' p$i.log | tail -1)
case $r in FAIL|UNKNOWN) echo "FAIL $i (unbounded proof) $(sed -n "${i}p" list.txt)";; *) echo "${r:-NORESULT} $i $(sed -n "${i}p" list.txt)";; esac
S
awk '$1=="PASS"{print $2}' "$OUT/mutants.txt" | xargs -r -P "$JOBS" -I{} bash two.sh {} > "$OUT/stage2.txt"
{ grep -v '^PASS' "$OUT/mutants.txt"; cat "$OUT/stage2.txt"; } > "$OUT/mutants.new"; mv "$OUT/mutants.new" "$OUT/mutants.txt"
k=$(grep -c '^FAIL' "$OUT/mutants.txt"); l=$(grep -c '^PASS' "$OUT/mutants.txt"); e=$(grep -vcE '^(FAIL|PASS)' "$OUT/mutants.txt")
grep '^PASS' "$OUT/mutants.txt" | sed 's/.*-src \([^ ]*\).*/\1/' | sort | uniq -c > "$OUT/survivors_by_line.txt"
s=PASS; [ $((k*100)) -lt $(((k+l)*${MUT_MIN:-60})) ] && s=WARN; [ "$k" = 0 ] && s=FAIL
result $s "$k of $((k+l)) planted bugs caught; $l survive and show what is not being checked" caught=$k survived=$l no_result=$e
