// Self-checking bus-level test for uart_block, usable unchanged on RTL, on the netlist and with SDF delays.
// txd is looped back to rxd: every byte written must come back through the serial line.
`timescale 1ns/1ps
module tb_uart;
  parameter real T = 50.0;
  reg clk = 0, rst_n = 1, req = 0, we = 0; reg [31:0] addr = 0, wdata = 0; reg [3:0] be = 0;
  wire gnt, rvalid, err, irq, txd; wire [31:0] rdata;
  uart_block dut (.clk_i(clk), .rst_ni(rst_n), .req_i(req), .we_i(we), .addr_i(addr), .wdata_i(wdata), .be_i(be),
    .gnt_o(gnt), .rvalid_o(rvalid), .err_o(err), .rdata_o(rdata), .irq_o(irq), .rxd_i(txd), .txd_o(txd));
`ifdef SDF
  initial $sdf_annotate(`SDF, dut);
`endif
`ifdef VCD
  initial begin $dumpfile(`VCD); $dumpvars(0, tb_uart.dut); end
`endif
  always #(T/2) clk = ~clk;
  integer errors = 0, xcount = 0, n = 0, i; reg [7:0] q [0:255]; integer wp = 0, rp = 0; reg [31:0] r; reg [31:0] lfsr = 32'hACE1_1234;
  // inputs change where the block's timing constraints say they do: 15 ns after the clock edge
  task bus(input w, input [2:0] a, input [7:0] d, output [31:0] rd);
    integer guard;
    begin
      @(posedge clk); #(0.3*T); req = 1; we = w; addr = {27'h0, a, 2'b0}; wdata = {4{d}}; be = 4'hf;
      guard = 0; @(negedge clk); while (gnt !== 1 && guard < 50) begin @(negedge clk); guard = guard + 1; end
      @(posedge clk); #(0.3*T); req = 0; we = 0;
      guard = 0; while (rvalid !== 1 && guard < 50) begin @(negedge clk); guard = guard + 1; end
      if (guard >= 50) begin errors = errors + 1; $display("ERROR no response at %0t", $time); end
      rd = rdata; if (w === 0 && ^rdata === 1'bx) begin errors = errors + 1; $display("ERROR X on read data, register %0d at %0t", a, $time); end
    end
  endtask
  always @(negedge clk) if (rst_n && $time > 1000 && (^{gnt, rvalid, err, irq, txd} === 1'bx)) begin xcount = xcount + 1; if (xcount < 5) $display("X on an output at %0t", $time); end
  initial begin
    #(T) rst_n = 0; #(5*T) rst_n = 1; #(0.3*T);
    #1100;
    // scratch-type read/write of LCR and MCR
    bus(1, 3, 8'h13, r); bus(0, 3, 0, r); if (r[7:0] !== 8'h13) begin errors = errors + 1; $display("ERROR LCR %h", r); end
    bus(1, 3, 8'h83, r); bus(1, 0, 8'h02, r); bus(1, 1, 8'h00, r);            // divisor 2, fastest legal
    bus(0, 0, 0, r); if (r[7:0] !== 8'h02) begin errors = errors + 1; $display("ERROR DLL %h", r); end
    bus(1, 3, 8'h1b, r);                                 // 8 bits, even parity
    bus(1, 2, 8'h07, r); bus(1, 1, 8'h01, r);            // FIFOs on, receive interrupt on
    for (n = 0; n < 4; n = n + 1) begin
      for (i = 0; i < 8; i = i + 1) begin
        lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]}; q[wp] = (n == 0) ? (i[0] ? 8'haa : 8'h55) ^ {8{i[1]}} : lfsr[7:0];
        bus(1, 0, q[wp], r); wp = wp + 1;
      end
      for (i = 0; i < 20000 && irq !== 1'b1; i = i + 1) @(negedge clk);
      if (irq !== 1'b1) begin errors = errors + 1; $display("ERROR no interrupt for received data"); end
      for (i = 0; i < 2000 && rp < wp; i = i + 1) begin
        bus(0, 5, 0, r); if (r[4:1] !== 0) begin errors = errors + 1; $display("ERROR line status %h", r); end
        if (r[0] === 1'b1) begin
          bus(0, 0, 0, r); if (r[7:0] !== q[rp]) begin errors = errors + 1; $display("ERROR byte %0d: sent %h got %h", rp, q[rp], r[7:0]); end
          rp = rp + 1;
        end
      end
    end
    if (rp != wp) begin errors = errors + 1; $display("ERROR only %0d of %0d bytes came back", rp, wp); end
    $display("DONE bytes=%0d errors=%0d x_samples=%0d time=%0t", rp, errors, xcount, $time);
    $finish;
  end
  initial begin #(T*400000) $display("DONE timeout errors=1 x_samples=%0d", xcount); $finish; end
endmodule
