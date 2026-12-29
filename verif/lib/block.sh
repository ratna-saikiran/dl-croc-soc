# Which layout run to check. RUN=<LibreLane run directory>; default is the newest run of the UART reference block.
BLK=${BLK:-$VERIF/blocks/uart}; RUN=${RUN:-$(newest_run "$BLK")}; RUN=${RUN%/}; need "$RUN/resolved.json"
RJ=$OUT/run_config.json; python3 "$VERIF/lib/runcfg.py" "$RUN/resolved.json" "$ROOT" "$RJ"; export RJ
D=$(python3 -c "import json;print(json.load(open('$RJ'))['DESIGN_NAME'])")
cfg() { python3 -c "import json;v=json.load(open('$RJ')).get('$1');print(' '.join(map(str,v)) if isinstance(v,list) else '' if v is None else v)"; }
VDD=$(cfg VDD_NETS | awk '{print $1}'); GND=$(cfg GND_NETS | awk '{print $1}'); VDD=${VDD:-VPWR}; GND=${GND:-VGND}
# timing models of hard macros used by the run, per corner name; macros often exist for one corner only
macro_libs() { python3 - "$RJ" "$1" <<'P'
import fnmatch,json,sys
c=json.load(open(sys.argv[1])); out=[]
for n,m in (c.get('MACROS') or {}).items():
    for pat,fs in (m.get('lib') or {}).items():
        if fnmatch.fnmatch(sys.argv[2],pat): out+=fs if isinstance(fs,list) else [fs]
out+=c.get('EXTRA_LIBS') or []; print(*out)
P
}
MACROS=$(python3 -c "import json;print(*(json.load(open('$RJ')).get('MACROS') or {}))")
