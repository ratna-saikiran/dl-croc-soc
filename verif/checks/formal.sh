#!/bin/bash
# Formal proof: the OBI/AXI bridge obeys both bus protocols for every possible input (SymbiYosys, unbounded where possible)
. "$(dirname "$0")/../lib/common.sh" formal; tool sby yosys python3
F=$VERIF/formal/bridge; R=$ROOT/rtl; W=$OUT/work; mkdir -p "$W"
python3 "$F/gen_stub.py" "$R/user_domain/coral/CoreMiniAxi_small.sv" > "$W/stub.sv"
BRIDGE=${BRIDGE_RTL:-$R/user_domain/coral/coral_npu_obi.sv}; D=${FORMAL_DEPTH:-10}
SV="$R/common_cells/cf_math_pkg.sv $R/obi/obi_pkg.sv $R/croc_pkg.sv $W/stub.sv $BRIDGE $F/bridge_props.sv"
for m in bmc prove cover; do cat > "$W/$m.sby" <<Y
[options]
mode $m
depth $( [ $m = prove ] && echo 2 || echo "$D" )
[engines]
smtbmc yices
[script]
read_slang --top bridge_props -I$R/obi/include -I$R/common_cells/include $SV
hierarchy -check -top bridge_props
proc -noopt
flatten
setundef -undriven -anyseq
prep -top bridge_props
Y
done
modes=${*:-bmc prove cover}
for m in $modes; do ( cd "$W" && timeout "${FORMAL_TIMEOUT:-600}" sby --yosys "yosys -m slang" -f $m.sby > "$OUT/$m.log" 2>&1 ) & done; wait
st() { sed -n 's/.*DONE (\([A-Z]*\).*/\1/p' "$OUT/$1.log" 2>/dev/null | tail -1; }
s=PASS; txt=""
for m in $modes; do r=$(st $m); r=${r:-NORESULT}; txt="$txt $m=$r"; case $m:$r in *:PASS) ;; prove:UNKNOWN) [ $s = PASS ] && s=WARN;; *) s=FAIL;; esac; done
grep -hE 'Assert failed|failed assertion|Unreached cover' "$OUT"/{bmc,prove,cover}.log 2>/dev/null | sort -u | head -8 | tee "$OUT/failed.txt"
result $s "bridge:$txt (bounded depth $D)" $(for m in $modes; do echo $m=$(st $m); done)
