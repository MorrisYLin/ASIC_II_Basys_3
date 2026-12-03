`timescale 1ns / 1ps
// Lab 2 top level

module top (
    input  logic        clk_100m,
    input  logic        btnC,
    output logic [15:0] led,
    // AES test PCB (PMOD JB/JC)
    output logic        CLK,
    output logic        RSTn,
    output logic        Krdy,
    output logic        Drdy,
    input  logic        BSY,
    input  logic        Kvld,
    input  logic        Dvld,
    output logic        s_clk,
    output logic        s_update,
    output logic        s_in,
    input  logic        s_out
);

  localparam int N_TESTS = 32;
  localparam int AW = $clog2(N_TESTS);
  localparam int SCAN_DIV = 8;  // s_clk = clk_core / (2*SCAN_DIV)
  localparam int PULSE_LEN = 4;  // Krdy / Drdy width in clk_core cycles

  // clocks / resets
  logic clk_sys, clk_ila, clk_ref, clk_core;
  logic fixed_locked, pll_locked;
  logic sys_arst_n, sys_rst_n;
  logic core_arst_n, core_rst_n;
  logic core_cdc_rst_n;

  // DRP
  logic [6:0] drp_daddr;
  logic [15:0] drp_di, drp_do;
  logic drp_den, drp_dwe, drp_drdy;
  logic pll_rst;

  // VIO (clk_sys domain)
  logic vio_rst, vio_start, vio_encdec, vio_cfg_start, vio_auto_start;
  logic vio_loop, loop_core;
  logic [127:0] vio_kin, vio_din, vio_dout_exp;
  logic [6:0] vio_m_ratio, vio_o_ratio;
  logic [5:0] vio_d_ratio;
  logic vio_start_rise, vio_auto_start_rise;
  logic cfg_busy, cfg_done, cfg_err;
  logic [31:0] freq_khz;
  logic tc_busy_s, tc_correct_s, tc_error_s, auto_busy_s, auto_done_s, all_pass_s;

  logic start_core, auto_start_core;
  logic tc_start, tc_encdec;
  logic [127:0] tc_kin, tc_din, tc_dout_exp;
  logic tc_busy, tc_done, tc_correct, tc_error;
  logic [127:0] tc_dout_got;
  logic [3:0] tc_state;
  logic [15:0] test_cnt;

  logic at_start, at_encdec;
  logic [127:0] at_kin, at_din, at_dout_exp;
  logic auto_busy, auto_done, all_pass;
  logic [N_TESTS-1:0] pass_fail;
  logic [AW:0] pass_count;
  logic [AW-1:0] cur_idx;
  logic bram_en;
  logic [AW-1:0] bram_addr;
  logic [511:0] bram_dout;

  // debug
  logic chip_clk_mon;
  logic clk_core_div;
  logic heartbeat;

  // Clocking
  clk_wiz_fixed u_clk_fixed (
      .clk_in1 (clk_100m),
      .reset   (btnC),
      .clk_out1(clk_sys),
      .clk_out2(clk_ila),
      .clk_out3(clk_ref),
      .locked  (fixed_locked)
  );

  clk_wiz_drp u_clk_drp (
      .clk_in1 (clk_ref),
      .reset   (pll_rst | ~fixed_locked),
      .clk_out1(clk_core),
      .locked  (pll_locked),
      .dclk    (clk_sys),
      .daddr   (drp_daddr),
      .den     (drp_den),
      .din     (drp_di),
      .dout    (drp_do),
      .drdy    (drp_drdy),
      .dwe     (drp_dwe)
  );

  // Resets
  assign sys_arst_n  = fixed_locked & ~btnC;
  assign core_arst_n = sys_arst_n & pll_locked & ~vio_rst;

  rst_sync u_rst_sys (
      .clk   (clk_sys),
      .arst_n(sys_arst_n),
      .rst_n (sys_rst_n)
  );

  rst_sync u_rst_core (
      .clk   (clk_core),
      .arst_n(core_arst_n),
      .rst_n (core_rst_n)
  );

  rst_sync u_rst_core_cdc (
      .clk   (clk_core),
      .arst_n(sys_arst_n),
      .rst_n (core_cdc_rst_n)
  );

  // Clock controller
  clk_controller u_clk_ctrl (
      .clk       (clk_sys),
      .rst_n     (sys_rst_n),
      .cfg_start (vio_cfg_start),
      .m_ratio   (vio_m_ratio),
      .o_ratio   (vio_o_ratio),
      .d_ratio   (vio_d_ratio),
      .cfg_busy  (cfg_busy),
      .cfg_done  (cfg_done),
      .cfg_err   (cfg_err),
      .daddr     (drp_daddr),
      .di        (drp_di),
      .dout      (drp_do),
      .den       (drp_den),
      .dwe       (drp_dwe),
      .drdy      (drp_drdy),
      .pll_rst   (pll_rst),
      .pll_locked(pll_locked)
  );

  freq_meter u_freq_meter (
      .clk_ref (clk_sys),
      .clk_meas(clk_core),
      .rst_n   (sys_rst_n),
      .freq_khz(freq_khz)
  );

  // VIO -> clk_core control pulses
  edge_det u_start_edge (
      .clk  (clk_sys),
      .rst_n(sys_rst_n),
      .d    (vio_start),
      .rise (vio_start_rise)
  );

  pulse_sync u_start_sync (
      .clk_a  (clk_sys),
      .rst_a_n(sys_rst_n),
      .pulse_a(vio_start_rise),
      .clk_b  (clk_core),
      .rst_b_n(core_cdc_rst_n),
      .pulse_b(start_core)
  );

  edge_det u_auto_edge (
      .clk  (clk_sys),
      .rst_n(sys_rst_n),
      .d    (vio_auto_start),
      .rise (vio_auto_start_rise)
  );

  pulse_sync u_auto_sync (
      .clk_a  (clk_sys),
      .rst_a_n(sys_rst_n),
      .pulse_a(vio_auto_start_rise),
      .clk_b  (clk_core),
      .rst_b_n(core_cdc_rst_n),
      .pulse_b(auto_start_core)
  );

  // power-test loop level (VIO -> clk_core)
  sync_2ff u_loop_sync (
      .clk(clk_core),
      .d  (vio_loop),
      .q  (loop_core)
  );

  // Test vector source: autotest while it runs, otherwise VIO
  always_comb begin
    if (auto_busy) begin
      tc_start    = at_start;
      tc_encdec   = at_encdec;
      tc_kin      = at_kin;
      tc_din      = at_din;
      tc_dout_exp = at_dout_exp;
    end else begin
      tc_start    = start_core;
      tc_encdec   = vio_encdec;
      tc_kin      = vio_kin;
      tc_din      = vio_din;
      tc_dout_exp = vio_dout_exp;
    end
  end

  // ASIC test controller, chip is on the test PCB
  asic_test_controller #(
      .SCAN_DIV (SCAN_DIV),
      .PULSE_LEN(PULSE_LEN)
  ) u_tc (
      .clk      (clk_core),
      .rst_n    (core_rst_n),
      .start    (tc_start),
      .encdec   (tc_encdec),
      .kin      (tc_kin),
      .din      (tc_din),
      .dout_exp (tc_dout_exp),
      .loop     (loop_core & ~auto_busy),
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

  // chip clock forwarded through the IOB ODDR (D1=1 on rise, D2=0 on fall)
  ODDR #(
      .DDR_CLK_EDGE("OPPOSITE_EDGE"),
      .INIT        (1'b0),
      .SRTYPE      ("SYNC")
  ) u_clk_oddr (
      .Q (CLK),
      .C (clk_core),
      .CE(1'b1),
      .D1(1'b1),
      .D2(1'b0),
      .R (1'b0),
      .S (1'b0)
  );

  always_ff @(posedge clk_core or negedge core_rst_n) begin
    if (!core_rst_n) test_cnt <= '0;
    else if (tc_done) test_cnt <= test_cnt + 1'b1;
  end

  // [Bonus] BRAM auto-tester
  aes_autotest #(
      .N_TESTS     (N_TESTS),
      .BRAM_LATENCY(2)
  ) u_autotest (
      .clk        (clk_core),
      .rst_n      (core_rst_n),
      .auto_start (auto_start_core),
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

  blk_mem_gen_0 u_bram (
      .clka (clk_core),
      .ena  (bram_en),
      .addra(bram_addr),
      .douta(bram_dout)
  );

  // Debug helpers
  always_ff @(posedge clk_core or negedge core_rst_n) begin
    if (!core_rst_n) chip_clk_mon <= 1'b0;
    else chip_clk_mon <= ~chip_clk_mon;
  end

  clk_div #(
      .N(1024)
  ) u_div1024 (
      .clk_in (clk_core),
      .rst_n  (core_rst_n),
      .clk_out(clk_core_div)
  );

  clk_div #(
      .N(2 ** 27)
  ) u_div_led (
      .clk_in (clk_core),
      .rst_n  (core_rst_n),
      .clk_out(heartbeat)
  );

  // single-bit status into the VIO clock domain
  sync_2ff #(
      .W(6)
  ) u_status_sync (
      .clk(clk_sys),
      .d  ({tc_busy, tc_correct, tc_error, auto_busy, auto_done, all_pass}),
      .q  ({tc_busy_s, tc_correct_s, tc_error_s, auto_busy_s, auto_done_s, all_pass_s})
  );

  // VIO
  vio_0 u_vio (
      .clk        (clk_sys),
      // monitors
      .probe_in0  (tc_busy_s),
      .probe_in1  (tc_correct_s),
      .probe_in2  (tc_error_s),
      .probe_in3  (tc_dout_got),
      .probe_in4  (test_cnt),
      .probe_in5  (tc_state),
      .probe_in6  (pll_locked),
      .probe_in7  (cfg_busy),
      .probe_in8  (cfg_done),
      .probe_in9  (cfg_err),
      .probe_in10 (freq_khz),
      .probe_in11 (auto_busy_s),
      .probe_in12 (auto_done_s),
      .probe_in13 (all_pass_s),
      .probe_in14 (pass_fail),
      .probe_in15 (pass_count),
      .probe_in16 (cur_idx),
      // controls
      .probe_out0 (vio_rst),
      .probe_out1 (vio_start),
      .probe_out2 (vio_encdec),
      .probe_out3 (vio_kin),
      .probe_out4 (vio_din),
      .probe_out5 (vio_dout_exp),
      .probe_out6 (vio_cfg_start),
      .probe_out7 (vio_m_ratio),
      .probe_out8 (vio_o_ratio),
      .probe_out9 (vio_d_ratio),
      .probe_out10(vio_auto_start),
      .probe_out11(vio_loop)
  );

  // ILA
  logic [10:0] ila_chip;
  logic [7:0] ila_ctrl;
  logic [17:0] ila_clk;
  logic [41:0] ila_auto;

  assign ila_chip = {
    Dvld,
    Kvld,
    BSY,
    Drdy,
    Krdy,
    chip_clk_mon,
    RSTn,
    s_out,
    s_in,
    s_update,
    s_clk
  };

  assign ila_ctrl = {
    tc_error,
    tc_correct,
    tc_done,
    tc_start,
    tc_state
  };

  assign ila_clk = {
    drp_daddr,
    drp_drdy,
    drp_dwe,
    drp_den,
    pll_rst,
    cfg_busy,
    pll_locked,
    clk_core_div,
    4'b0
  };

  assign ila_auto = {
    pass_fail,
    cur_idx,
    auto_done,
    auto_busy,
    vio_auto_start,
    vio_start,
    1'b0
  };

  ila_0 u_ila (
      .clk   (clk_ila),
      .probe0(ila_chip),
      .probe1(ila_ctrl),
      .probe2(ila_clk),
      .probe3(ila_auto)
  );

  // LEDs
  assign led[0]    = tc_correct;
  assign led[1]    = tc_error;
  assign led[2]    = tc_busy;
  assign led[3]    = pll_locked;
  assign led[4]    = cfg_done;
  assign led[5]    = cfg_err;
  assign led[6]    = auto_busy;
  assign led[7]    = auto_done;
  assign led[8]    = all_pass;
  assign led[14:9] = '0;
  assign led[15]   = heartbeat;

endmodule
