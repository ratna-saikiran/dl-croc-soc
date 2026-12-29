// Sky130 implementation of tc_sram_impl for Croc.
// 512x32, 1 port, latency 1  -> OpenRAM sky130_sram_2kbyte_1rw1r_32x512_8 (port 1 unused)
// Anything else falls back to a flip-flop array (only for small memories).
module tc_sram_impl #(
  parameter int unsigned NumWords     = 32'd1024,
  parameter int unsigned DataWidth    = 32'd128,
  parameter int unsigned ByteWidth    = 32'd8,
  parameter int unsigned NumPorts     = 32'd2,
  parameter int unsigned Latency      = 32'd1,
  parameter              SimInit      = "none",
  parameter bit          PrintSimCfg  = 1'b0,
  parameter              ImplKey      = "none",
  parameter type         impl_in_t    = logic,
  parameter type         impl_out_t   = logic,
  parameter impl_out_t   ImplOutSim   = '0,
  parameter int unsigned AddrWidth = (NumWords > 32'd1) ? $clog2(NumWords) : 32'd1,
  parameter int unsigned BeWidth   = (DataWidth + ByteWidth - 32'd1) / ByteWidth,
  parameter type         addr_t    = logic [AddrWidth-1:0],
  parameter type         data_t    = logic [DataWidth-1:0],
  parameter type         be_t      = logic [BeWidth-1:0]
) (
  input  logic                 clk_i,
  input  logic                 rst_ni,
  input  impl_in_t             impl_i,
  output impl_out_t            impl_o,
  input  logic  [NumPorts-1:0] req_i,
  input  logic  [NumPorts-1:0] we_i,
  input  addr_t [NumPorts-1:0] addr_i,
  input  data_t [NumPorts-1:0] wdata_i,
  input  be_t   [NumPorts-1:0] be_i,
  output data_t [NumPorts-1:0] rdata_o
);
  assign impl_o = ImplOutSim;

  if (`ifdef SKY130_FF_SRAM 0 && `endif NumWords == 512 && DataWidth == 32 && ByteWidth == 8 && NumPorts == 1 && Latency == 1)
  begin : gen_512x32
    logic [31:0] dout1_unused;
    sky130_sram_2kbyte_1rw1r_32x512_8 i_cut (
      .clk0   ( clk_i          ),
      .csb0   ( ~req_i[0]      ),
      .web0   ( ~we_i[0]       ),
      .wmask0 ( be_i[0]        ),
      .addr0  ( addr_i[0][8:0] ),
      .din0   ( wdata_i[0]     ),
      .dout0  ( rdata_o[0]     ),
      .clk1   ( 1'b0           ),
      .csb1   ( 1'b1           ),
      .addr1  ( 9'd0           ),
      .dout1  ( dout1_unused   )
    );
  end else begin : gen_ff
    // generic flip-flop fallback
    tc_sram #(
      .NumWords(NumWords), .DataWidth(DataWidth), .ByteWidth(ByteWidth),
      .NumPorts(NumPorts), .Latency(Latency), .SimInit(SimInit), .PrintSimCfg(PrintSimCfg)
    ) i_ff_sram (
      .clk_i, .rst_ni, .req_i, .we_i, .addr_i, .wdata_i, .be_i, .rdata_o
    );
  end
endmodule
