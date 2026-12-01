`timescale 1ns / 1ps
// Testbench for asic_test_controller

module tb_asic_test_controller #(
    parameter int PULSE_LEN = 4
);

  localparam real CLK_PERIOD = 10.0;
  localparam int SCAN_DIV = 4;
  localparam int TIMEOUT = 256;

  localparam logic [127:0] KEY_C1 = 128'h000102030405060708090a0b0c0d0e0f;
  localparam logic [127:0] PT_C1 = 128'h00112233445566778899aabbccddeeff;
  localparam logic [127:0] CT_C1 = 128'h69c4e0d86a7b0430d8cdb78070b4c55a;

  localparam logic [127:0] KEY_B = 128'h2b7e151628aed2a6abf7158809cf4f3c;
  localparam logic [127:0] PT_B = 128'h3243f6a8885a308d313198a2e0370734;
  localparam logic [127:0] CT_B = 128'h3925841d02dc09fbdc118597196a0b32;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic start = 1'b0;
  logic loop = 1'b0;
  logic encdec = 1'b0;
  logic [127:0] kin = '0, din = '0, dout_exp = '0;
  logic busy, done, correct, error;
  logic [127:0] dout_got;
  logic [3:0] state_dbg;

  logic s_clk, s_update, s_in, s_out;
  logic RSTn, Krdy, Drdy, BSY, Kvld, Dvld;
  logic Kvld_chip;
  logic block_kvld = 1'b0;

  int n_pass = 0;
  int n_fail = 0;

  always #(CLK_PERIOD / 2) clk = ~clk;

  assign Kvld = Kvld_chip & ~block_kvld;

  asic_test_controller #(
      .SCAN_DIV (SCAN_DIV),
      .PULSE_LEN(PULSE_LEN),
      .TIMEOUT  (TIMEOUT)
  ) u_dut (
      .clk      (clk),
      .rst_n    (rst_n),
      .start    (start),
      .encdec   (encdec),
      .kin      (kin),
      .din      (din),
      .dout_exp (dout_exp),
      .loop     (loop),
      .busy     (busy),
      .done     (done),
      .correct  (correct),
      .error    (error),
      .dout_got (dout_got),
      .state_dbg(state_dbg),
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
      .Kvld    (Kvld_chip),
      .Dvld    (Dvld)
  );

  // Apply one vector, wait for done, check correct / error.
  task automatic run_test(input string name, input logic ed, input logic [127:0] k,
                          input logic [127:0] d, input logic [127:0] e,
                          input logic exp_correct, input logic exp_error);
    @(posedge clk);
    encdec   <= ed;
    kin      <= k;
    din      <= d;
    dout_exp <= e;
    start    <= 1'b1;
    @(posedge clk);
    start <= 1'b0;
    do @(posedge clk); while (!done);
    #1;
    if (correct === exp_correct && error === exp_error) begin
      n_pass++;
      $display("[PASS] %-24s got=%h correct=%0b error=%0b", name, dout_got, correct, error);
    end else begin
      n_fail++;
      $display("[FAIL] %-24s got=%h correct=%0b error=%0b (expected correct=%0b error=%0b)",
               name, dout_got, correct, error, exp_correct, exp_error);
    end
  endtask

  // Power-test loop: chip must re-run back-to-back with no scan activity,
  // every result must be right, and clearing loop must end with done.
  task automatic run_loop(input string name, input logic ed, input logic [127:0] k,
                          input logic [127:0] d, input logic [127:0] e);
    int n_dvld = 0, n_bad = 0, n_sclk = 0, first = -1, last = -1;
    real period;
    @(posedge clk);
    encdec   <= ed;
    kin      <= k;
    din      <= d;
    dout_exp <= e;
    loop     <= 1'b1;
    start    <= 1'b1;
    @(posedge clk);
    start <= 1'b0;
    do @(posedge clk); while (state_dbg != 4'd12);
    for (int c = 0; c < 2000; c++) begin
      @(posedge clk);
      if (s_clk) n_sclk++;
      if (Dvld) begin
        if (u_asic.aes_Dout !== e) n_bad++;
        if (first < 0) first = c;
        last = c;
        n_dvld++;
      end
    end
    loop <= 1'b0;
    do @(posedge clk); while (!done);
    #1;
    period = (n_dvld > 1) ? real'(last - first) / (n_dvld - 1) : 0.0;
    if (n_dvld > 100 && n_bad == 0 && n_sclk == 0 && !correct && !error) begin
      n_pass++;
      $display("[PASS] %-24s %0d blocks, %.2f clk/block, bad=%0d", name, n_dvld, period, n_bad);
    end else begin
      n_fail++;
      $display("[FAIL] %-24s %0d blocks, %.2f clk/block, bad=%0d s_clk=%0d correct=%0b error=%0b",
               name, n_dvld, period, n_bad, n_sclk, correct, error);
    end
  endtask

  initial begin
    repeat (5) @(posedge clk);
    rst_n <= 1'b1;
    repeat (5) @(posedge clk);

    run_test("C.1 encrypt", 1'b0, KEY_C1, PT_C1, CT_C1, 1'b1, 1'b0);
    run_test("C.1 decrypt", 1'b1, KEY_C1, CT_C1, PT_C1, 1'b1, 1'b0);
    run_test("B encrypt", 1'b0, KEY_B, PT_B, CT_B, 1'b1, 1'b0);
    run_test("wrong expected", 1'b0, KEY_B, PT_B, ~CT_B, 1'b0, 1'b0);

    block_kvld = 1'b1;
    run_test("Kvld timeout", 1'b0, KEY_C1, PT_C1, CT_C1, 1'b0, 1'b1);
    block_kvld = 1'b0;

    run_test("recovery decrypt", 1'b1, KEY_B, CT_B, PT_B, 1'b1, 1'b0);

    run_loop("loop encrypt", 1'b0, KEY_C1, PT_C1, CT_C1);
    run_loop("loop decrypt", 1'b1, KEY_B, CT_B, PT_B);
    run_test("after loop encrypt", 1'b0, KEY_B, PT_B, CT_B, 1'b1, 1'b0);

    repeat (10) @(posedge clk);
    if (n_fail == 0) $display("ALL %0d TESTS PASSED", n_pass);
    else $display("%0d PASSED, %0d FAILED", n_pass, n_fail);
    $finish;
  end

  // Krdy / Drdy must be exactly PULSE_LEN wide (Drdy may stay up in S_LOOP)
  int krdy_run = 0, drdy_run = 0;
  always @(posedge clk) begin
    if (Krdy && Drdy) $error("Krdy and Drdy high together");
    if (!Krdy && krdy_run != 0 && krdy_run != PULSE_LEN)
      $error("Krdy pulse %0d cycles, expected %0d", krdy_run, PULSE_LEN);
    if (!Drdy && drdy_run != 0 && drdy_run < PULSE_LEN)
      $error("Drdy pulse %0d cycles, expected %0d", drdy_run, PULSE_LEN);
    if (Drdy && drdy_run >= PULSE_LEN && state_dbg != 4'd12)
      $error("Drdy high longer than %0d cycles outside loop", PULSE_LEN);
    krdy_run = Krdy ? krdy_run + 1 : 0;
    drdy_run = Drdy ? drdy_run + 1 : 0;
  end

  initial begin
    #2ms;
    $display("GLOBAL TIMEOUT: controller hung in state %0d", state_dbg);
    $finish;
  end

endmodule
