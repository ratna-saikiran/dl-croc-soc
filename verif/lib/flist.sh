# Sky130 view of the whole SoC (Croc + scalar Coral NPU), as fed to synthesis. Sets SOC_FILES, SOC_DEFS.
cd "$ROOT/sky130"
SOC_FILES=$(grep -v '^$' croc_sky130.flist | sed 's#^../rtl/user_domain.sv#../sky130/coral_sram_sky130.sv ../rtl/user_domain/coral/CoreMiniAxi_small.sv ../rtl/user_domain/coral/coral_npu_obi.sv ../rtl/user_domain.sv#' | tr '\n' ' ')
SOC_DEFS="-DTARGET_ASIC -DTARGET_FLIST -DTARGET_SKY130 -DTARGET_RTL -DTARGET_SYNTHESIS -DSYNTHESIS=1 -DCOMMON_CELLS_ASSERTS_OFF=1 -DUSE_GENERIC"
SOC_TOP=croc_soc
