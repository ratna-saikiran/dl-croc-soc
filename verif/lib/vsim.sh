# vsim_build <objdir> <extra verilator flags...>: (re)build the SoC model when missing or older than the RTL.
stale() { [ ! -x "$1" ] || [ -n "$(find "$ROOT/rtl" -name '*.sv' -newer "$1" -print -quit)" ]; }
vsim_build() {
  local d=$1; shift
  [ -f croc_rtl.f ] || CROC_SKIP_TECH_SETUP=1 ./run_verilator.sh --flist-rtl > "$OUT/flist.log" 2>&1
  need croc_rtl.f
  if [ -f "$ROOT/rtl/user_domain/coral/coral_npu_obi.sv" ] && ! grep -q coral_npu_obi.sv croc_rtl.f; then
    blocked "verilator/croc_rtl.f has no NPU files: restore Bender.yml from git, delete croc_rtl.f and run again"; fi
  if stale "$d/Vtb_croc_soc"; then
    verilator -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK --binary -j "$JOBS" --timing --unroll-count 1 --unroll-stmts 1 \
      -O3 --top tb_croc_soc --Mdir "$d" -f croc_rtl.f "$@" > "$OUT/build.log" 2>&1
  fi
  stale "$d/Vtb_croc_soc" && { result FAIL "simulation model did not build, see build.log"; exit 1; }
}
# all sw/test programs except those in sim_skip.txt, unless tests are named
tests_or_all() { [ $# -gt 0 ] && echo "$@" || (cd "$ROOT/sw/test"; ls *.c | sed 's/\.c//' | grep -vxF "$(grep -v '^#' "$VERIF/sim_skip.txt" | awk '{print $1}')" | tr '\n' ' '); }
skips() { grep -v '^#' "$VERIF/sim_skip.txt" | awk '{print $1}' | tr '\n' ' '; }
