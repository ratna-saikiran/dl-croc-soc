// Copyright 2026. Licensed under the Apache License, Version 2.0.
//
// OBI wrapper for Google's Coral NPU (CoreMini*Axi, scalar) in the Croc user domain.
//  * OBI subordinate (32 bit) -> Coral AXI4 slave (128 bit): single-beat accesses,
//    used by the Croc core to load ITCM/DTCM and to drive the Coral control CSRs.
//  * Coral AXI4 master (128 bit, INCR bursts) -> OBI manager (32 bit): each beat is
//    split into 32-bit OBI accesses, one outstanding access at a time.
//  * irq_o follows the NPU's "halted" output.
module coral_npu_obi #(
  parameter type sbr_req_t = logic,
  parameter type sbr_rsp_t = logic,
  parameter type mgr_req_t = logic,
  parameter type mgr_rsp_t = logic,
  parameter int unsigned WindowBits = 22   // 4 MiB NPU-local window (ITCM 0x0, DTCM 0x10_0000, CSR 0x20_0000)
) (
  input  logic     clk_i,
  input  logic     rst_ni,
  input  logic     testmode_i,
  input  sbr_req_t sbr_req_i,
  output sbr_rsp_t sbr_rsp_o,
  output mgr_req_t mgr_req_o,
  input  mgr_rsp_t mgr_rsp_i,
  output logic     irq_o
);

  // ---------------------------------------------------------------------------
  // Coral NPU AXI signals
  // ---------------------------------------------------------------------------
  // slave (driven by us)
  logic         s_aw_ready, s_aw_valid; logic [31:0] s_aw_addr;
  logic         s_w_ready,  s_w_valid;  logic [127:0] s_w_data; logic [15:0] s_w_strb;
  logic         s_b_ready,  s_b_valid;  logic [5:0] s_b_id; logic [1:0] s_b_resp;
  logic         s_ar_ready, s_ar_valid; logic [31:0] s_ar_addr;
  logic         s_r_ready,  s_r_valid;  logic [127:0] s_r_data; logic [5:0] s_r_id;
  logic [1:0]   s_r_resp;   logic s_r_last;
  // master (driven by the NPU)
  logic         m_aw_ready, m_aw_valid; logic [31:0] m_aw_addr; logic [5:0] m_aw_id;
  logic [7:0]   m_aw_len;   logic [2:0] m_aw_size; logic [1:0] m_aw_burst;
  logic         m_w_ready,  m_w_valid;  logic [127:0] m_w_data; logic [15:0] m_w_strb; logic m_w_last;
  logic         m_b_ready,  m_b_valid;  logic [5:0] m_b_id; logic [1:0] m_b_resp;
  logic         m_ar_ready, m_ar_valid; logic [31:0] m_ar_addr; logic [5:0] m_ar_id;
  logic [7:0]   m_ar_len;   logic [2:0] m_ar_size; logic [1:0] m_ar_burst;
  logic         m_r_ready,  m_r_valid;  logic [127:0] m_r_data; logic [5:0] m_r_id;
  logic [1:0]   m_r_resp;   logic m_r_last;
  logic         npu_halted;

  // ---------------------------------------------------------------------------
  // Part A: OBI subordinate -> AXI slave
  // ---------------------------------------------------------------------------
  typedef enum logic [2:0] {A_IDLE, A_WRITE, A_BRESP, A_READ, A_RRESP, A_RSP} a_state_e;
  a_state_e a_q, a_d;
  logic [WindowBits-1:0] a_addr_q;
  logic        a_we_q;
  logic [3:0]  a_be_q;
  logic [31:0] a_wdata_q, a_rdata_q;
  logic        a_err_q;
  logic        a_aw_done_q, a_w_done_q;
  logic [$bits(sbr_req_i.a.aid)-1:0] a_id_q;

  wire a_accept = (a_q == A_IDLE) && sbr_req_i.req;

  always_comb begin
    sbr_rsp_o          = '0;
    sbr_rsp_o.gnt      = (a_q == A_IDLE);
    sbr_rsp_o.rvalid   = (a_q == A_RSP);
    sbr_rsp_o.r.rdata  = a_rdata_q;
    sbr_rsp_o.r.rid    = a_id_q;
    sbr_rsp_o.r.err    = a_err_q;
  end

  assign s_aw_valid = (a_q == A_WRITE) && !a_aw_done_q;
  assign s_w_valid  = (a_q == A_WRITE) && !a_w_done_q;
  assign s_aw_addr  = {{(32-WindowBits){1'b0}}, a_addr_q[WindowBits-1:2], 2'b00};
  assign s_w_data   = {4{a_wdata_q}};
  assign s_w_strb   = {12'b0, a_be_q} << (4 * a_addr_q[3:2]);
  assign s_b_ready  = (a_q == A_BRESP);
  assign s_ar_valid = (a_q == A_READ);
  assign s_ar_addr  = s_aw_addr;
  assign s_r_ready  = (a_q == A_RRESP);

  always_comb begin
    a_d = a_q;
    unique case (a_q)
      A_IDLE:  if (a_accept) a_d = sbr_req_i.a.we ? A_WRITE : A_READ;
      A_WRITE: if ((a_aw_done_q || s_aw_ready) && (a_w_done_q || s_w_ready)) a_d = A_BRESP;
      A_BRESP: if (s_b_valid) a_d = A_RSP;
      A_READ:  if (s_ar_ready) a_d = A_RRESP;
      A_RRESP: if (s_r_valid) a_d = A_RSP;
      A_RSP:   a_d = A_IDLE;
      default: a_d = A_IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      a_q <= A_IDLE; a_addr_q <= '0; a_we_q <= 1'b0; a_be_q <= '0; a_wdata_q <= '0;
      a_rdata_q <= '0; a_err_q <= 1'b0; a_aw_done_q <= 1'b0; a_w_done_q <= 1'b0; a_id_q <= '0;
    end else begin
      a_q <= a_d;
      if (a_accept) begin
        a_addr_q  <= sbr_req_i.a.addr[WindowBits-1:0];
        a_we_q    <= sbr_req_i.a.we;
        a_be_q    <= sbr_req_i.a.be;
        a_wdata_q <= sbr_req_i.a.wdata;
        a_id_q    <= sbr_req_i.a.aid;
        a_aw_done_q <= 1'b0;
        a_w_done_q  <= 1'b0;
        a_rdata_q   <= '0;
      end
      if (s_aw_valid && s_aw_ready) a_aw_done_q <= 1'b1;
      if (s_w_valid  && s_w_ready)  a_w_done_q  <= 1'b1;
      if (s_b_ready && s_b_valid) a_err_q <= (s_b_resp != 2'b00);
      if (s_r_ready && s_r_valid) begin
        a_err_q   <= (s_r_resp != 2'b00);
        a_rdata_q <= s_r_data[32*a_addr_q[3:2] +: 32];
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Part B: AXI master -> OBI manager
  // ---------------------------------------------------------------------------
  typedef enum logic [2:0] {B_IDLE, B_WBEAT, B_WACC, B_BRESP, B_RACC, B_RBEAT} b_state_e;
  b_state_e b_q, b_d;
  logic [31:0]  b_addr_q;          // current beat address
  logic [7:0]   b_len_q, b_cnt_q;
  logic [2:0]   b_size_q;
  logic [5:0]   b_id_q;
  logic [127:0] b_data_q;
  logic [15:0]  b_strb_q;
  logic         b_last_q, b_err_q;
  logic [1:0]   b_lane_q, b_lane_end;
  logic         b_req_pending_q;   // OBI request issued and granted, waiting for rvalid

  // last lane of the current beat for reads (aligned container of 2^size bytes)
  always_comb begin
    if (b_size_q >= 3'd4)      b_lane_end = 2'd3;
    else if (b_size_q == 3'd3) b_lane_end = {b_addr_q[3], 1'b1};
    else                       b_lane_end = b_addr_q[3:2];
  end

  // next lane with a non-zero write strobe, starting at b_lane_q
  function automatic logic [2:0] next_wlane(input logic [15:0] strb, input logic [1:0] from);
    next_wlane = 3'd4;
    for (int l = 3; l >= 0; l--) begin
      if (l >= from && strb[4*l +: 4] != 4'b0) next_wlane = l[2:0];
    end
  endfunction
  wire [2:0] b_wlane = next_wlane(b_strb_q, b_lane_q);

  assign m_aw_ready = (b_q == B_IDLE);
  assign m_ar_ready = (b_q == B_IDLE) && !m_aw_valid;
  assign m_w_ready  = (b_q == B_WBEAT);
  assign m_b_valid  = (b_q == B_BRESP);
  assign m_b_id     = b_id_q;
  assign m_b_resp   = b_err_q ? 2'b10 : 2'b00;
  assign m_r_valid  = (b_q == B_RBEAT);
  assign m_r_data   = b_data_q;
  assign m_r_id     = b_id_q;
  assign m_r_resp   = b_err_q ? 2'b10 : 2'b00;
  assign m_r_last   = (b_cnt_q == b_len_q);

  wire b_issue = ((b_q == B_WACC) && (b_wlane != 3'd4) || (b_q == B_RACC)) && !b_req_pending_q;

  always_comb begin
    mgr_req_o         = '0;
    mgr_req_o.req     = b_issue;
    mgr_req_o.a.we    = (b_q == B_WACC);
    mgr_req_o.a.addr  = {b_addr_q[31:4], (b_q == B_WACC) ? b_wlane[1:0] : b_lane_q, 2'b00};
    mgr_req_o.a.be    = (b_q == B_WACC) ? b_strb_q[4*b_wlane[1:0] +: 4] : 4'hf;
    mgr_req_o.a.wdata = b_data_q[32*b_wlane[1:0] +: 32];
  end

  // beat address advance (INCR; FIXED keeps the address)
  function automatic logic [31:0] next_beat_addr(input logic [31:0] a, input logic [2:0] s,
                                                 input logic [1:0] burst);
    logic [31:0] aligned;
    aligned = a & ~((32'd1 << s) - 32'd1);
    next_beat_addr = (burst == 2'b00) ? a : aligned + (32'd1 << s);
  endfunction
  logic [1:0] b_burst_q;

  always_comb begin
    b_d = b_q;
    unique case (b_q)
      B_IDLE:  if (m_aw_valid) b_d = B_WBEAT; else if (m_ar_valid) b_d = B_RACC;
      B_WBEAT: if (m_w_valid) b_d = B_WACC;
      B_WACC:  if (b_wlane == 3'd4 && !b_req_pending_q) b_d = b_last_q ? B_BRESP : B_WBEAT;
      B_BRESP: if (m_b_ready) b_d = B_IDLE;
      B_RACC:  if (b_req_pending_q && mgr_rsp_i.rvalid && (b_lane_q == b_lane_end)) b_d = B_RBEAT;
      B_RBEAT: if (m_r_ready) b_d = m_r_last ? B_IDLE : B_RACC;
      default: b_d = B_IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      b_q <= B_IDLE; b_addr_q <= '0; b_len_q <= '0; b_cnt_q <= '0; b_size_q <= '0; b_id_q <= '0;
      b_data_q <= '0; b_strb_q <= '0; b_last_q <= 1'b0; b_err_q <= 1'b0; b_lane_q <= '0;
      b_req_pending_q <= 1'b0; b_burst_q <= 2'b01;
    end else begin
      b_q <= b_d;
      if (b_issue && mgr_rsp_i.gnt) b_req_pending_q <= 1'b1;
      if (b_req_pending_q && mgr_rsp_i.rvalid) begin
        b_req_pending_q <= 1'b0;
        if (mgr_rsp_i.r.err) b_err_q <= 1'b1;
      end
      unique case (b_q)
        B_IDLE: begin
          b_err_q <= 1'b0;
          b_cnt_q <= '0;
          if (m_aw_valid) begin
            b_addr_q <= m_aw_addr; b_len_q <= m_aw_len; b_size_q <= m_aw_size;
            b_id_q <= m_aw_id; b_burst_q <= m_aw_burst;
          end else if (m_ar_valid) begin
            b_addr_q <= m_ar_addr; b_len_q <= m_ar_len; b_size_q <= m_ar_size;
            b_id_q <= m_ar_id; b_burst_q <= m_ar_burst; b_lane_q <= m_ar_addr[3:2];
            b_data_q <= '0;
          end
        end
        B_WBEAT: if (m_w_valid) begin
          b_data_q <= m_w_data; b_strb_q <= m_w_strb; b_last_q <= m_w_last; b_lane_q <= 2'd0;
        end
        B_WACC: begin
          if (b_req_pending_q && mgr_rsp_i.rvalid) begin
            // clear the strobe nibble of the lane just written
            b_strb_q[4*b_wlane[1:0] +: 4] <= 4'b0;
          end
          if (b_wlane == 3'd4 && !b_req_pending_q) begin
            b_addr_q <= next_beat_addr(b_addr_q, b_size_q, b_burst_q);
            b_cnt_q  <= b_cnt_q + 8'd1;
          end
        end
        B_RACC: if (b_req_pending_q && mgr_rsp_i.rvalid) begin
          b_data_q[32*b_lane_q +: 32] <= mgr_rsp_i.r.rdata;
          if (b_lane_q != b_lane_end) b_lane_q <= b_lane_q + 2'd1;
        end
        B_RBEAT: if (m_r_ready && !m_r_last) begin
          b_addr_q <= next_beat_addr(b_addr_q, b_size_q, b_burst_q);
          b_lane_q <= next_beat_addr(b_addr_q, b_size_q, b_burst_q) >> 2;
          b_cnt_q  <= b_cnt_q + 8'd1;
          b_data_q <= '0;
        end
        default: ;
      endcase
    end
  end

  assign irq_o = npu_halted;

`ifdef CORAL_DEBUG
  int unsigned dbg_cyc;
  always_ff @(posedge clk_i) begin
    dbg_cyc <= dbg_cyc + 1;
    if (a_accept) $display("@%0t [CORAL] obi %s addr %h wdata %h", $time,
                           sbr_req_i.a.we ? "W" : "R", sbr_req_i.a.addr, sbr_req_i.a.wdata);
    if (a_q == A_RSP) $display("@%0t [CORAL] obi rsp rdata %h err %0d", $time, a_rdata_q, a_err_q);
    if (m_aw_valid && m_aw_ready) $display("@%0t [CORAL] npu AW %h len %0d size %0d", $time, m_aw_addr, m_aw_len, m_aw_size);
    if (m_ar_valid && m_ar_ready) $display("@%0t [CORAL] npu AR %h len %0d size %0d", $time, m_ar_addr, m_ar_len, m_ar_size);
    if (dbg_cyc % 20000 == 0) $display("@%0t [CORAL] alive a_state %0d b_state %0d halted %0d", $time, a_q, b_q, npu_halted);
  end
`endif

  // ---------------------------------------------------------------------------
  // Coral NPU instance
  // ---------------------------------------------------------------------------
  CoreMini_ITCM4KB_DTCM8KBAxi i_npu (
    .io_aclk                            ( clk_i        ),
    .io_aresetn                         ( rst_ni       ),
    .io_axi_slave_write_addr_ready      ( s_aw_ready   ),
    .io_axi_slave_write_addr_valid      ( s_aw_valid   ),
    .io_axi_slave_write_addr_bits_addr  ( s_aw_addr    ),
    .io_axi_slave_write_addr_bits_prot  ( 3'b010       ),
    .io_axi_slave_write_addr_bits_id    ( 6'd0         ),
    .io_axi_slave_write_addr_bits_len   ( 8'd0         ),
    .io_axi_slave_write_addr_bits_size  ( 3'd2         ),
    .io_axi_slave_write_addr_bits_burst ( 2'b01        ),
    .io_axi_slave_write_addr_bits_lock  ( 1'b0         ),
    .io_axi_slave_write_addr_bits_cache ( 4'b0000      ),
    .io_axi_slave_write_addr_bits_qos   ( 4'b0000      ),
    .io_axi_slave_write_addr_bits_region( 4'b0000      ),
    .io_axi_slave_write_data_ready      ( s_w_ready    ),
    .io_axi_slave_write_data_valid      ( s_w_valid    ),
    .io_axi_slave_write_data_bits_data  ( s_w_data     ),
    .io_axi_slave_write_data_bits_last  ( 1'b1         ),
    .io_axi_slave_write_data_bits_strb  ( s_w_strb     ),
    .io_axi_slave_write_resp_ready      ( s_b_ready    ),
    .io_axi_slave_write_resp_valid      ( s_b_valid    ),
    .io_axi_slave_write_resp_bits_id    ( s_b_id       ),
    .io_axi_slave_write_resp_bits_resp  ( s_b_resp     ),
    .io_axi_slave_read_addr_ready       ( s_ar_ready   ),
    .io_axi_slave_read_addr_valid       ( s_ar_valid   ),
    .io_axi_slave_read_addr_bits_addr   ( s_ar_addr    ),
    .io_axi_slave_read_addr_bits_prot   ( 3'b010       ),
    .io_axi_slave_read_addr_bits_id     ( 6'd0         ),
    .io_axi_slave_read_addr_bits_len    ( 8'd0         ),
    .io_axi_slave_read_addr_bits_size   ( 3'd2         ),
    .io_axi_slave_read_addr_bits_burst  ( 2'b01        ),
    .io_axi_slave_read_addr_bits_lock   ( 1'b0         ),
    .io_axi_slave_read_addr_bits_cache  ( 4'b0000      ),
    .io_axi_slave_read_addr_bits_qos    ( 4'b0000      ),
    .io_axi_slave_read_addr_bits_region ( 4'b0000      ),
    .io_axi_slave_read_data_ready       ( s_r_ready    ),
    .io_axi_slave_read_data_valid       ( s_r_valid    ),
    .io_axi_slave_read_data_bits_data   ( s_r_data     ),
    .io_axi_slave_read_data_bits_id     ( s_r_id       ),
    .io_axi_slave_read_data_bits_resp   ( s_r_resp     ),
    .io_axi_slave_read_data_bits_last   ( s_r_last     ),
    .io_axi_master_write_addr_ready     ( m_aw_ready   ),
    .io_axi_master_write_addr_valid     ( m_aw_valid   ),
    .io_axi_master_write_addr_bits_addr ( m_aw_addr    ),
    .io_axi_master_write_addr_bits_prot (              ),
    .io_axi_master_write_addr_bits_id   ( m_aw_id      ),
    .io_axi_master_write_addr_bits_len  ( m_aw_len     ),
    .io_axi_master_write_addr_bits_size ( m_aw_size    ),
    .io_axi_master_write_addr_bits_burst( m_aw_burst   ),
    .io_axi_master_write_addr_bits_lock (              ),
    .io_axi_master_write_addr_bits_cache(              ),
    .io_axi_master_write_addr_bits_qos  (              ),
    .io_axi_master_write_addr_bits_region(             ),
    .io_axi_master_write_data_ready     ( m_w_ready    ),
    .io_axi_master_write_data_valid     ( m_w_valid    ),
    .io_axi_master_write_data_bits_data ( m_w_data     ),
    .io_axi_master_write_data_bits_last ( m_w_last     ),
    .io_axi_master_write_data_bits_strb ( m_w_strb     ),
    .io_axi_master_write_resp_ready     ( m_b_ready    ),
    .io_axi_master_write_resp_valid     ( m_b_valid    ),
    .io_axi_master_write_resp_bits_id   ( m_b_id       ),
    .io_axi_master_write_resp_bits_resp ( m_b_resp     ),
    .io_axi_master_read_addr_ready      ( m_ar_ready   ),
    .io_axi_master_read_addr_valid      ( m_ar_valid   ),
    .io_axi_master_read_addr_bits_addr  ( m_ar_addr    ),
    .io_axi_master_read_addr_bits_prot  (              ),
    .io_axi_master_read_addr_bits_id    ( m_ar_id      ),
    .io_axi_master_read_addr_bits_len   ( m_ar_len     ),
    .io_axi_master_read_addr_bits_size  ( m_ar_size    ),
    .io_axi_master_read_addr_bits_burst ( m_ar_burst   ),
    .io_axi_master_read_addr_bits_lock  (              ),
    .io_axi_master_read_addr_bits_cache (              ),
    .io_axi_master_read_addr_bits_qos   (              ),
    .io_axi_master_read_addr_bits_region(              ),
    .io_axi_master_read_data_ready      ( m_r_ready    ),
    .io_axi_master_read_data_valid      ( m_r_valid    ),
    .io_axi_master_read_data_bits_data  ( m_r_data     ),
    .io_axi_master_read_data_bits_id    ( m_r_id       ),
    .io_axi_master_read_data_bits_resp  ( m_r_resp     ),
    .io_axi_master_read_data_bits_last  ( m_r_last     ),
    .io_halted                          ( npu_halted   ),
    .io_irq                             ( 1'b0         ),
    .io_boot_addr                       ( 32'h0        ),
    .io_timer_irq                       ( 1'b0         ),
    .io_software_irq                    ( 1'b0         ),
    .io_dm_req_ready                    (              ),
    .io_dm_req_valid                    ( 1'b0         ),
    .io_dm_req_bits_address             ( 32'h0        ),
    .io_dm_req_bits_data                ( 32'h0        ),
    .io_dm_req_bits_op                  ( 2'b00        ),
    .io_dm_rsp_ready                    ( 1'b1         ),
    .io_dm_rsp_valid                    (              ),
    .io_dm_rsp_bits_data                (              ),
    .io_dm_rsp_bits_op                  (              ),
    .io_te                              ( testmode_i   )
  );

endmodule
