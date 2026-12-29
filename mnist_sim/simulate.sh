#!/bin/bash
# simulate.sh <image index>...   needs the Croc+Coral tree in $CROC with the Verilator model built
set -e
H=$(cd "$(dirname "$0")" && pwd); CROC=$(realpath "${CROC:-$H/..}")
mkdir -p "$H/logs"
for i in "$@"; do
  python3 "$H/mkhex.py" $i /tmp/$i.hex
  (cd "$CROC/verilator" && obj_dir_rtl/Vtb_croc_soc +binary=/tmp/$i.hex > "$H/logs/$i.log" 2>&1)
  grep -E "UART\] (digit|cycles|LOGITS|NPU)" "$H/logs/$i.log"
done
