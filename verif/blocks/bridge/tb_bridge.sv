// Random self-checking test of coral_npu_obi.sv: both directions run at the same time, with wait states and errors.
`timescale 1ns/1ps
module tb_bridge import croc_pkg::*; ();
  logic clk = 0, sclk = 0, rst_n = 0;
  // the models sample on sclk, 1 ns before the edge, and drive 2 ns later, so they never race with the design
  always begin #4 sclk = 1; #1 clk = 1; #4 sclk = 0; #1 clk = 0; end
  sbr_obi_req_t sreq = '0; sbr_obi_rsp_t srsp; mgr_obi_req_t mreq; mgr_obi_rsp_t mrsp = '0; logic irq;
  coral_npu_obi #(.sbr_req_t(sbr_obi_req_t), .sbr_rsp_t(sbr_obi_rsp_t), .mgr_req_t(mgr_obi_req_t), .mgr_rsp_t(mgr_obi_rsp_t))
    dut (.clk_i(clk), .rst_ni(rst_n), .testmode_i(1'b0), .sbr_req_i(sreq), .sbr_rsp_o(srsp), .mgr_req_o(mreq), .mgr_rsp_i(mrsp), .irq_o(irq));
  `define NPU dut.i_npu
  int errors = 0, n_cpu = 0; bit cpu_done = 0;

  // host memory behind the manager port
  logic [7:0] mem [1024]; bit pend = 0, perr, answer; logic [31:0] prd;
  initial begin
    foreach (mem[i]) mem[i] = 8'(i * 7 + 3);
    forever begin
      @(posedge sclk); answer = pend && `NPU.go(); mrsp.rvalid <= #2 answer;
      if (answer) begin mrsp.r.rdata <= #2 prd; mrsp.r.err <= #2 perr; pend = 0; end
      if (mreq.req && mrsp.gnt) begin
        if (pend) begin errors++; $display("ERROR two accesses in flight"); end
        pend = 1; perr = mreq.a.addr[11]; prd = $urandom;
        if (mreq.a.addr[31:12] != 20'h10000) begin errors++; $display("ERROR address %h", mreq.a.addr); end
        for (int b = 0; b < 4; b++) if (!perr) begin
          if (mreq.a.we) begin if (mreq.a.be[b]) mem[{mreq.a.addr[9:2], 2'(b)}] = mreq.a.wdata[8*b +: 8]; end
          else prd[8*b +: 8] = mem[{mreq.a.addr[9:2], 2'(b)}];
        end
      end
      mrsp.gnt <= #2 `NPU.go();
    end
  end

  // CPU side: random reads and writes over the window, compared with a copy
  logic [31:0] ref_s [256];
  task automatic cpu(input bit we, input logic [21:0] a, input logic [3:0] be, input logic [31:0] d);
    logic [31:0] x; logic id = 1'($urandom); bit bad = a[21:20] == 2'b11; int g = 0;
    sreq.req <= #2 1; sreq.a.addr <= #2 {10'h084, a}; sreq.a.we <= #2 we; sreq.a.be <= #2 be; sreq.a.wdata <= #2 d; sreq.a.aid <= #2 id;
    do @(posedge sclk); while (!srsp.gnt); sreq.req <= #2 0; sreq.a <= #2 '0;
    while (!srsp.rvalid) begin @(posedge sclk); if (++g > 2000) begin errors++; $display("ERROR no answer to the CPU"); $finish; end end
    x = ref_s[a[9:2]];
    if (srsp.r.err != bad || srsp.r.rid != id || (!we && !bad && srsp.r.rdata != x)) begin errors++; $display("ERROR CPU %s %h: %h err %0d id %0d, expected %h %0d %0d", we ? "write" : "read", a, srsp.r.rdata, srsp.r.err, srsp.r.rid, x, bad, id); end
    if (we && !bad) for (int b = 0; b < 4; b++) if (be[b]) ref_s[a[9:2]][8*b +: 8] = d[8*b +: 8];
    n_cpu++;
  endtask
  initial begin
    foreach (ref_s[i]) ref_s[i] = 32'hA5A50000 + i / 4;
    repeat (4) @(posedge sclk); rst_n <= #2 1; repeat (2) @(posedge sclk);
    void'($value$plusargs("n=%d", `NPU.NTRANS)); `NPU.start = 1;
    while (!`NPU.done || n_cpu < 500) begin
      cpu(1'($urandom), {($urandom % 8) == 0 ? 2'b11 : 2'($urandom % 3), 10'($urandom), 10'($urandom)}, 4'($urandom), $urandom);
      repeat ($urandom % 4) @(posedge sclk);
    end
    repeat (20) @(posedge sclk);
    for (int i = 0; i < 1024; i++) if (mem[i] != `NPU.ref_mem[i]) begin errors++; if (errors < 20) $display("ERROR host byte %0d is %h, expected %h", i, mem[i], `NPU.ref_mem[i]); end
    if (`NPU.h_aw != `NPU.n_wr || `NPU.h_ar != `NPU.n_rd) begin errors++; $display("ERROR addresses accepted: %0d writes %0d reads, issued %0d and %0d", `NPU.h_aw, `NPU.h_ar, `NPU.n_wr, `NPU.n_rd); end
    errors += `NPU.errors;
    $display("DONE writes=%0d reads=%0d with_errors=%0d cpu=%0d errors=%0d", `NPU.n_wr, `NPU.n_rd, `NPU.n_err, n_cpu, errors);
    $finish;
  end
  always @(negedge clk) if (rst_n && irq !== `NPU.io_halted) begin errors++; $display("ERROR interrupt does not follow halted"); end
  // no progress for 20 us is a hang
  int seen; always begin seen = `NPU.n_wr + `NPU.n_rd; #20us; if (!`NPU.done && seen == `NPU.n_wr + `NPU.n_rd) begin
    $display("DONE timeout errors=1 (cpu %0d wr %0d rd %0d, bridge states a %0d b %0d)", n_cpu, `NPU.n_wr, `NPU.n_rd, dut.a_q, dut.b_q);
    $finish; end end
endmodule
