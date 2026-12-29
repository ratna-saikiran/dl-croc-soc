// Stands in for the NPU at the bridge's ports (included into a module made by gen_stub.py).
// Slave side: a memory with random wait states and an error range. Master side: random AXI4 reads and writes with
// bursts of 1 to 8 beats, every size from 1 to 16 bytes, INCR and FIXED, random strobes, ids and stalls.
// ref_mem holds what host memory must contain; it is computed here from the AXI rules, not from the bridge.
  localparam int unsigned HostBytes = 1024, ErrBase = 32'h1000_0800;   // 0x10000000.. is memory, 0x10000800.. answers with errors
  logic [7:0] ref_mem [HostBytes];
  int unsigned errors = 0, n_wr = 0, n_rd = 0, n_err = 0; bit done = 0;
  int unsigned stall = 50;                                              // percent of cycles without ready/valid
  int unsigned NTRANS = 1500; bit start = 0;
  wire clk = tb_bridge.sclk;                                             // sampled 1 ns before the clock edge, driven 1 ns after it
  function automatic bit go(); return ($urandom % 100) >= stall; endfunction

  // ---- slave side: 256 words, error answer when address bit 21 is set together with bit 20
  logic [127:0] smem [64]; logic [31:0] saw; logic [127:0] swd; logic [15:0] sws; bit gaw, gw, gar; logic [31:0] sar;
  initial begin
    foreach (smem[i]) smem[i] = {4{32'hA5A50000 + i}};
    io_axi_slave_write_addr_ready = 0; io_axi_slave_write_data_ready = 0; io_axi_slave_write_resp_valid = 0; io_axi_slave_write_resp_bits_id = 0; io_axi_slave_write_resp_bits_resp = 0;
    io_axi_slave_read_addr_ready = 0; io_axi_slave_read_data_valid = 0; io_axi_slave_read_data_bits_id = 0; io_axi_slave_read_data_bits_resp = 0; io_axi_slave_read_data_bits_last = 0; io_axi_slave_read_data_bits_data = 0;
    gaw = 0; gw = 0;
    forever begin
      @(posedge clk);
      if (io_axi_slave_write_addr_valid && io_axi_slave_write_addr_ready) begin if (gaw) begin errors++; $display("ERROR second AW"); end gaw = 1; saw = io_axi_slave_write_addr_bits_addr; end
      if (io_axi_slave_write_data_valid && io_axi_slave_write_data_ready) begin if (gw) begin errors++; $display("ERROR second W"); end gw = 1; swd = io_axi_slave_write_data_bits_data; sws = io_axi_slave_write_data_bits_strb; end
      if (io_axi_slave_write_resp_valid && io_axi_slave_write_resp_ready) io_axi_slave_write_resp_valid <= #2 0;
      else if (gaw && gw && !io_axi_slave_write_resp_valid && go()) begin
        for (int b = 0; b < 16; b++) if (sws[b] && saw[21:20] != 2'b11) smem[saw[9:4]][8*b +: 8] = swd[8*b +: 8];
        io_axi_slave_write_resp_bits_resp <= #2 saw[21:20] == 2'b11 ? 2'b10 : 2'b00; io_axi_slave_write_resp_valid <= #2 1; gaw = 0; gw = 0;
      end
      if (io_axi_slave_read_data_valid && io_axi_slave_read_data_ready) io_axi_slave_read_data_valid <= #2 0;
      else if (gar && !io_axi_slave_read_data_valid && go()) begin
        io_axi_slave_read_data_bits_data <= #2 smem[sar[9:4]]; io_axi_slave_read_data_bits_resp <= #2 sar[21:20] == 2'b11 ? 2'b11 : 2'b00; io_axi_slave_read_data_valid <= #2 1; io_axi_slave_read_data_bits_last <= #2 1; gar = 0;
      end
      if (io_axi_slave_read_addr_valid && io_axi_slave_read_addr_ready) begin gar = 1; sar = io_axi_slave_read_addr_bits_addr; end
      io_axi_slave_write_addr_ready <= #2 go(); io_axi_slave_write_data_ready <= #2 go(); io_axi_slave_read_addr_ready <= #2 go();
    end
  end

  // ---- master side
  typedef struct { logic [31:0] addr; int len; int size; bit fixed; logic [5:0] id; bit err; } tr_t;
  function automatic tr_t rnd_tr();
    rnd_tr.size = $urandom % 5; rnd_tr.fixed = ($urandom % 4) == 0; rnd_tr.id = 6'($urandom); rnd_tr.len = ($urandom % 3) ? $urandom % 8 : 0;
    rnd_tr.err = ($urandom % 10) == 0;
    rnd_tr.addr = (rnd_tr.err ? ErrBase : 32'h1000_0000) + ($urandom % (HostBytes - 144));   // unaligned starts included
  endfunction
  function automatic logic [31:0] beat_addr(tr_t t, int i);
    logic [31:0] al = (t.addr >> t.size) << t.size;
    return (t.fixed || i == 0) ? t.addr : al + (i << t.size);
  endfunction
  // bytes of beat i that belong to the transfer
  function automatic logic [15:0] lanes(tr_t t, int i);
    logic [31:0] a = beat_addr(t, i), al = (a >> t.size) << t.size;
    lanes = '0; for (int b = 0; b < 16; b++) if ({a[31:4], 4'(b)} >= a && {a[31:4], 4'(b)} < al + (1 << t.size)) lanes[b] = 1;
  endfunction
  task automatic do_wdata(tr_t t);
    for (int i = 0; i <= t.len; i++) begin
      logic [15:0] st = lanes(t, i) & (($urandom % 3) ? 16'hffff : 16'($urandom)); logic [127:0] d = {$urandom, $urandom, $urandom, $urandom}; logic [31:0] a = beat_addr(t, i);
      if (!go()) begin io_axi_master_write_data_valid <= #2 0; do @(posedge clk); while (!go()); end
      io_axi_master_write_data_valid <= #2 1; io_axi_master_write_data_bits_data <= #2 d; io_axi_master_write_data_bits_strb <= #2 st; io_axi_master_write_data_bits_last <= #2 i == t.len;
      if (!t.err) for (int b = 0; b < 16; b++) if (st[b]) ref_mem[{a[9:4], 4'(b)}] = d[8*b +: 8];
      do @(posedge clk); while (!io_axi_master_write_data_ready);
      // an error can only be reported if at least one byte was written
      if (st != 0 && t.err) werr = 1;
    end
    io_axi_master_write_data_valid <= #2 0;
    do begin io_axi_master_write_resp_ready <= #2 go(); @(posedge clk); end while (!(io_axi_master_write_resp_valid && io_axi_master_write_resp_ready));
    if (io_axi_master_write_resp_bits_id != t.id || io_axi_master_write_resp_bits_resp != (werr ? 2'b10 : 2'b00)) begin errors++; $display("ERROR B id %0d resp %0d, expected %0d %0d", io_axi_master_write_resp_bits_id, io_axi_master_write_resp_bits_resp, t.id, werr); end
    io_axi_master_write_resp_ready <= #2 0; n_wr++;
  endtask
  bit werr;
  task automatic do_rdata(tr_t t);
    for (int i = 0; i <= t.len; i++) begin
      logic [31:0] a = beat_addr(t, i); logic [15:0] l = lanes(t, i);
      do begin io_axi_master_read_data_ready <= #2 go(); @(posedge clk); end while (!(io_axi_master_read_data_valid && io_axi_master_read_data_ready));
      if (io_axi_master_read_data_bits_id != t.id || io_axi_master_read_data_bits_last != (i == t.len) || io_axi_master_read_data_bits_resp != (t.err ? 2'b10 : 2'b00)) begin errors++; $display("ERROR R beat %0d/%0d id %0d last %0d resp %0d", i, t.len, io_axi_master_read_data_bits_id, io_axi_master_read_data_bits_last, io_axi_master_read_data_bits_resp); end
      if (!t.err) for (int b = 0; b < 16; b++) if (l[b] && io_axi_master_read_data_bits_data[8*b +: 8] != ref_mem[{a[9:4], 4'(b)}]) begin errors++; if (errors < 10) $display("ERROR read %h size %0d beat %0d byte %0d: %h expected %h", t.addr, t.size, i, b, io_axi_master_read_data_bits_data[8*b +: 8], ref_mem[{a[9:4], 4'(b)}]); end
    end
    io_axi_master_read_data_ready <= #2 0; n_rd++;
  endtask
  initial begin
    tr_t w, r; int kind;
    foreach (ref_mem[i]) ref_mem[i] = 8'(i * 7 + 3);
    {io_axi_master_write_addr_valid, io_axi_master_write_data_valid, io_axi_master_read_addr_valid, io_axi_master_write_resp_ready, io_axi_master_read_data_ready, io_halted, io_fault, io_wfi} = '0;
    io_axi_master_write_addr_bits_addr = 0; io_axi_master_read_addr_bits_addr = 0; io_axi_master_write_data_bits_last = 0;
    wait (start);
    for (int n = 0; n < NTRANS; n++) begin
      stall = (n / 100) % 3 == 0 ? 0 : (n / 100) % 3 == 1 ? 50 : 80;
      w = rnd_tr(); r = rnd_tr(); kind = $urandom % 3; werr = 0;
      if (w.err || r.err) n_err++;
      while (!go()) @(posedge clk);
      if (kind != 1) begin io_axi_master_write_addr_valid <= #2 1; io_axi_master_write_addr_bits_addr <= #2 w.addr; io_axi_master_write_addr_bits_len <= #2 8'(w.len); io_axi_master_write_addr_bits_size <= #2 3'(w.size); io_axi_master_write_addr_bits_burst <= #2 {1'b0, !w.fixed}; io_axi_master_write_addr_bits_id <= #2 w.id; end
      if (kind != 0) begin io_axi_master_read_addr_valid <= #2 1; io_axi_master_read_addr_bits_addr <= #2 r.addr; io_axi_master_read_addr_bits_len <= #2 8'(r.len); io_axi_master_read_addr_bits_size <= #2 3'(r.size); io_axi_master_read_addr_bits_burst <= #2 {1'b0, !r.fixed}; io_axi_master_read_addr_bits_id <= #2 r.id; end
      // both at once: the write is taken first, the read must wait and then see the written data
      if (kind != 1) begin do @(posedge clk); while (!io_axi_master_write_addr_ready); io_axi_master_write_addr_valid <= #2 0; do_wdata(w); end
      if (kind != 0) begin do @(posedge clk); while (!io_axi_master_read_addr_ready); io_axi_master_read_addr_valid <= #2 0; do_rdata(r); end
      io_halted <= #2 1'($urandom);
    end
    done = 1;
  end
  // every accepted address must have been a transaction of this model: none taken twice, none swallowed
  int unsigned h_aw = 0, h_ar = 0;
  always @(posedge clk) begin
    h_aw += 32'(io_axi_master_write_addr_valid && io_axi_master_write_addr_ready); h_ar += 32'(io_axi_master_read_addr_valid && io_axi_master_read_addr_ready);
  end
