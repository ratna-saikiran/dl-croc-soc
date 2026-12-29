// The sky130_fd_sc_hd vendor models are built on user defined primitives, which Yosys (and Verilator, in
// part) cannot read. These modules describe the same primitives as ordinary logic; port order must match
// primitives.v because the vendor models connect them by position. checks/cellmodels.sh proves they agree.
// SET and RESET active together is not modelled (no cell in this design has both). The clock pin is
// named CLK_N, yet the vendor table clocks it on the rising edge
module sky130_fd_sc_hd__udp_dff$NSR (output reg Q, input SET, RESET, CLK_N, D);
  always @(posedge CLK_N or posedge SET or posedge RESET) if (SET) Q <= 1'b1; else if (RESET) Q <= 1'b0; else Q <= D;
endmodule
module sky130_fd_sc_hd__udp_dff$P (output reg Q, input D, CLK);
  always @(posedge CLK) Q <= D;
endmodule
module sky130_fd_sc_hd__udp_dff$PR (output reg Q, input D, CLK, RESET);
  always @(posedge CLK or posedge RESET) if (RESET) Q <= 1'b0; else Q <= D;
endmodule
module sky130_fd_sc_hd__udp_dff$PS (output reg Q, input D, CLK, SET);
  always @(posedge CLK or posedge SET) if (SET) Q <= 1'b1; else Q <= D;
endmodule
module sky130_fd_sc_hd__udp_dlatch$P (output reg Q, input D, GATE);
  always @* if (GATE) Q = D;
endmodule
module sky130_fd_sc_hd__udp_dlatch$lP (output reg Q, input D, GATE);
  always @* if (GATE) Q = D;
endmodule
module sky130_fd_sc_hd__udp_dlatch$PR (output reg Q, input D, GATE, RESET);
  always @* if (RESET) Q = 1'b0; else if (GATE) Q = D;
endmodule
module sky130_fd_sc_hd__udp_mux_2to1 (output X, input A0, A1, S);
  assign X = S ? A1 : A0;
endmodule
module sky130_fd_sc_hd__udp_mux_2to1_N (output Y, input A0, A1, S);
  assign Y = ~(S ? A1 : A0);
endmodule
module sky130_fd_sc_hd__udp_mux_4to2 (output X, input A0, A1, A2, A3, S0, S1);
  assign X = S1 ? (S0 ? A3 : A2) : (S0 ? A1 : A0);
endmodule
