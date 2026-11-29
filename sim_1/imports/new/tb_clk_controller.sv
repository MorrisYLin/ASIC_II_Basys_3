`timescale 1ps / 1ps
// Testbench for clk_controller

module tb_clk_controller;

  localparam real SYS_PERIOD_PS = 10_000.0;
  localparam real CLKIN_MHZ = 100.0;
  localparam real TOL = 0.005;

  logic clk_sys = 1'b0;
  logic rst_n = 1'b0;
  logic cfg_start = 1'b0;
  logic [6:0] m_ratio = 7'd10;
  logic [6:0] o_ratio = 7'd10;
  logic [5:0] d_ratio = 6'd1;
  logic cfg_busy, cfg_done, cfg_err;

  logic [6:0] daddr;
  logic [15:0] di, dout;
  logic den, dwe, drdy;
  logic pll_rst, pll_locked;
  logic clk_core, clkfb;

  int n_pass = 0;
  int n_fail = 0;

  always #(SYS_PERIOD_PS / 2) clk_sys = ~clk_sys;

  clk_controller u_dut (
      .clk       (clk_sys),
      .rst_n     (rst_n),
      .cfg_start (cfg_start),
      .m_ratio   (m_ratio),
      .o_ratio   (o_ratio),
      .d_ratio   (d_ratio),
      .cfg_busy  (cfg_busy),
      .cfg_done  (cfg_done),
      .cfg_err   (cfg_err),
      .daddr     (daddr),
      .di        (di),
      .dout      (dout),
      .den       (den),
      .dwe       (dwe),
      .drdy      (drdy),
      .pll_rst   (pll_rst),
      .pll_locked(pll_locked)
  );

  PLLE2_ADV #(
      .BANDWIDTH     ("OPTIMIZED"),
      .CLKIN1_PERIOD (10.0),
      .CLKFBOUT_MULT (10),
      .DIVCLK_DIVIDE (1),
      .CLKOUT0_DIVIDE(10)
  ) u_pll (
      .CLKOUT0 (clk_core),
      .CLKOUT1 (),
      .CLKOUT2 (),
      .CLKOUT3 (),
      .CLKOUT4 (),
      .CLKOUT5 (),
      .CLKFBOUT(clkfb),
      .LOCKED  (pll_locked),
      .CLKIN1  (clk_sys),
      .CLKIN2  (1'b0),
      .CLKINSEL(1'b1),
      .CLKFBIN (clkfb),
      .DADDR   (daddr),
      .DCLK    (clk_sys),
      .DEN     (den),
      .DI      (di),
      .DO      (dout),
      .DRDY    (drdy),
      .DWE     (dwe),
      .PWRDWN  (1'b0),
      .RST     (pll_rst)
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

  // Average CLKOUT0 frequency over 64 periods, in MHz
  task automatic measure_mhz(output real mhz);
    realtime t0, t1;
    repeat (4) @(posedge clk_core);
    t0 = $realtime;
    repeat (64) @(posedge clk_core);
    t1 = $realtime;
    mhz = 64.0 * 1.0e6 / (t1 - t0);
  endtask

  task automatic expect_freq(input string name, input real exp_mhz);
    real mhz;
    measure_mhz(mhz);
    $display("       %s: measured %0.3f MHz, expected %0.3f MHz", name, mhz, exp_mhz);
    check({name, " frequency"}, (mhz > exp_mhz * (1.0 - TOL)) && (mhz < exp_mhz * (1.0 + TOL)));
  endtask

  task automatic pulse_cfg_start(input int m, input int o, input int d);
    @(posedge clk_sys);
    m_ratio   <= 7'(m);
    o_ratio   <= 7'(o);
    d_ratio   <= 6'(d);
    cfg_start <= 1'b1;
    repeat (2) @(posedge clk_sys);
    cfg_start <= 1'b0;
  endtask

  task automatic reconfig(input int m, input int o, input int d);
    string name;
    real exp_mhz;
    name    = $sformatf("M=%0d O=%0d D=%0d", m, o, d);
    exp_mhz = CLKIN_MHZ * m / (d * o);
    pulse_cfg_start(m, o, d);
    wait (cfg_busy);
    do @(posedge clk_sys); while (cfg_busy);
    check({name, " cfg_done"}, cfg_done && !cfg_err);
    expect_freq(name, exp_mhz);
  endtask

  task automatic reconfig_invalid(input int m, input int o, input int d, input real keep_mhz);
    string name;
    name = $sformatf("reject M=%0d O=%0d D=%0d", m, o, d);
    pulse_cfg_start(m, o, d);
    repeat (5) @(posedge clk_sys);
    check({name, " cfg_err"}, cfg_err && !cfg_busy && !pll_rst);
    expect_freq(name, keep_mhz);
  endtask

  initial begin
    repeat (5) @(posedge clk_sys);
    rst_n <= 1'b1;

    wait (pll_locked);
    expect_freq("power-up M=10 O=10", 100.0);

    reconfig(12, 20, 1);
    reconfig(16, 8, 1);
    reconfig(8, 32, 1);
    reconfig(9, 7, 1);
    reconfig(16, 16, 2);

    reconfig_invalid(20, 10, 1, 50.0);
    reconfig_invalid(1, 10, 1, 50.0);
    reconfig_invalid(10, 0, 1, 50.0);

    reconfig(10, 10, 1);

    if (n_fail == 0) $display("ALL %0d CHECKS PASSED", n_pass);
    else $display("%0d PASSED, %0d FAILED", n_pass, n_fail);
    $finish;
  end

  initial begin
    #20ms;
    $display("GLOBAL TIMEOUT: cfg_busy=%0b pll_locked=%0b", cfg_busy, pll_locked);
    $finish;
  end

endmodule
