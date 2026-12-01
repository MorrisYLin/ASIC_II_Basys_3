`timescale 1ns / 1ps
// Testbench for the autotest system

module tb_top;

  localparam real CLK_PERIOD = 10.0;
  localparam int N_TESTS = 32;
  localparam int AW = $clog2(N_TESTS);
  localparam string MEM_FILE = "aes_vectors.mem";

  logic clk = 1'b0;
  logic rst_n = 1'b0;

  // manual (VIO) side
  logic man_start = 1'b0;
  logic man_encdec = 1'b0;
  logic [127:0] man_kin = '0, man_din = '0, man_dout_exp = '0;
  logic auto_start = 1'b0;

  // controller
  logic tc_start, tc_encdec;
  logic [127:0] tc_kin, tc_din, tc_dout_exp, tc_dout_got;
  logic tc_busy, tc_done, tc_correct, tc_error;
  logic [3:0] tc_state;

  // autotest
  logic at_start, at_encdec;
  logic [127:0] at_kin, at_din, at_dout_exp;
  logic auto_busy, auto_done, all_pass;
  logic [N_TESTS-1:0] pass_fail;
  logic [AW:0] pass_count;
  logic [AW-1:0] cur_idx;
  logic bram_en;
  logic [AW-1:0] bram_addr;
  logic [511:0] bram_dout;

  // chip pins
  logic s_clk, s_update, s_in, s_out;
  logic RSTn, Krdy, Drdy, BSY, Kvld, Dvld;

  int n_pass = 0;
  int n_fail = 0;

  always #(CLK_PERIOD / 2) clk = ~clk;

  logic [511:0] rom[N_TESTS];
  logic [511:0] rom_q;

  initial $readmemh(MEM_FILE, rom);

  always_ff @(posedge clk) begin
    if (bram_en) begin
      rom_q     <= rom[bram_addr];
      bram_dout <= rom_q;
    end
  end

  // same vector mux as top
  always_comb begin
    if (auto_busy) begin
      tc_start    = at_start;
      tc_encdec   = at_encdec;
      tc_kin      = at_kin;
      tc_din      = at_din;
      tc_dout_exp = at_dout_exp;
    end else begin
      tc_start    = man_start;
      tc_encdec   = man_encdec;
      tc_kin      = man_kin;
      tc_din      = man_din;
      tc_dout_exp = man_dout_exp;
    end
  end

  aes_autotest #(
      .N_TESTS     (N_TESTS),
      .BRAM_LATENCY(2)
  ) u_autotest (
      .clk        (clk),
      .rst_n      (rst_n),
      .auto_start (auto_start),
      .auto_busy  (auto_busy),
      .auto_done  (auto_done),
      .pass_fail  (pass_fail),
      .pass_count (pass_count),
      .all_pass   (all_pass),
      .cur_idx    (cur_idx),
      .bram_en    (bram_en),
      .bram_addr  (bram_addr),
      .bram_dout  (bram_dout),
      .tc_start   (at_start),
      .tc_encdec  (at_encdec),
      .tc_kin     (at_kin),
      .tc_din     (at_din),
      .tc_dout_exp(at_dout_exp),
      .tc_busy    (tc_busy),
      .tc_done    (tc_done),
      .tc_correct (tc_correct)
  );

  asic_test_controller #(
      .SCAN_DIV (8),
      .PULSE_LEN(4)
  ) u_tc (
      .clk      (clk),
      .rst_n    (rst_n),
      .start    (tc_start),
      .encdec   (tc_encdec),
      .kin      (tc_kin),
      .din      (tc_din),
      .dout_exp (tc_dout_exp),
      .loop     (1'b0),
      .busy     (tc_busy),
      .done     (tc_done),
      .correct  (tc_correct),
      .error    (tc_error),
      .dout_got (tc_dout_got),
      .state_dbg(tc_state),
      .s_clk    (s_clk),
      .s_update (s_update),
      .s_in     (s_in),
      .s_out    (s_out),
      .RSTn     (RSTn),
      .Krdy     (Krdy),
      .Drdy     (Drdy),
      .BSY      (BSY),
      .Kvld     (Kvld),
      .Dvld     (Dvld)
  );

  emulated_asic u_asic (
      .s_clk   (s_clk),
      .s_update(s_update),
      .s_in    (s_in),
      .s_out   (s_out),
      .RSTn    (RSTn),
      .CLK     (clk),
      .Krdy    (Krdy),
      .Drdy    (Drdy),
      .BSY     (BSY),
      .Kvld    (Kvld),
      .Dvld    (Dvld)
  );

  task automatic check(input string name, input bit ok);
    if (ok) begin
      n_pass++;
      $display("[PASS] %s", name);
    end else begin
      n_fail++;
      $display("[FAIL] %s", name);
    end
  endtask

  task automatic run_auto(input logic [N_TESTS-1:0] exp_pf);
    @(posedge clk);
    auto_start <= 1'b1;
    @(posedge clk);
    auto_start <= 1'b0;
    do @(posedge clk); while (!auto_done);
    #1;
    $display("       pass_fail = %h, pass_count = %0d, all_pass = %0b", pass_fail, pass_count,
             all_pass);
    check($sformatf("auto run, expected pass_fail = %h", exp_pf),
          pass_fail === exp_pf && pass_count == $countones(exp_pf) &&
          all_pass === (exp_pf == '1) && !tc_error);
  endtask

  initial begin
    repeat (5) @(posedge clk);
    rst_n <= 1'b1;
    repeat (5) @(posedge clk);

    // 1. vectors as generated
    run_auto('1);

    // 2. corrupt the expected value of entries 5 and 20
    rom[5][0]  = ~rom[5][0];
    rom[20][0] = ~rom[20][0];
    run_auto(~((N_TESTS'(1) << 5) | (N_TESTS'(1) << 20)));

    // 3. manual FIPS-197 C.1 test through the VIO path
    @(posedge clk);
    man_encdec   <= 1'b0;
    man_kin      <= 128'h000102030405060708090a0b0c0d0e0f;
    man_din      <= 128'h00112233445566778899aabbccddeeff;
    man_dout_exp <= 128'h69c4e0d86a7b0430d8cdb78070b4c55a;
    man_start    <= 1'b1;
    @(posedge clk);
    man_start <= 1'b0;
    do @(posedge clk); while (!tc_done);
    #1;
    check("manual FIPS-197 C.1 after auto runs", tc_correct && !tc_error);

    if (n_fail == 0) $display("ALL %0d CHECKS PASSED", n_pass);
    else $display("%0d PASSED, %0d FAILED", n_pass, n_fail);
    $finish;
  end

  initial begin
    #20ms;
    $display("GLOBAL TIMEOUT: cur_idx=%0d tc_state=%0d", cur_idx, tc_state);
    $finish;
  end

endmodule
