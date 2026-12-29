// Properties of our OBI <-> AXI bridge (rtl/user_domain/coral/coral_npu_obi.sv), with the NPU free.
module bridge_props import croc_pkg::*; (input logic clk_i);
  logic rst_ni = 1'b0;
  always_ff @(posedge clk_i) rst_ni <= 1'b1;           // one cycle of reset, then run
  sbr_obi_req_t sreq;  sbr_obi_rsp_t srsp;
  mgr_obi_rsp_t mrsp;  mgr_obi_req_t mreq;  logic irq;
  coral_npu_obi #(.sbr_req_t(sbr_obi_req_t), .sbr_rsp_t(sbr_obi_rsp_t), .mgr_req_t(mgr_obi_req_t), .mgr_rsp_t(mgr_obi_rsp_t))
    dut (.clk_i, .rst_ni, .testmode_i(1'b0), .sbr_req_i(sreq), .sbr_rsp_o(srsp), .mgr_req_o(mreq), .mgr_rsp_i(mrsp), .irq_o(irq));

  logic past = 1'b0; always_ff @(posedge clk_i) past <= rst_ni;
  // ---- history registers (written out so every tool front end accepts them)
  sbr_obi_req_t sreq_q; sbr_obi_rsp_t srsp_q; mgr_obi_req_t mreq_q; logic mgnt_q;
  logic awv_q, awr_q, wv_q, wr_q, arv_q, arr_q; logic [31:0] awa_q, ara_q; logic [127:0] wd_q;
  always_ff @(posedge clk_i) begin
    sreq_q <= sreq; srsp_q <= srsp; mreq_q <= mreq; mgnt_q <= mrsp.gnt;
    awv_q <= dut.s_aw_valid; awr_q <= dut.s_aw_ready; awa_q <= dut.s_aw_addr;
    wv_q <= dut.s_w_valid; wr_q <= dut.s_w_ready; wd_q <= dut.s_w_data;
    arv_q <= dut.s_ar_valid; arr_q <= dut.s_ar_ready; ara_q <= dut.s_ar_addr;
  end
  // ---- outstanding counters and sizes
  logic [1:0] s_out, m_out; logic [3:0] rid; 
  always_ff @(posedge clk_i) if (!rst_ni) begin s_out <= 0; m_out <= 0; end else begin
    s_out <= s_out + (sreq.req && srsp.gnt) - srsp.rvalid;
    m_out <= m_out + (mreq.req && mrsp.gnt) - mrsp.rvalid;
    if (sreq.req && srsp.gnt) rid <= sreq.a.aid;
  end
  // ---- reference model of the data path: remember each request and beat, compare what comes out
  sbr_obi_a_chan_t sa; logic [31:0] srd; logic serr;
  logic [127:0] wbeat; logic [15:0] wstrb, wleft; logic [31:0] baddr; logic [2:0] bsize; logic [1:0] bburst;
  logic [127:0] rbeat; logic berr; logic [7:0] bcnt, blen;
  wire [31:0] bnext = (bburst == 2'b00) ? baddr : ((baddr & ~((32'd1 << bsize) - 32'd1)) + (32'd1 << bsize));
  always_ff @(posedge clk_i) begin
    if (sreq.req && srsp.gnt) sa <= sreq.a;
    if (dut.s_r_valid && dut.s_r_ready) begin srd <= dut.s_r_data[32*sa.addr[3:2] +: 32]; serr <= dut.s_r_resp != 0; end
    if (dut.s_b_valid && dut.s_b_ready) serr <= dut.s_b_resp != 0;
    if (dut.m_aw_valid && dut.m_aw_ready) begin baddr <= dut.m_aw_addr; bsize <= dut.m_aw_size; bburst <= dut.m_aw_burst; blen <= dut.m_aw_len; end
    else if (dut.m_ar_valid && dut.m_ar_ready) begin baddr <= dut.m_ar_addr; bsize <= dut.m_ar_size; bburst <= dut.m_ar_burst; blen <= dut.m_ar_len; end
    if (dut.b_q == 3'd0) begin bcnt <= 0; berr <= 0; end
    if (dut.m_w_valid && dut.m_w_ready) begin wbeat <= dut.m_w_data; wstrb <= dut.m_w_strb; wleft <= dut.m_w_strb; end
    if (mrsp.rvalid) begin
      if (mrsp.r.err) berr <= 1'b1;
      if (mreq.a.we) wleft[4*mreq.a.addr[3:2] +: 4] <= 4'b0; else rbeat[32*dut.b_lane_q +: 32] <= mrsp.r.rdata;
    end
    if (dut.b_q == 3'd2 && wleft == 0 && m_out == 0) baddr <= bnext;                       // write beat finished
    if (dut.m_r_valid && dut.m_r_ready && !dut.m_r_last) begin baddr <= bnext; bcnt <= bcnt + 1'b1; end
  end
  always_comb if (rst_ni) begin
    if (dut.s_aw_valid) begin d_aw_addr: assert (dut.s_aw_addr == {10'b0, sa.addr[21:2], 2'b00} && sa.we); end
    if (dut.s_ar_valid) begin d_ar_addr: assert (dut.s_ar_addr == {10'b0, sa.addr[21:2], 2'b00} && !sa.we); end
    if (dut.s_w_valid)  begin d_w: assert (dut.s_w_data[32*sa.addr[3:2] +: 32] == sa.wdata && dut.s_w_strb == ({12'b0, sa.be} << {sa.addr[3:2], 2'b00})); end
    if (srsp.rvalid) begin
      d_err: assert (srsp.r.err == serr);
      if (!sa.we) begin d_rdata: assert (srsp.r.rdata == srd); end
    end
    if (mreq.req && mreq.a.we) begin
      d_mw_addr: assert (mreq.a.addr[31:4] == baddr[31:4]);
      d_mw_data: assert (mreq.a.wdata == wbeat[32*mreq.a.addr[3:2] +: 32]);
      d_mw_be:   assert (mreq.a.be == wstrb[4*mreq.a.addr[3:2] +: 4]);
    end
    if (dut.m_b_valid) begin d_all_written: assert (wleft == 0 && dut.m_b_resp == {berr, 1'b0}); end
    if (mreq.req && !mreq.a.we) begin d_mr_addr: assert (mreq.a.addr[31:4] == baddr[31:4] && mreq.a.be == 4'hf); end
    if (dut.m_r_valid) begin
      d_mr_data: assert (dut.m_r_data[32*baddr[3:2] +: 32] == rbeat[32*baddr[3:2] +: 32]);
      d_mr_full: assert (bsize != 3'd4 || baddr[3:0] != 0 || dut.m_r_data == rbeat);
      d_mr_last: assert (dut.m_r_last == (bcnt == blen) && dut.m_r_resp == {berr, 1'b0});
    end
  end
  // ---- helper invariants for the data path (what makes the induction close)
  always_comb if (rst_ni) begin
    if (dut.a_q != 3'd0) begin h_sa: assert (dut.a_addr_q == sa.addr[21:0] && dut.a_we_q == sa.we && dut.a_be_q == sa.be && dut.a_wdata_q == sa.wdata); end
    if (dut.a_q == 3'd1 || dut.a_q == 3'd2) begin h_awr: assert (sa.we); end
    if (dut.a_q == 3'd3 || dut.a_q == 3'd4) begin h_ard: assert (!sa.we); end
    if (dut.a_q == 3'd5) begin h_ars: assert (dut.a_err_q == serr && (sa.we || dut.a_rdata_q == srd)); end
    if (dut.b_q != 3'd0) begin h_b: assert (baddr == dut.b_addr_q && bsize == dut.b_size_q && bburst == dut.b_burst_q && berr == dut.b_err_q && bsize <= 3'd4); end
    if (dut.b_q >= 3'd4) begin h_brd: assert (blen == dut.b_len_q && bcnt == dut.b_cnt_q && dut.b_lane_q >= baddr[3:2] && dut.b_lane_q <= dut.b_lane_end); end
    if (dut.b_q == 3'd5) begin h_bend: assert (dut.b_lane_q == dut.b_lane_end); end
    if (dut.b_q != 3'd2 && dut.b_q != 3'd4) begin h_bidle: assert (m_out == 0); end
    if (dut.b_q == 3'd3) begin h_bdone: assert (wleft == 0); end
    if (dut.b_q == 3'd2) begin h_bw: assert (wbeat == dut.b_data_q && wleft == dut.b_strb_q && dut.b_lane_q == 2'd0); end
  end
  for (genvar l = 0; l < 4; l++) begin : g_lane
    always_comb if (rst_ni) begin
      if (dut.b_q == 3'd2) begin h_left: assert (wleft[4*l +: 4] == 4'b0 || wleft[4*l +: 4] == wstrb[4*l +: 4]); end
      if ((dut.b_q == 3'd4 && l >= baddr[3:2] && l < dut.b_lane_q) || (dut.b_q == 3'd5 && l >= baddr[3:2] && l <= dut.b_lane_q))
        begin h_lane: assert (rbeat[32*l +: 32] == dut.b_data_q[32*l +: 32]); end
    end
  end
  // ---- what the surroundings promise
  always_comb if (rst_ni) begin
    if (m_out == 0) assume (!mrsp.rvalid);                                   // no answer without a request
    if (dut.m_aw_valid) assume (dut.m_aw_size <= 3'd4 && dut.m_aw_burst != 2'b11);
    if (dut.m_ar_valid) assume (dut.m_ar_size <= 3'd4 && dut.m_ar_burst != 2'b11);
  end
  // ---- what the bridge must do
  always_comb if (rst_ni) begin
    a_sbr_one_outstanding: assert (s_out <= 1);
    a_sbr_no_ghost_rsp:    assert (!srsp.rvalid || s_out == 1);
    a_sbr_rid:             assert (!srsp.rvalid || srsp.r.rid == rid);
    a_mgr_one_outstanding: assert (m_out <= 1);
    a_mgr_no_overlap:      assert (!(mreq.req && m_out != 0));
    a_mgr_aligned:         assert (!mreq.req || mreq.a.addr[1:0] == 2'b00);
    a_mgr_write_strobe:    assert (!(mreq.req && mreq.a.we) || mreq.a.be != 4'b0);
    a_window:              assert (dut.s_aw_addr[31:22] == '0);
    // helper invariants: tie the counters to the state machines so the proof is unbounded
    h_sbr_busy:            assert ((dut.a_q != 3'd0) == (s_out == 1));
    h_sbr_id:              assert (s_out == 0 || dut.a_id_q == rid);
    h_mgr_busy:            assert (dut.b_req_pending_q == (m_out == 1));
    a_states:              assert (dut.a_q <= 3'd5 && dut.b_q <= 3'd5);
  end
  always_ff @(posedge clk_i) if (rst_ni && past) begin
    // valid and payload hold until accepted (AXI A3.2.1, OBI R-3)
    if (awv_q && !awr_q) begin a_aw_hold: assert (dut.s_aw_valid && dut.s_aw_addr == awa_q); end
    if (wv_q && !wr_q)   begin a_w_hold:  assert (dut.s_w_valid && dut.s_w_data == wd_q); end
    if (arv_q && !arr_q) begin a_ar_hold: assert (dut.s_ar_valid && dut.s_ar_addr == ara_q); end
    if (mreq_q.req && !mgnt_q) begin a_mgr_hold: assert (mreq == mreq_q); end
    c_write: cover (srsp.rvalid && s_out == 1 && dut.a_we_q);
    c_read:  cover (srsp.rvalid && !dut.a_we_q && srsp.r.rdata == 32'hC0A1C0DE);
    c_burst: cover (dut.b_q == 3'd3 && dut.b_cnt_q == 8'd2);
    c_err:   cover (dut.m_b_valid && dut.m_b_resp == 2'b10);
  end
  // ---- transaction bookkeeping: every transaction happens exactly once, carries its own id, and always moves on
  logic [1:0] naw, nw, nb, nar, nr;                              // handshakes on the NPU side since the last CPU request
  logic w_act, r_act, w_last, stall; logic [5:0] mid; logic [1:0] rl; logic rl_done;
  logic mbv_q, mbr_q, mrv_q, mrr_q; logic [7:0] mb_q; logic [136:0] mr_q;
  wire [136:0] mr = {dut.m_r_last, dut.m_r_resp, dut.m_r_id, dut.m_r_data};
  wire [1:0] rl_end = bsize == 3'd4 ? 2'd3 : bsize == 3'd3 ? {baddr[3], 1'b1} : baddr[3:2];
  wire quiet = !mreq.req && m_out == 0 && !dut.m_w_ready && !dut.m_b_valid && !dut.m_r_valid;
  always_ff @(posedge clk_i) begin
    mbv_q <= dut.m_b_valid; mbr_q <= dut.m_b_ready; mb_q <= {dut.m_b_resp, dut.m_b_id};
    mrv_q <= dut.m_r_valid; mrr_q <= dut.m_r_ready; mr_q <= mr;
    if (!rst_ni) begin w_act <= 0; r_act <= 0; w_last <= 0; stall <= 0; {naw, nw, nb, nar, nr} <= '0; end else begin
      if (sreq.req && srsp.gnt) {naw, nw, nb, nar, nr} <= '0;
      else begin
        naw <= naw + (dut.s_aw_valid && dut.s_aw_ready); nw <= nw + (dut.s_w_valid && dut.s_w_ready); nb <= nb + (dut.s_b_valid && dut.s_b_ready);
        nar <= nar + (dut.s_ar_valid && dut.s_ar_ready); nr <= nr + (dut.s_r_valid && dut.s_r_ready);
      end
      stall <= (w_act || r_act) && quiet;
      if (dut.m_aw_valid && dut.m_aw_ready) begin w_act <= 1; w_last <= 0; mid <= dut.m_aw_id; end
      if (dut.m_ar_valid && dut.m_ar_ready) begin r_act <= 1; mid <= dut.m_ar_id; rl <= dut.m_ar_addr[3:2]; rl_done <= 0; end
      if (dut.m_w_valid && dut.m_w_ready && dut.m_w_last) w_last <= 1;
      if (dut.m_b_valid && dut.m_b_ready) w_act <= 0;
      if (r_act && mrsp.rvalid) begin if (rl == rl_end) rl_done <= 1; else rl <= rl + 1'b1; end
      if (dut.m_r_valid && dut.m_r_ready) begin if (dut.m_r_last) r_act <= 0; else begin rl <= bnext[3:2]; rl_done <= 0; end end
    end
  end
  always_comb if (rst_ni) begin
    // CPU side
    t_grant:   assert (s_out != 0 || srsp.gnt);                                              // idle means ready
    t_moving:  assert (s_out == 0 || srsp.rvalid || dut.s_aw_valid || dut.s_w_valid || dut.s_ar_valid || dut.s_b_ready || dut.s_r_ready);
    if (dut.s_aw_valid) begin t_aw_once: assert (naw == 0 && nb == 0); end
    if (dut.s_w_valid)  begin t_w_once:  assert (nw == 0 && nb == 0); end
    if (dut.s_ar_valid) begin t_ar_once: assert (nar == 0 && nr == 0); end
    if (dut.s_b_ready)  begin t_b_order: assert (naw == 1 && nw == 1 && nb == 0); end
    if (dut.s_r_ready)  begin t_r_order: assert (nar == 1 && nr == 0); end
    if (srsp.rvalid)    begin t_exact:   assert (sa.we ? (naw == 1 && nw == 1 && nb == 1 && nar == 0 && nr == 0)
                                                       : (nar == 1 && nr == 1 && naw == 0 && nw == 0 && nb == 0)); end
    // NPU side
    t_one_dir:   assert (!(w_act && r_act));
    t_one_acc:   assert (!(dut.m_aw_valid && dut.m_aw_ready && dut.m_ar_valid && dut.m_ar_ready));   // never swallow a read
    t_ready:     assert (w_act || r_act || (dut.m_aw_ready && (dut.m_ar_ready || dut.m_aw_valid)));
    t_not_busy:  assert (!(w_act || r_act) || (!dut.m_aw_ready && !dut.m_ar_ready));
    t_w_accept:  assert (!dut.m_w_ready || (w_act && !w_last));
    t_b_valid:   assert (!dut.m_b_valid || (w_act && w_last && dut.m_b_id == mid));
    t_r_valid:   assert (!dut.m_r_valid || (r_act && rl_done && dut.m_r_id == mid));
    t_no_stall:  assert (!(stall && quiet));                                                 // at most one quiet cycle in a row
    if (mreq.req) begin
      t_dir:     assert (mreq.a.we ? w_act : r_act);
      if (mreq.a.we) begin t_w_lane: assert (wleft[4*mreq.a.addr[3:2] +: 4] != 0); end           // no strobe written twice
      else begin t_r_lane: assert (!rl_done && mreq.a.addr[3:2] == rl); end                      // no lane read that was not asked for
    end
    t_irq:       assert (irq == dut.i_npu.io_halted);
    // helper invariants
    h_wact: assert (w_act == (dut.b_q >= 3'd1 && dut.b_q <= 3'd3));
    h_ract: assert (r_act == (dut.b_q == 3'd4 || dut.b_q == 3'd5));
    if (dut.b_q == 3'd1) begin h_wl0: assert (!w_last); end
    if (dut.b_q == 3'd2) begin h_wl1: assert (w_last == dut.b_last_q); end
    if (dut.b_q == 3'd3) begin h_wl2: assert (w_last); end
    if (dut.b_q != 3'd0) begin h_mid: assert (dut.b_id_q == mid); end
    if (r_act) begin h_rl: assert (rl == dut.b_lane_q && rl_done == (dut.b_q == 3'd5)); end
    if (dut.a_q == 3'd1) begin h_cnt1: assert (naw == {1'b0, dut.a_aw_done_q} && nw == {1'b0, dut.a_w_done_q} && {nb, nar, nr} == '0); end
    if (dut.a_q == 3'd2) begin h_cnt2: assert (naw == 1 && nw == 1 && {nb, nar, nr} == '0); end
    if (dut.a_q == 3'd3) begin h_cnt3: assert ({naw, nw, nb, nar, nr} == '0); end
    if (dut.a_q == 3'd4) begin h_cnt4: assert (nar == 1 && {naw, nw, nb, nr} == '0); end
  end
  always_ff @(posedge clk_i) if (rst_ni && past) begin
    if (mbv_q && !mbr_q) begin t_b_hold: assert (dut.m_b_valid && {dut.m_b_resp, dut.m_b_id} == mb_q); end
    if (mrv_q && !mrr_q) begin t_r_hold: assert (dut.m_r_valid && mr == mr_q); end
    c_rburst: cover (dut.m_r_valid && dut.m_r_ready && dut.m_r_last && dut.b_cnt_q == 8'd1 && dut.m_r_resp == 0);
    c_both:   cover (dut.m_aw_valid && dut.m_ar_valid && dut.m_aw_ready);
  end
endmodule
