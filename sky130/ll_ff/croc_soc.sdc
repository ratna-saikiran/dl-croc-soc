# Croc SoC core on sky130_fd_sc_hd (no pad ring). 40 MHz system clock to start.
set TCK_SYS 25.0
set TCK_JTG 50.0
set TCK_RTC 100.0
create_clock -name clk_sys -period $TCK_SYS [get_ports clk_i]
create_clock -name clk_jtg -period $TCK_JTG [get_ports jtag_tck_i]
create_clock -name clk_rtc -period $TCK_RTC [get_ports ref_clk_i]
set_clock_groups -asynchronous -group {clk_rtc} -group {clk_jtg} -group {clk_sys}
set_clock_uncertainty 0.25 [all_clocks]
set_clock_transition  0.15 [all_clocks]
set_driving_cell -lib_cell sky130_fd_sc_hd__inv_2 -pin Y [all_inputs]
set_load 0.05 [all_outputs]
set_max_fanout 16 [current_design]

set_false_path -from [get_ports {rst_ni testmode_i jtag_trst_ni}]
set_input_delay  -clock clk_jtg [expr $TCK_JTG*0.3] [get_ports {jtag_tdi_i jtag_tms_i}]
set_output_delay -clock clk_jtg [expr $TCK_JTG*0.2] [get_ports jtag_tdo_o]
set_input_delay  -clock clk_sys [expr $TCK_SYS*0.3] [get_ports {gpio_i* uart_rx_i}]
set_output_delay -clock clk_sys [expr $TCK_SYS*0.3] [get_ports {gpio_o* gpio_out_en_o* uart_tx_o status_o}]
