// Replacement for the Coral NPU "Sram" leaf (128-bit word, byte mask, 1-cycle read).
// Behaviour matches the generator's SYNTHESIS fallback: rdata = mem[raddr_q],
// raddr is captured on reads only, rvalid = enable delayed by one cycle.
// Sky130 macro mapping is added in sky130/coral_sram_sky130.sv for the ASIC flow.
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
  localparam ADDR_WIDTH = $clog2(NUM_ENTRIES);
  reg rvalid_reg;
  always @(posedge clock) rvalid_reg <= enable;
  assign rvalid = rvalid_reg;

  reg [127:0] mem [0:NUM_ENTRIES-1];
  reg [ADDR_WIDTH-1:0] raddr;
  assign rdata = mem[raddr];

  always @(posedge clock) begin
    for (int i = 0; i < 16; i++) begin
      if (enable & write & wmask[i]) mem[addr][i*8+:8] <= wdata[8*i+:8];
    end
    if (enable & ~write) raddr <= addr;
  end
endmodule
