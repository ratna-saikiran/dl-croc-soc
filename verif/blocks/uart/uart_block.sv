// Croc's OBI UART with flat ports: a small, real block of this SoC used to try the
// layout, sign-off and gate-level checks end to end in minutes instead of days.
module uart_block import croc_pkg::*; (
  input  logic        clk_i, rst_ni,
  input  logic        req_i, we_i,
  input  logic [31:0] addr_i, wdata_i,
  input  logic [3:0]  be_i,
  output logic        gnt_o, rvalid_o, err_o,
  output logic [31:0] rdata_o,
  output logic        irq_o,
  input  logic        rxd_i,
  output logic        txd_o
);
  sbr_obi_req_t req;
  sbr_obi_rsp_t rsp;
  always_comb begin
    req         = '0;
    req.req     = req_i;
    req.a.we    = we_i;
    req.a.addr  = addr_i;
    req.a.be    = be_i;
    req.a.wdata = wdata_i;
  end
  assign gnt_o = rsp.gnt;
  assign rvalid_o = rsp.rvalid;
  assign err_o = rsp.r.err;
  assign rdata_o = rsp.r.rdata;
  obi_uart #(.ObiCfg(SbrObiCfg), .obi_req_t(sbr_obi_req_t), .obi_rsp_t(sbr_obi_rsp_t)) i_uart (
    .clk_i, .rst_ni, .obi_req_i(req), .obi_rsp_o(rsp), .irq_o, .irq_no(),
    .rxd_i, .txd_o, .cts_ni(1'b1), .dsr_ni(1'b1), .ri_ni(1'b1), .cd_ni(1'b1),
    .rts_no(), .dtr_no(), .out1_no(), .out2_no());
endmodule
