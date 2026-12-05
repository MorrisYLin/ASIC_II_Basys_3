`timescale 1ns / 1ps
// Lockstep bonus testbench: emulated chip vs golden model, with injected scan-out faults

module tb_lockstep;

  localparam int N_VEC = 60;

  logic clk_core = 1'b0;  // chip-side clock
  logic clk_g = 1'b0;  // golden clock, unrelated to clk_core
  logic rst_n = 1'b0;
  always #5.0 clk_core = ~clk_core;
  always #3.7 clk_g = ~clk_g;

  logic rst_g_n = 1'b0;

  // control
  logic run = 1'b0;
  logic [31:0] vec_target = N_VEC;
  logic [31:0] seed = 32'd0;
  logic stop_on_err = 1'b0;
  logic enc_only = 1'b0, dec_only = 1'b0;

  // golden hookup
  logic g_req_tgl, g_ack_tgl, g_encdec, g_fail;
  logic [127:0] g_kin, g_din, g_dout;

  // tc hookup
  logic tc_start, tc_encdec, tc_busy, tc_done, tc_correct, tc_error;
  logic [127:0] tc_kin, tc_din, tc_dout_exp, tc_dout_got;
  logic [3:0] tc_state;

  // chip pins
  logic s_clk, s_update, s_in, s_out_chip, s_out;
  logic RSTn, Krdy, Drdy, BSY, Kvld, Dvld, CLK;

  // lockstep outputs
  logic ls_busy, ls_finished, ls_halted, mism_pulse, tmo_pulse;
  logic [31:0] vec_cnt, mism_cnt, tmo_cnt, bit_err_cnt, first_bad_idx, last_bad_idx;
  logic [127:0] last_bad_xor;
  logic [3:0] ls_state;

  // fault injection: flip one scan-out bit on selected vectors
  logic [31:0] inj_mask = 32'h0;  // bit n set: corrupt vector n (n < 32)
  logic [ 7:0] so_cnt = '0;
  logic        flip;
  always_ff @(posedge s_clk) begin
    if (tc_state == 4'd9) so_cnt <= so_cnt + 1'b1;
    else so_cnt <= '0;
  end
  assign flip = (tc_state == 4'd9) && (so_cnt == 8'd10) && (vec_cnt < 32) && inj_mask[vec_cnt[4:0]];
  assign s_out = s_out_chip ^ flip;

  lockstep_tester u_ls (
      .clk(clk_core), .rst_n(rst_n),
      .run(run), .vec_target(vec_target), .seed(seed), .stop_on_err(stop_on_err),
      .enc_only(enc_only), .dec_only(dec_only),
      .g_req_tgl(g_req_tgl), .g_ack_tgl(g_ack_tgl), .g_encdec(g_encdec),
      .g_kin(g_kin), .g_din(g_din), .g_dout(g_dout),
      .tc_start(tc_start), .tc_encdec(tc_encdec), .tc_kin(tc_kin), .tc_din(tc_din),
      .tc_dout_exp(tc_dout_exp), .tc_done(tc_done), .tc_correct(tc_correct),
      .tc_error(tc_error), .tc_dout_got(tc_dout_got),
      .busy(ls_busy), .sel(), .finished(ls_finished), .halted(ls_halted),
      .mism_pulse(mism_pulse), .tmo_pulse(tmo_pulse),
      .vec_cnt(vec_cnt), .mism_cnt(mism_cnt), .tmo_cnt(tmo_cnt),
      .bit_err_cnt(bit_err_cnt), .first_bad_idx(first_bad_idx),
      .last_bad_xor(last_bad_xor), .last_bad_idx(last_bad_idx), .state_dbg(ls_state)
  );

  // directed use of the golden port (before the lockstep run) for the FIPS-197 check
  logic         man_req_tgl = 1'b0;
  logic         man_sel = 1'b1;
  logic         man_encdec = 1'b0;
  logic [127:0] man_kin = '0, man_din = '0;

  golden_aes u_gold (
      .clk_g(clk_g), .rst_g_n(rst_g_n),
      .req_tgl(man_sel ? man_req_tgl : g_req_tgl),
      .encdec(man_sel ? man_encdec : g_encdec),
      .kin(man_sel ? man_kin : g_kin),
      .din(man_sel ? man_din : g_din),
      .ack_tgl(g_ack_tgl), .dout(g_dout), .fail(g_fail)
  );

  asic_test_controller #(.SCAN_DIV(2), .PULSE_LEN(4)) u_tc (
      .clk(clk_core), .rst_n(rst_n),
      .start(tc_start), .encdec(tc_encdec), .kin(tc_kin), .din(tc_din),
      .dout_exp(tc_dout_exp), .loop(1'b0),
      .busy(tc_busy), .done(tc_done), .correct(tc_correct), .error(tc_error),
      .dout_got(tc_dout_got), .state_dbg(tc_state),
      .s_clk(s_clk), .s_update(s_update), .s_in(s_in), .s_out(s_out),
      .RSTn(RSTn), .Krdy(Krdy), .Drdy(Drdy), .BSY(BSY), .Kvld(Kvld), .Dvld(Dvld)
  );

  assign CLK = clk_core;
  emulated_asic u_chip (
      .s_clk(s_clk), .s_update(s_update), .s_in(s_in), .s_out(s_out_chip),
      .RSTn(RSTn), .CLK(CLK), .Krdy(Krdy), .Drdy(Drdy), .BSY(BSY), .Kvld(Kvld), .Dvld(Dvld)
  );

  int errors = 0;
  task automatic check(input string what, input logic ok);
    if (!ok) begin
      errors++;
      $display("FAIL: %s", what);
    end else $display("pass: %s", what);
  endtask

  task automatic golden_op(input logic ed, input logic [127:0] k, input logic [127:0] d);
    logic ack0;
    ack0 = g_ack_tgl;
    man_encdec = ed; man_kin = k; man_din = d;
    @(posedge clk_g);
    man_req_tgl = ~man_req_tgl;
    wait (g_ack_tgl != ack0);
    @(posedge clk_g);
  endtask

  task automatic run_lockstep(input int n);
    vec_target = n;
    @(posedge clk_core);
    run = 1'b1;
    wait (ls_finished);
    @(posedge clk_core);
    run = 1'b0;
    repeat (4) @(posedge clk_core);
  endtask

  initial begin
    repeat (10) @(posedge clk_core);
    rst_n = 1'b1;
    rst_g_n = 1'b1;
    repeat (10) @(posedge clk_core);

    // 1) golden model against FIPS-197 Appendix B
    golden_op(1'b0, 128'h2B7E151628AED2A6ABF7158809CF4F3C, 128'h3243F6A8885A308D313198A2E0370734);
    check("golden encrypt = FIPS-197 ciphertext", g_dout == 128'h3925841D02DC09FBDC118597196A0B32);
    golden_op(1'b1, 128'h2B7E151628AED2A6ABF7158809CF4F3C, 128'h3925841D02DC09FBDC118597196A0B32);
    check("golden decrypt returns plaintext", g_dout == 128'h3243F6A8885A308D313198A2E0370734);
    check("golden did not time out", !g_fail);
    man_sel = 1'b0;

    // 2) clean run: no errors expected
    run_lockstep(N_VEC);
    $display("clean run: vec=%0d mism=%0d tmo=%0d bit_err=%0d", vec_cnt, mism_cnt, tmo_cnt, bit_err_cnt);
    check("clean: vec_cnt == N_VEC", vec_cnt == N_VEC);
    check("clean: zero mismatches", mism_cnt == 0 && tmo_cnt == 0 && bit_err_cnt == 0);

    // 3) one-bit faults on vectors 3, 7 and 20
    inj_mask = (32'd1 << 3) | (32'd1 << 7) | (32'd1 << 20);
    run_lockstep(N_VEC);
    $display("faulty run: vec=%0d mism=%0d tmo=%0d bit_err=%0d first_bad=%0d last_bad=%0d xor=%h",
             vec_cnt, mism_cnt, tmo_cnt, bit_err_cnt, first_bad_idx, last_bad_idx, last_bad_xor);
    check("fault: 3 mismatches caught", mism_cnt == 3);
    check("fault: 3 wrong bits in total", bit_err_cnt == 3);
    check("fault: first bad is vector 3 (+1)", first_bad_idx == 4);
    check("fault: last bad is vector 20", last_bad_idx == 20);
    check("fault: last xor has one bit", $countones(last_bad_xor) == 1);

    // 4) same seed -> same sequence (deterministic): faults hit the same vectors
    run_lockstep(N_VEC);
    check("repeat: deterministic mismatches", mism_cnt == 3 && first_bad_idx == 4);

    // 5) stop on first error
    stop_on_err = 1'b1;
    vec_target = N_VEC;
    @(posedge clk_core);
    run = 1'b1;
    wait (ls_halted);
    check("halt: stopped at vector 3", vec_cnt == 4 && mism_cnt == 1);
    run = 1'b0;
    wait (!ls_busy);
    repeat (4) @(posedge clk_core);
    stop_on_err = 1'b0;
    inj_mask = '0;

    // 6) encrypt-only and decrypt-only runs
    enc_only = 1'b1;
    run_lockstep(10);
    $display("enc only: vec=%0d mism=%0d tmo=%0d", vec_cnt, mism_cnt, tmo_cnt); check("enc only clean", mism_cnt == 0 && vec_cnt == 10);
    enc_only = 1'b0; dec_only = 1'b1;
    run_lockstep(10);
    check("dec only clean", mism_cnt == 0 && vec_cnt == 10);
    dec_only = 1'b0;

    // 7) different seed gives a different vector stream
    begin
      logic [127:0] k_a;
      seed = 32'h0000_0001;
      vec_target = 1;
      @(posedge clk_core); run = 1'b1; wait (ls_finished); k_a = g_kin; run = 1'b0;
      repeat (4) @(posedge clk_core);
      seed = 32'h0000_0002;
      @(posedge clk_core); run = 1'b1; wait (ls_finished); run = 1'b0;
      check("seeds give different vectors", g_kin != k_a);
    end

    if (errors == 0) $display("ALL TESTS PASSED");
    else $display("%0d TESTS FAILED", errors);
    $finish;
  end

  initial begin
    #200ms;
    $display("TIMEOUT");
    $finish;
  end

endmodule
