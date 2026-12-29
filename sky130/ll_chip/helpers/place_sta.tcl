# usage: openroad -exit place_sta.tcl  with env ODB, SDC, CORNER (ss|ff|tt), PROP (0 ideal / 1 propagated clocks)
set P /foss/pdks/sky130A/libs.ref
array set L {ss sky130_fd_sc_hd__ss_100C_1v60 ff sky130_fd_sc_hd__ff_n40C_1v95 tt sky130_fd_sc_hd__tt_025C_1v80}
read_liberty $P/sky130_fd_sc_hd/lib/$L($::env(CORNER)).lib
read_liberty $P/sky130_sram_macros/lib/sky130_sram_1kbyte_1rw1r_32x256_8_TT_1p8V_25C.lib
read_liberty $P/sky130_sram_macros/lib/sky130_sram_2kbyte_1rw1r_32x512_8_TT_1p8V_25C.lib
read_db $::env(ODB)
read_sdc $::env(SDC)
if {$::env(PROP)} { set_propagated_clock [all_clocks] }
set_wire_rc -signal -layer met2
set_wire_rc -clock -layer met4
estimate_parasitics -placement
puts "@WNS_setup [sta::worst_slack -max]"
puts "@TNS_setup [sta::total_negative_slack -max]"
puts "@WNS_hold [sta::worst_slack -min]"
puts "@TNS_hold [sta::total_negative_slack -min]"
puts "@VIOL_setup [sta::endpoint_violation_count max]"
report_checks -path_delay max -group_path_count 1 -fields {fanout cap slew nets} -digits 3
set n [get_nets -hierarchical *core.score._mlu_io_rd_valid]
if {[llength $n]} { puts "@SCOREBOARD"; report_checks -path_delay max -through $n -digits 3 } else { puts "@SCOREBOARD net not found" }
puts "@END"
