// Sky130 implementation of the Coral NPU "Sram" leaf (128-bit word, 16 byte lanes,
// 1-cycle read latency, rdata held until the next read).
//   NUM_ENTRIES 512 (ITCM 8 KB)    -> 4x sky130_sram_2kbyte_1rw1r_32x512_8
//   NUM_ENTRIES 128 (DTCM 2 KB/bank) -> 4x sky130_sram_1kbyte_1rw1r_32x256_8 (upper half unused)
// OpenRAM outputs go X after any access and only refresh on reads, so a small
// hold register keeps rdata stable across writes/idle cycles like the RTL model.
module Sram #(
  parameter NUM_ENTRIES      = 128,
  parameter GLOBAL_BASE_ADDR = 0
) (
  input                            clock,
  input                            enable,
  input                            write,
  input  [$clog2(NUM_ENTRIES)-1:0] addr,
  input  [                  127:0] wdata,
  input  [                   15:0] wmask,
  output [                  127:0] rdata,
  output                           rvalid
);
  reg rvalid_q, rd_q;
  reg  [127:0] hold_q;
  wire [127:0] dout;
  always @(posedge clock) begin
    rvalid_q <= enable;
    rd_q     <= enable & ~write;
    if (rd_q) hold_q <= dout;
  end
  assign rvalid = rvalid_q;
  assign rdata  = rd_q ? dout : hold_q;

  genvar i;
  generate
    if (NUM_ENTRIES == 512) begin : gen_512
      for (i = 0; i < 4; i = i + 1) begin : gen_lane
        wire [31:0] unused1;
        sky130_sram_2kbyte_1rw1r_32x512_8 i_cut (
          .clk0(clock), .csb0(~enable), .web0(~write), .wmask0(wmask[4*i+:4]),
          .addr0(addr), .din0(wdata[32*i+:32]), .dout0(dout[32*i+:32]),
          .clk1(1'b0), .csb1(1'b1), .addr1(9'd0), .dout1(unused1)
        );
      end
    end else if (NUM_ENTRIES <= 256) begin : gen_256
      wire [7:0] a8 = addr;  // zero-extended
      for (i = 0; i < 4; i = i + 1) begin : gen_lane
        wire [31:0] unused1;
        sky130_sram_1kbyte_1rw1r_32x256_8 i_cut (
          .clk0(clock), .csb0(~enable), .web0(~write), .wmask0(wmask[4*i+:4]),
          .addr0(a8), .din0(wdata[32*i+:32]), .dout0(dout[32*i+:32]),
          .clk1(1'b0), .csb1(1'b1), .addr1(8'd0), .dout1(unused1)
        );
      end
    end else begin : gen_unsupported
      initial $fatal(1, "Sram: unsupported NUM_ENTRIES %0d", NUM_ENTRIES);
    end
  endgenerate
endmodule
