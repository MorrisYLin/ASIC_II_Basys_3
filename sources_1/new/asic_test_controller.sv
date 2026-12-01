`timescale 1ns / 1ps
// Scans in one test vector, runs the AES chip, scans out and compares

module asic_test_controller #(
    parameter int SCAN_DIV   = 8,
    parameter int PULSE_LEN  = 1,     // Krdy / Drdy width in clk cycles (keep < 11)
    parameter int RST_CYCLES = 8,
    parameter int TIMEOUT    = 1024
) (
    input  logic         clk,
    input  logic         rst_n,
    // test-vector interface (from VIO or aes_autotest)
    input  logic         start,
    input  logic         encdec,
    input  logic [127:0] kin,
    input  logic [127:0] din,
    input  logic [127:0] dout_exp,
    input  logic         loop,      // power test: re-run the vector until cleared, no scan out
    output logic         busy,
    output logic         done,
    output logic         correct,
    output logic         error,
    output logic [127:0] dout_got,
    output logic [  3:0] state_dbg,
    // chip pins (to emulated_asic / PMOD)
    output logic         s_clk,
    output logic         s_update,
    output logic         s_in,
    input  logic         s_out,
    output logic         RSTn,
    output logic         Krdy,
    output logic         Drdy,
    input  logic         BSY,
    input  logic         Kvld,
    input  logic         Dvld
);

  localparam int SCAN_IN_LEN = 258;
  localparam int SCAN_OUT_LEN = 128;
  localparam int DIV_W = (SCAN_DIV > 1) ? $clog2(SCAN_DIV) : 1;
  localparam int WAIT_MAX = (TIMEOUT > RST_CYCLES) ? TIMEOUT : RST_CYCLES;
  localparam int WAIT_W = $clog2(WAIT_MAX + 1);

  typedef enum logic [3:0] {
    S_IDLE       = 4'd0,
    S_RESET_CHIP = 4'd1,
    S_SCAN_IN    = 4'd2,
    S_LOAD       = 4'd3,
    S_KEY        = 4'd4,
    S_KEY_WAIT   = 4'd5,
    S_DATA       = 4'd6,
    S_DATA_WAIT  = 4'd7,
    S_CAPTURE    = 4'd8,
    S_SCAN_OUT   = 4'd9,
    S_COMPARE    = 4'd10,
    S_DONE       = 4'd11,
    S_LOOP       = 4'd12
  } state_t;

  state_t                             state;

  logic   [          SCAN_IN_LEN-1:0] shift_in_reg;
  logic   [                    127:0] exp_q;
  logic   [$clog2(SCAN_IN_LEN+1)-1:0] bit_cnt;
  logic   [                DIV_W-1:0] div_cnt;
  logic   [               WAIT_W-1:0] wait_cnt;
  logic                               scan_active;
  logic                               tick;

  logic s_out_q, Kvld_q, Dvld_q;
  logic kvld_seen;  // Kvld can return while Krdy is still held

  assign state_dbg = state;
  assign busy      = (state != S_IDLE);
  assign s_in      = shift_in_reg[SCAN_IN_LEN-1];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s_out_q <= 1'b0;
      Kvld_q  <= 1'b0;
      Dvld_q  <= 1'b0;
    end else begin
      s_out_q <= s_out;
      Kvld_q  <= Kvld;
      Dvld_q  <= Dvld;
    end
  end

  assign scan_active = (state == S_SCAN_IN) || (state == S_LOAD) ||
                         (state == S_CAPTURE) || (state == S_SCAN_OUT);
  assign tick = (div_cnt == DIV_W'(SCAN_DIV - 1));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) div_cnt <= '0;
    else if (!scan_active || tick) div_cnt <= '0;
    else div_cnt <= div_cnt + 1'b1;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state        <= S_IDLE;
      RSTn         <= 1'b0;
      Krdy         <= 1'b0;
      Drdy         <= 1'b0;
      s_clk        <= 1'b0;
      s_update     <= 1'b0;
      shift_in_reg <= '0;
      exp_q        <= '0;
      bit_cnt      <= '0;
      wait_cnt     <= '0;
      kvld_seen    <= 1'b0;
      done         <= 1'b0;
      correct      <= 1'b0;
      error        <= 1'b0;
      dout_got     <= '0;
    end else begin
      done <= 1'b0;
      Krdy <= 1'b0;
      Drdy <= 1'b0;

      case (state)
        S_IDLE: begin
          RSTn     <= 1'b1;
          s_clk    <= 1'b0;
          s_update <= 1'b0;
          if (start) begin
            shift_in_reg <= {din, kin, encdec, 1'b1};
            exp_q        <= dout_exp;
            correct      <= 1'b0;
            error        <= 1'b0;
            dout_got     <= '0;
            RSTn         <= 1'b0;
            wait_cnt     <= '0;
            state        <= S_RESET_CHIP;
          end
        end

        S_RESET_CHIP: begin
          if (wait_cnt == WAIT_W'(RST_CYCLES - 1)) begin
            RSTn    <= 1'b1;
            bit_cnt <= '0;
            state   <= S_SCAN_IN;
          end else begin
            wait_cnt <= wait_cnt + 1'b1;
          end
        end

        S_SCAN_IN: begin
          if (tick) begin
            if (!s_clk) begin
              s_clk <= 1'b1;
            end else begin
              s_clk <= 1'b0;
              if (bit_cnt == SCAN_IN_LEN - 1) begin
                s_update <= 1'b1;
                state    <= S_LOAD;
              end else begin
                bit_cnt      <= bit_cnt + 1'b1;
                shift_in_reg <= shift_in_reg << 1;
              end
            end
          end
        end

        // one s_clk pulse with s_update = 1: scan_reg -> AES inputs
        S_LOAD: begin
          if (tick) begin
            if (!s_clk) begin
              s_clk <= 1'b1;
            end else begin
              s_clk     <= 1'b0;
              s_update  <= 1'b0;
              wait_cnt  <= '0;
              kvld_seen <= 1'b0;
              state     <= S_KEY;
            end
          end
        end

        // hold Krdy for PULSE_LEN cycles
        S_KEY: begin
          Krdy <= 1'b1;
          if (Kvld_q) kvld_seen <= 1'b1;
          if (wait_cnt == WAIT_W'(PULSE_LEN - 1)) begin
            wait_cnt <= '0;
            state    <= (kvld_seen || Kvld_q) ? S_DATA : S_KEY_WAIT;
          end else begin
            wait_cnt <= wait_cnt + 1'b1;
          end
        end

        S_KEY_WAIT: begin
          if (Kvld_q) begin
            wait_cnt <= '0;
            state    <= S_DATA;
          end else if (wait_cnt == WAIT_W'(TIMEOUT - 1)) begin
            error <= 1'b1;
            state <= S_DONE;
          end else begin
            wait_cnt <= wait_cnt + 1'b1;
          end
        end

        // hold Drdy for PULSE_LEN cycles (chip ignores it once BSY is up)
        S_DATA: begin
          Drdy <= 1'b1;
          if (wait_cnt == WAIT_W'(PULSE_LEN - 1)) begin
            wait_cnt <= '0;
            state    <= loop ? S_LOOP : S_DATA_WAIT;
          end else begin
            wait_cnt <= wait_cnt + 1'b1;
          end
        end

        // power test: hold Drdy so the core restarts the same block as soon as BSY drops
        S_LOOP: begin
          Drdy <= loop;
          if (!loop) state <= S_DONE;
        end

        S_DATA_WAIT: begin
          if (Dvld_q) begin
            s_update <= 1'b1;
            state    <= S_CAPTURE;
          end else if (wait_cnt == WAIT_W'(TIMEOUT - 1)) begin
            error <= 1'b1;
            state <= S_DONE;
          end else begin
            wait_cnt <= wait_cnt + 1'b1;
          end
        end

        S_CAPTURE: begin
          if (tick) begin
            if (!s_clk) begin
              s_clk <= 1'b1;
            end else begin
              s_clk    <= 1'b0;
              s_update <= 1'b0;
              bit_cnt  <= '0;
              state    <= S_SCAN_OUT;
            end
          end
        end

        // sample s_out before each rising edge, Dout[127] first
        S_SCAN_OUT: begin
          if (tick) begin
            if (!s_clk) begin
              dout_got <= {dout_got[126:0], s_out_q};
              if (bit_cnt == SCAN_OUT_LEN - 1) state <= S_COMPARE;
              else s_clk <= 1'b1;
            end else begin
              s_clk   <= 1'b0;
              bit_cnt <= bit_cnt + 1'b1;
            end
          end
        end

        S_COMPARE: begin
          correct <= (dout_got == exp_q);
          state   <= S_DONE;
        end

        S_DONE: begin
          done  <= 1'b1;
          state <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
