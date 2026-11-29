`timescale 1ns / 1ps
// Runs the BRAM test vectors through asic_test_controller

module aes_autotest #(
    parameter int N_TESTS      = 32,
    parameter int AW           = $clog2(N_TESTS),
    parameter int BRAM_LATENCY = 2
) (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               auto_start,
    output logic               auto_busy,
    output logic               auto_done,
    output logic [N_TESTS-1:0] pass_fail,
    output logic [     AW:0]   pass_count,
    output logic               all_pass,
    output logic [   AW-1:0]   cur_idx,
    // BRAM port A (Block Memory Generator, single-port ROM)
    output logic               bram_en,
    output logic [   AW-1:0]   bram_addr,
    input  logic [    511:0]   bram_dout,
    // vector to asic_test_controller
    output logic               tc_start,
    output logic               tc_encdec,
    output logic [    127:0]   tc_kin,
    output logic [    127:0]   tc_din,
    output logic [    127:0]   tc_dout_exp,
    input  logic               tc_busy,
    input  logic               tc_done,
    input  logic               tc_correct
);

  typedef enum logic [2:0] {
    S_IDLE      = 3'd0,
    S_READ      = 3'd1,
    S_READ_WAIT = 3'd2,
    S_RUN       = 3'd3,
    S_WAIT      = 3'd4,
    S_NEXT      = 3'd5,
    S_DONE      = 3'd6
  } state_t;

  state_t state;

  logic [1:0] lat_cnt;

  assign auto_busy = (state != S_IDLE);
  assign bram_en   = auto_busy;
  assign bram_addr = cur_idx;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state       <= S_IDLE;
      cur_idx     <= '0;
      lat_cnt     <= '0;
      auto_done   <= 1'b0;
      all_pass    <= 1'b0;
      pass_fail   <= '0;
      pass_count  <= '0;
      tc_start    <= 1'b0;
      tc_encdec   <= 1'b0;
      tc_kin      <= '0;
      tc_din      <= '0;
      tc_dout_exp <= '0;
    end else begin
      tc_start <= 1'b0;

      case (state)
        S_IDLE: begin
          if (auto_start) begin
            cur_idx    <= '0;
            pass_fail  <= '0;
            pass_count <= '0;
            auto_done  <= 1'b0;
            all_pass   <= 1'b0;
            state      <= S_READ;
          end
        end

        // bram_addr = cur_idx is stable from here on
        S_READ: begin
          lat_cnt <= '0;
          state   <= S_READ_WAIT;
        end

        S_READ_WAIT: begin
          if (lat_cnt == 2'(BRAM_LATENCY)) begin
            tc_encdec   <= bram_dout[384];
            tc_kin      <= bram_dout[383:256];
            tc_din      <= bram_dout[255:128];
            tc_dout_exp <= bram_dout[127:0];
            state       <= S_RUN;
          end else begin
            lat_cnt <= lat_cnt + 1'b1;
          end
        end

        S_RUN: begin
          if (!tc_busy) begin
            tc_start <= 1'b1;
            state    <= S_WAIT;
          end
        end

        S_WAIT: begin
          if (tc_done) begin
            pass_fail[cur_idx] <= tc_correct;
            pass_count         <= pass_count + (AW + 1)'(tc_correct);
            state              <= S_NEXT;
          end
        end

        S_NEXT: begin
          if (cur_idx == AW'(N_TESTS - 1)) begin
            state <= S_DONE;
          end else begin
            cur_idx <= cur_idx + 1'b1;
            state   <= S_READ;
          end
        end

        S_DONE: begin
          auto_done <= 1'b1;
          all_pass  <= (pass_count == (AW + 1)'(N_TESTS));
          state     <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
