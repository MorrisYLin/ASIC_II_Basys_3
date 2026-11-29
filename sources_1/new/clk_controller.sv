`timescale 1ns / 1ps
// Reconfigures the PLLE2 M/O/D dividers through the DRP

module clk_controller #(
    parameter int CLKIN_MHZ     = 100,
    parameter int VCO_MIN_MHZ   = 800,
    parameter int VCO_MAX_MHZ   = 1600,
    parameter bit BANDWIDTH_LOW = 1'b0,
    parameter int LOCK_TIMEOUT  = 1_000_000
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        cfg_start,
    input  logic [ 6:0] m_ratio,
    input  logic [ 6:0] o_ratio,
    input  logic [ 5:0] d_ratio,
    output logic        cfg_busy,
    output logic        cfg_done,
    output logic        cfg_err,
    // DRP to clk_wiz_drp
    output logic [ 6:0] daddr,
    output logic [15:0] di,
    input  logic [15:0] dout,
    output logic        den,
    output logic        dwe,
    input  logic        drdy,
    output logic        pll_rst,
    input  logic        pll_locked
);

  // PLLE2 DRP register addresses
  localparam logic [6:0] ADDR_POWER = 7'h28;
  localparam logic [6:0] ADDR_CLKOUT0_1 = 7'h08;
  localparam logic [6:0] ADDR_CLKOUT0_2 = 7'h09;
  localparam logic [6:0] ADDR_DIVCLK = 7'h16;
  localparam logic [6:0] ADDR_CLKFB_1 = 7'h14;
  localparam logic [6:0] ADDR_CLKFB_2 = 7'h15;
  localparam logic [6:0] ADDR_LOCK_1 = 7'h18;
  localparam logic [6:0] ADDR_LOCK_2 = 7'h19;
  localparam logic [6:0] ADDR_LOCK_3 = 7'h1A;
  localparam logic [6:0] ADDR_FILT_1 = 7'h4E;
  localparam logic [6:0] ADDR_FILT_2 = 7'h4F;

  localparam int N_REGS = 11;
  localparam int LOCK_W = $clog2(LOCK_TIMEOUT + 1);

  // LOCK table (XAPP888), indexed by 64 - M
  localparam logic [64*40-1:0] LOCK_TABLE = {
    40'b00110_00110_1111101000_1111101001_0000000001,
    40'b00110_00110_1111101000_1111101001_0000000001,
    40'b01000_01000_1111101000_1111101001_0000000001,
    40'b01011_01011_1111101000_1111101001_0000000001,
    40'b01110_01110_1111101000_1111101001_0000000001,
    40'b10001_10001_1111101000_1111101001_0000000001,
    40'b10011_10011_1111101000_1111101001_0000000001,
    40'b10110_10110_1111101000_1111101001_0000000001,
    40'b11001_11001_1111101000_1111101001_0000000001,
    40'b11100_11100_1111101000_1111101001_0000000001,
    40'b11111_11111_1110000100_1111101001_0000000001,
    40'b11111_11111_1100111001_1111101001_0000000001,
    40'b11111_11111_1011101110_1111101001_0000000001,
    40'b11111_11111_1010111100_1111101001_0000000001,
    40'b11111_11111_1010001010_1111101001_0000000001,
    40'b11111_11111_1001110001_1111101001_0000000001,
    40'b11111_11111_1000111111_1111101001_0000000001,
    40'b11111_11111_1000100110_1111101001_0000000001,
    40'b11111_11111_1000001101_1111101001_0000000001,
    40'b11111_11111_0111110100_1111101001_0000000001,
    40'b11111_11111_0111011011_1111101001_0000000001,
    40'b11111_11111_0111000010_1111101001_0000000001,
    40'b11111_11111_0110101001_1111101001_0000000001,
    40'b11111_11111_0110010000_1111101001_0000000001,
    40'b11111_11111_0110010000_1111101001_0000000001,
    40'b11111_11111_0101110111_1111101001_0000000001,
    40'b11111_11111_0101011110_1111101001_0000000001,
    40'b11111_11111_0101011110_1111101001_0000000001,
    40'b11111_11111_0101000101_1111101001_0000000001,
    40'b11111_11111_0101000101_1111101001_0000000001,
    40'b11111_11111_0100101100_1111101001_0000000001,
    40'b11111_11111_0100101100_1111101001_0000000001,
    40'b11111_11111_0100101100_1111101001_0000000001,
    40'b11111_11111_0100010011_1111101001_0000000001,
    40'b11111_11111_0100010011_1111101001_0000000001,
    40'b11111_11111_0100010011_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001,
    40'b11111_11111_0011111010_1111101001_0000000001
  };

  // FILTER tables (XAPP888), indexed by 64 - M
  localparam logic [64*10-1:0] FILT_LOW_TABLE = {
    10'b0010_1111_00, 10'b0010_1111_00, 10'b0010_0111_00, 10'b0010_1101_00,
    10'b0010_0101_00, 10'b0010_0101_00, 10'b0010_1001_00, 10'b0010_1110_00,
    10'b0010_1110_00, 10'b0010_0001_00, 10'b0010_0001_00, 10'b0010_0110_00,
    10'b0010_0110_00, 10'b0010_0110_00, 10'b0010_0110_00, 10'b0010_1010_00,
    10'b0010_1010_00, 10'b0010_1010_00, 10'b0010_1010_00, 10'b0010_1100_00,
    10'b0010_1100_00, 10'b0010_1100_00, 10'b0010_1100_00, 10'b0010_1100_00,
    10'b0010_1100_00, 10'b0010_1100_00, 10'b0010_1100_00, 10'b0010_1100_00,
    10'b0010_1100_00, 10'b0010_1100_00, 10'b0010_0010_00, 10'b0010_0010_00,
    10'b0010_0010_00, 10'b0010_0010_00, 10'b0010_0010_00, 10'b0010_0010_00,
    10'b0010_0010_00, 10'b0010_0010_00, 10'b0010_0010_00, 10'b0010_0010_00,
    10'b0011_1100_00, 10'b0011_1100_00, 10'b0011_1100_00, 10'b0011_1100_00,
    10'b0011_1100_00, 10'b0011_1100_00, 10'b0011_1100_00, 10'b0010_0100_00,
    10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00,
    10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00,
    10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00,
    10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00
  };

  localparam logic [64*10-1:0] FILT_HIGH_TABLE = {
    10'b0011_0111_00, 10'b0011_0111_00, 10'b0101_1111_00, 10'b0111_1111_00,
    10'b0111_1011_00, 10'b1101_0111_00, 10'b1110_1011_00, 10'b1110_1101_00,
    10'b1111_1101_00, 10'b1111_0111_00, 10'b1111_1011_00, 10'b1111_1101_00,
    10'b1111_0011_00, 10'b1110_0101_00, 10'b1111_0101_00, 10'b1111_0101_00,
    10'b1111_0101_00, 10'b1111_0101_00, 10'b0111_0110_00, 10'b0111_0110_00,
    10'b0111_0110_00, 10'b0111_0110_00, 10'b0101_1100_00, 10'b0101_1100_00,
    10'b0101_1100_00, 10'b1100_0001_00, 10'b1100_0001_00, 10'b1100_0001_00,
    10'b1100_0001_00, 10'b1100_0001_00, 10'b1100_0001_00, 10'b1100_0001_00,
    10'b1100_0001_00, 10'b0100_0010_00, 10'b0100_0010_00, 10'b0100_0010_00,
    10'b0010_1000_00, 10'b0010_1000_00, 10'b0010_1000_00, 10'b0011_0100_00,
    10'b0010_1000_00, 10'b0010_1000_00, 10'b0010_1000_00, 10'b0010_1000_00,
    10'b0010_1000_00, 10'b0010_1000_00, 10'b0010_1000_00, 10'b0010_1000_00,
    10'b0010_1000_00, 10'b0010_1000_00, 10'b0010_1000_00, 10'b0010_1000_00,
    10'b0010_1000_00, 10'b0100_1100_00, 10'b0100_1100_00, 10'b0100_1100_00,
    10'b0100_1100_00, 10'b0100_1100_00, 10'b0100_1100_00, 10'b0100_1100_00,
    10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00, 10'b0010_0100_00
  };

  typedef enum logic [3:0] {
    S_IDLE       = 4'd0,
    S_ASSERT_RST = 4'd1,
    S_RD         = 4'd2,
    S_RD_WAIT    = 4'd3,
    S_WR         = 4'd4,
    S_WR_WAIT    = 4'd5,
    S_RELEASE    = 4'd6,
    S_WAIT_LOCK  = 4'd7,
    S_DONE       = 4'd8
  } state_t;

  state_t state;

  logic [6:0] m_q, o_q;
  logic [5:0] d_q;
  logic [3:0] reg_idx;
  logic [15:0] rd_data;
  logic [LOCK_W-1:0] lock_cnt;
  logic [6:0] m_s1, o_s1, m_s2, o_s2;
  logic [5:0] d_s1, d_s2;
  logic [2:0] cfg_start_d;
  logic cfg_start_rise;
  logic req_valid_c;
  logic req_valid;

  (* ASYNC_REG = "TRUE" *) logic [1:0] locked_sync;
  logic locked_s;

  logic [6:0] tbl_idx;
  logic [13:0] m_div, o_div, d_div;
  logic [39:0] lock_bits;
  logic [9:0] filt_bits;
  logic [6:0] cur_addr;
  logic [15:0] cur_mask, cur_bits;

  function automatic logic [13:0] div_encode(input logic [7:0] r);
    logic [6:0] hi, lo;
    if (r == 8'd1) return {1'b0, 1'b1, 6'd1, 6'd1};
    hi = r[7:1];
    lo = 7'(r - hi);
    return {r[0], 1'b0, hi[5:0], lo[5:0]};
  endfunction

  // Request validation: divider ranges and VCO range
  always_comb begin
    int vco_x_d;
    vco_x_d     = CLKIN_MHZ * int'(m_s1);
    req_valid_c = (m_s1 >= 7'd2) && (m_s1 <= 7'd64) &&
                  (o_s1 >= 7'd1) &&
                  (d_s1 >= 6'd1) && (d_s1 <= 6'd56) &&
                  (vco_x_d >= VCO_MIN_MHZ * int'(d_s1)) &&
                  (vco_x_d <= VCO_MAX_MHZ * int'(d_s1));
  end

  assign m_div     = div_encode({1'b0, m_q});
  assign o_div     = div_encode({1'b0, o_q});
  assign d_div     = div_encode({2'b00, d_q});
  assign tbl_idx   = 7'd64 - m_q;
  assign lock_bits = LOCK_TABLE[tbl_idx*40+:40];
  assign filt_bits = BANDWIDTH_LOW ? FILT_LOW_TABLE[tbl_idx*10+:10] : FILT_HIGH_TABLE[tbl_idx*10+:10];

  always_comb begin
    unique case (reg_idx)
      4'd0: {cur_addr, cur_mask, cur_bits} = {ADDR_POWER, 16'h0000, 16'hFFFF};
      4'd1: {cur_addr, cur_mask, cur_bits} = {ADDR_CLKOUT0_1, 16'h1000, 4'h0, o_div[11:0]};
      4'd2: {cur_addr, cur_mask, cur_bits} = {ADDR_CLKOUT0_2, 16'hFC00, 8'h00, o_div[13:12], 6'h00};
      4'd3: {cur_addr, cur_mask, cur_bits} = {ADDR_DIVCLK, 16'hC000, 2'h0, d_div[13:12], d_div[11:0]};
      4'd4: {cur_addr, cur_mask, cur_bits} = {ADDR_CLKFB_1, 16'h1000, 4'h0, m_div[11:0]};
      4'd5: {cur_addr, cur_mask, cur_bits} = {ADDR_CLKFB_2, 16'hFC00, 8'h00, m_div[13:12], 6'h00};
      4'd6: {cur_addr, cur_mask, cur_bits} = {ADDR_LOCK_1, 16'hFC00, 6'h00, lock_bits[29:20]};
      4'd7: {cur_addr, cur_mask, cur_bits} = {ADDR_LOCK_2, 16'h8000, 1'b0, lock_bits[34:30], lock_bits[9:0]};
      4'd8: {cur_addr, cur_mask, cur_bits} = {ADDR_LOCK_3, 16'h8000, 1'b0, lock_bits[39:35], lock_bits[19:10]};
      4'd9:
      {cur_addr, cur_mask, cur_bits} = {
        ADDR_FILT_1, 16'h66FF, filt_bits[9], 2'h0, filt_bits[8:7], 2'h0, filt_bits[6], 8'h00
      };
      4'd10:
      {cur_addr, cur_mask, cur_bits} = {
        ADDR_FILT_2,
        16'h666F,
        filt_bits[5],
        2'h0,
        filt_bits[4:3],
        2'h0,
        filt_bits[2:1],
        2'h0,
        filt_bits[0],
        4'h0
      };
      default: {cur_addr, cur_mask, cur_bits} = {ADDR_POWER, 16'hFFFF, 16'h0000};
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      locked_sync <= '0;
      cfg_start_d <= '0;
      m_s1        <= '0;
      o_s1        <= '0;
      d_s1        <= '0;
      m_s2        <= '0;
      o_s2        <= '0;
      d_s2        <= '0;
      req_valid   <= 1'b0;
    end else begin
      locked_sync <= {locked_sync[0], pll_locked};
      cfg_start_d <= {cfg_start_d[1:0], cfg_start};
      m_s1        <= m_ratio;
      o_s1        <= o_ratio;
      d_s1        <= d_ratio;
      m_s2        <= m_s1;
      o_s2        <= o_s1;
      d_s2        <= d_s1;
      req_valid   <= req_valid_c;
    end
  end

  assign locked_s       = locked_sync[1];
  assign cfg_start_rise = cfg_start_d[1] & ~cfg_start_d[2];
  assign cfg_busy       = (state != S_IDLE);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state    <= S_IDLE;
      m_q      <= '0;
      o_q      <= '0;
      d_q      <= '0;
      reg_idx  <= '0;
      rd_data  <= '0;
      lock_cnt <= '0;
      daddr    <= '0;
      di       <= '0;
      den      <= 1'b0;
      dwe      <= 1'b0;
      pll_rst  <= 1'b0;
      cfg_done <= 1'b0;
      cfg_err  <= 1'b0;
    end else begin
      den <= 1'b0;
      dwe <= 1'b0;

      case (state)
        S_IDLE: begin
          if (cfg_start_rise) begin
            if (req_valid) begin
              m_q      <= m_s2;
              o_q      <= o_s2;
              d_q      <= d_s2;
              cfg_done <= 1'b0;
              cfg_err  <= 1'b0;
              state    <= S_ASSERT_RST;
            end else begin
              cfg_err <= 1'b1;
            end
          end
        end

        S_ASSERT_RST: begin
          pll_rst <= 1'b1;
          reg_idx <= '0;
          state   <= S_RD;
        end

        S_RD: begin
          daddr <= cur_addr;
          den   <= 1'b1;
          state <= S_RD_WAIT;
        end

        S_RD_WAIT: begin
          if (drdy) begin
            rd_data <= dout;
            state   <= S_WR;
          end
        end

        S_WR: begin
          daddr <= cur_addr;
          di    <= (rd_data & cur_mask) | cur_bits;
          den   <= 1'b1;
          dwe   <= 1'b1;
          state <= S_WR_WAIT;
        end

        S_WR_WAIT: begin
          if (drdy) begin
            if (reg_idx == 4'(N_REGS - 1)) begin
              state <= S_RELEASE;
            end else begin
              reg_idx <= reg_idx + 1'b1;
              state   <= S_RD;
            end
          end
        end

        S_RELEASE: begin
          pll_rst  <= 1'b0;
          lock_cnt <= '0;
          state    <= S_WAIT_LOCK;
        end

        S_WAIT_LOCK: begin
          if (locked_s) begin
            state <= S_DONE;
          end else if (lock_cnt == LOCK_W'(LOCK_TIMEOUT - 1)) begin
            cfg_err <= 1'b1;
            state   <= S_IDLE;
          end else begin
            lock_cnt <= lock_cnt + 1'b1;
          end
        end

        S_DONE: begin
          cfg_done <= 1'b1;
          state    <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
