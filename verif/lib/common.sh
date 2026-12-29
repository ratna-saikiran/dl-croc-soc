# Shared setup for every check. Source it first: . "$(dirname "$0")/../lib/common.sh" <check name>
set -uo pipefail
CHECK=${1:?check name}
VERIF=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); ROOT=$(dirname "$VERIF")
OUT=${VERIF_OUT:-$VERIF/out}/$CHECK; mkdir -p "$OUT"
rm -f "${OUT:?}/result.json"   # a stale verdict must never survive a crashed run
PDK=${PDK_ROOT:-/foss/pdks}/sky130A
SCL=$PDK/libs.ref/sky130_fd_sc_hd; SRAM=$PDK/libs.ref/sky130_sram_macros
LIB_TT=$SCL/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
JOBS=${JOBS:-4}
# result STATUS "one-line summary" key=value...   STATUS: PASS FAIL WARN BLOCKED
result() { python3 "$VERIF/lib/result.py" "$OUT" "$CHECK" "$@"; }
blocked() { result BLOCKED "$1"; exit 3; }
need() { for f in "$@"; do [ -e "$f" ] || blocked "missing input: $f"; done; }
tool() { for t in "$@"; do command -v "$t" >/dev/null || blocked "tool not found: $t (run through verif/run)"; done; }
clean() { for x in "$@"; do find "${OUT:?}" -maxdepth 1 -type f -name "*.$x" -delete; done; }   # old files of this check only
newest_run() { ls -dt "$1"/runs/*/ 2>/dev/null | head -1; }
step() { ls -d "$RUN"/*-"$1" 2>/dev/null | tail -1; }   # last run of a LibreLane step
