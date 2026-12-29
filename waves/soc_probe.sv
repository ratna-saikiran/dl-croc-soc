// Named, human-readable view of a CNN run on the SoC, for waveform viewers.
// Simulation only: everything here just observes signals inside the design.
module soc_probe (input logic rst_n, input logic sys_clk);
`define SOC  tb_croc_soc.i_croc_soc
`define DOM  `SOC.i_croc
`define NPUW `SOC.i_user.i_coral_npu
`define SC   `NPUW.i_npu.core.score

  // --- 1: what is going on -------------------------------------------------------------
  logic [8*12-1:0] phase;      // text
  logic [2:0]      layer;      // 0 idle, 1 start-up, 2 conv1, 3 conv2, 4 FC, 5 write results
  logic            npu_seen, cpu_awake;
  wire jtag_wr = `DOM.dbg_req_obi_req.req && `DOM.dbg_req_obi_rsp.gnt && `DOM.dbg_req_obi_req.a.we;
  wire npu_start = `NPUW.sbr_req_i.req && `NPUW.sbr_rsp_o.gnt && `NPUW.sbr_req_i.a.we
                   && `NPUW.sbr_req_i.a.addr[21:0] == 22'h200000 && `NPUW.sbr_req_i.a.wdata == 0;
  wire [31:0] npu_pc = `SC._fetch_io_inst_lanes_0_bits_addr;
  wire npu_halted = `NPUW.npu_halted;

  // cnn.c reads the cycle counter before conv1, before conv2, before FC and after FC
  wire npu_mark = `SC._csrReqArbiter_io_out_valid && `SC._csrReqArbiter_io_out_bits_index == 12'hB00;
  always_ff @(posedge sys_clk or negedge rst_n) begin
    if (!rst_n) begin layer <= 0; npu_seen <= 0; cpu_awake <= 0; end
    else begin
      if (`DOM.i_core_wrap.software_irq_i) cpu_awake <= 1;
      if (npu_start) begin layer <= 1; npu_seen <= 1; end
      else if (layer != 0) begin
        if (npu_halted && layer == 5) layer <= 0;
        else if (npu_mark && layer < 5) layer <= layer + 1;
        end
    end
  end
  always_comb case (layer)
    3'd1: phase = "NPU START";
    3'd2: phase = "CONV1";
    3'd3: phase = "CONV2";
    3'd4: phase = "FC";
    3'd5: phase = "NPU RESULT";
    default: phase = npu_seen ? "CPU + UART" : cpu_awake ? "CPU BOOT" : "JTAG LOAD";
  endcase

  // --- 2: the answer (CPU-side copy the NPU writes over AXI) ----------------------------
  logic signed [31:0] score [0:9];
  logic [31:0] digit;
  logic        result_valid;
  int unsigned wcount;
  wire npu_wr = `NPUW.mgr_req_o.req && `NPUW.mgr_rsp_i.gnt && `NPUW.mgr_req_o.a.we;
  wire npu_rd = `NPUW.mgr_req_o.req && `NPUW.mgr_rsp_i.gnt && !`NPUW.mgr_req_o.a.we;
  wire [31:0] npu_wr_addr = `NPUW.mgr_req_o.a.addr;
  wire [31:0] npu_wr_data = `NPUW.mgr_req_o.a.wdata;
  always_ff @(posedge sys_clk or negedge rst_n) begin   // order: 10 scores, 3 cycle counts, digit, magic
    if (!rst_n) begin wcount <= 0; result_valid <= 0; digit <= 0; for (int i=0;i<10;i++) score[i] <= 0; end
    else if (npu_wr) begin
      wcount <= wcount + 1;
      if (wcount < 10)  score[wcount] <= npu_wr_data;
      if (wcount == 13) digit <= npu_wr_data;
      if (wcount == 14) result_valid <= (npu_wr_data == 32'hC0A1C0DE);
    end
  end
  wire signed [31:0] score0=score[0], score1=score[1], score2=score[2], score3=score[3], score4=score[4],
                     score5=score[5], score6=score[6], score7=score[7], score8=score[8], score9=score[9];

  // --- 3: Croc RISC-V core ---------------------------------------------------------------
  wire [31:0] cpu_pc        = `DOM.i_core_wrap.i_core.pc_id;
  wire        cpu_data_req  = `DOM.core_data_obi_req.req;
  wire        cpu_data_we   = `DOM.core_data_obi_req.a.we;
  wire [31:0] cpu_data_addr = `DOM.core_data_obi_req.a.addr;
  wire [31:0] cpu_data_wdata= `DOM.core_data_obi_req.a.wdata;

  // --- 4: NPU core -------------------------------------------------------------------------
  wire        npu_mul_valid  = `SC._mlu_io_rd_valid;
  wire signed [31:0] npu_mul_result = `SC._mlu_io_rd_bits_data;
  wire        cpu_to_npu     = `NPUW.sbr_req_i.req;
  wire        cpu_to_npu_we  = `NPUW.sbr_req_i.a.we;
  wire [31:0] cpu_to_npu_addr= `NPUW.sbr_req_i.a.addr;

  // --- 5: JTAG loading and UART output -------------------------------------------------------
  wire [31:0] jtag_addr  = `DOM.dbg_req_obi_req.a.addr;
  wire [31:0] jtag_wdata = `DOM.dbg_req_obi_req.a.wdata;
  wire        uart_tx    = tb_croc_soc.uart_tx;
  logic [7:0]       uart_char;
  logic [8*32-1:0]  uart_text;
  initial begin
    logic [7:0] b;
    uart_char = 0; uart_text = 0;
    @(posedge rst_n);
    forever begin
      @(negedge uart_tx);
      #(tb_croc_soc.i_vip.UartBaudPeriod/2);
      for (int i = 0; i < 8; i++) #(tb_croc_soc.i_vip.UartBaudPeriod) b[i] = uart_tx;
      uart_char = b;
      uart_text = (b == 8'h0a) ? '0 : {uart_text[8*31-1:0], b};
      #(tb_croc_soc.i_vip.UartBaudPeriod);
    end
  end
endmodule
