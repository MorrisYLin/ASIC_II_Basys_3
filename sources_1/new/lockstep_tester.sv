`timescale 1ns / 1ps
// Golden-model lockstep tester (bonus).
//
// Per vector: LFSR -> {encdec, Kin, Din} -> golden AES_Comp (fixed clk_g) gives the
// expected Dout -> the same vector goes to the chip through asic_test_controller, which
// scans it in, runs it, scans Dout out and compares it with the golden Dout -> counters.
// This block runs in the chip clock domain (clk). Only golden_aes sits on clk_g.
//
// Vector source: 9 xorshift32 lanes (full period 2^32-1 each): 4 for Kin, 4 for Din,
// 1 for EncDec. Each lane has its own shift triple and its own seed derived from seed.

module lockstep_tester #(
    parameter logic [31:0] DEFAULT_SEED = 32'hA5A5_1234
) (
    input  logic         clk,
    input  logic         rst_n,
    // control (quasi-static; sampled while idle, run is level)
    input  logic         run,
    input  logic [ 31:0] vec_target,    // 0 = free-run until run drops
    input  logic [ 31:0] seed,          // 0 = DEFAULT_SEED
    input  logic         stop_on_err,   // freeze on first mismatch/timeout (ILA capture)
    input  logic         enc_only,
    input  logic         dec_only,
    // golden model (clk_g domain)
    output logic         g_req_tgl,
    input  logic         g_ack_tgl,
    output logic         g_encdec,
    output logic [127:0] g_kin,
    output logic [127:0] g_din,
    input  logic [127:0] g_dout,
    // asic_test_controller hookup
    output logic         tc_start,
    output logic         tc_encdec,
    output logic [127:0] tc_kin,
    output logic [127:0] tc_din,
    output logic [127:0] tc_dout_exp,
    input  logic         tc_done,
    input  logic         tc_correct,
    input  logic         tc_error,
    input  logic [127:0] tc_dout_got,
    // status / results
    output logic         busy,
    output logic         sel,           // registered: lockstep owns the test controller inputs
    output logic         finished,
    output logic         halted,        // stopped on an error (stop_on_err)
    output logic         mism_pulse,    // 1 clk: chip Dout != golden Dout
    output logic         tmo_pulse,     // 1 clk: chip handshake timeout
    output logic [ 31:0] vec_cnt,
    output logic [ 31:0] mism_cnt,      // vectors with wrong Dout
    output logic [ 31:0] tmo_cnt,       // vectors with no Dvld/Kvld (handshake timeout)
    output logic [ 31:0] bit_err_cnt,   // total wrong Dout bits
    output logic [ 31:0] first_bad_idx, // vector index of the first error (+1; 0 = none)
    output logic [127:0] last_bad_xor,  // chip_dout ^ golden_dout of the last mismatch
    output logic [ 31:0] last_bad_idx,
    output logic [  3:0] state_dbg
);

  typedef enum logic [3:0] {
    L_IDLE   = 4'd0,
    L_GEN    = 4'd1,
    L_GREQ   = 4'd2,
    L_GWAIT  = 4'd3,
    L_START  = 4'd4,
    L_WAIT   = 4'd5,
    L_EVAL   = 4'd6,
    L_NEXT   = 4'd7,
    L_HALT   = 4'd8,
    L_FINISH = 4'd9,
    L_POP    = 4'd10,
    L_INIT   = 4'd11,
    L_CMP    = 4'd12
  } lstate_t;

  lstate_t state;
  assign state_dbg = state;
  assign busy      = (state != L_IDLE);

  // xorshift32 lanes
  localparam int LANES = 9;
  // distinct full-period (a,b,c) triples, checked offline by GF(2) matrix order
  localparam int TA[LANES] = '{13, 5, 13, 1, 1, 2, 3, 7, 11};
  localparam int TB[LANES] = '{17, 17, 17, 3, 5, 5, 13, 1, 7};
  localparam int TC[LANES] = '{5, 13, 15, 10, 16, 15, 7, 9, 12};
  // per-lane seed offsets (odd constants); lanes use different recurrences, so the XOR
  // offsets do not create linear relations between lanes
  localparam logic [31:0] SOFF[LANES] = '{
      32'h9E3779B1, 32'h85EBCA77, 32'hC2B2AE3D, 32'h27D4EB2F, 32'h165667B1,
      32'hD3A2646D, 32'hFD7046C5, 32'hB55A4F09, 32'h68E31DA5
  };

  function automatic logic [31:0] xs(input logic [31:0] x, input int a, input int b,
                                      input int c);
    logic [31:0] y;
    y = x ^ (x << a);
    y = y ^ (y >> b);
    y = y ^ (y << c);
    return y;
  endfunction

  function automatic logic [31:0] lane_seed(input logic [31:0] s, input int i);
    logic [31:0] r;
    r = s ^ SOFF[i];
    return (r == 32'd0) ? 32'd1 : r;
  endfunction

  logic [31:0] lane[LANES];
  logic [31:0] seed_eff, seed_r;
  logic reached;
  logic [31:0] target_q;
  logic stop_q, enc_q, dec_q;
  (* ASYNC_REG = "TRUE" *) logic [1:0] ack_sync;  // golden ack toggle, 2-FF synchronised
  logic ack_q;  // last ack value that was consumed
  logic [127:0] bad_xor;

  assign seed_eff = (seed == 32'd0) ? DEFAULT_SEED : seed;

  logic [127:0] pop_sh;
  logic [7:0] pop_i;
  logic stop_pending;

  assign bad_xor = tc_dout_got ^ g_dout;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state         <= L_IDLE;
      for (int i = 0; i < LANES; i++) lane[i] <= 32'd1;
      g_req_tgl     <= 1'b0;
      ack_sync      <= '0;
      ack_q         <= 1'b0;
      g_encdec      <= 1'b0;
      g_kin         <= '0;
      g_din         <= '0;
      tc_start      <= 1'b0;
      tc_encdec     <= 1'b0;
      tc_kin        <= '0;
      tc_din        <= '0;
      tc_dout_exp   <= '0;
      sel           <= 1'b0;
      finished      <= 1'b0;
      halted        <= 1'b0;
      mism_pulse    <= 1'b0;
      tmo_pulse     <= 1'b0;
      vec_cnt       <= '0;
      mism_cnt      <= '0;
      tmo_cnt       <= '0;
      bit_err_cnt   <= '0;
      first_bad_idx <= '0;
      last_bad_xor  <= '0;
      last_bad_idx  <= '0;
      target_q      <= '0;
      stop_q        <= 1'b0;
      enc_q         <= 1'b0;
      dec_q         <= 1'b0;
      pop_sh        <= '0;
      seed_r        <= 32'd1;
      reached       <= 1'b0;
      pop_i         <= '0;
      stop_pending  <= 1'b0;
    end else begin
      tc_start   <= 1'b0;
      mism_pulse <= 1'b0;
      tmo_pulse  <= 1'b0;
      ack_sync   <= {ack_sync[0], g_ack_tgl};

      case (state)
        L_IDLE: begin
          if (run && !finished) begin
            seed_r        <= seed_eff;
            vec_cnt       <= '0;
            mism_cnt      <= '0;
            tmo_cnt       <= '0;
            bit_err_cnt   <= '0;
            first_bad_idx <= '0;
            last_bad_xor  <= '0;
            last_bad_idx  <= '0;
            halted        <= 1'b0;
            target_q      <= vec_target;
            stop_q        <= stop_on_err;
            enc_q         <= enc_only;
            dec_q         <= dec_only;
            sel           <= 1'b1;
            state         <= L_INIT;
          end else if (!run) begin
            finished <= 1'b0;  // re-arm for the next run
          end
        end

        // seed the lanes from the registered seed (keeps the control path short)
        L_INIT: begin
          for (int i = 0; i < LANES; i++) lane[i] <= lane_seed(seed_r, i);
          state <= L_GEN;
        end

        // latch the current LFSR word as the vector
        L_GEN: begin
          g_kin     <= {lane[3], lane[2], lane[1], lane[0]};
          g_din     <= {lane[7], lane[6], lane[5], lane[4]};
          g_encdec  <= dec_q ? 1'b1 : (enc_q ? 1'b0 : lane[8][16]);
          tc_kin    <= {lane[3], lane[2], lane[1], lane[0]};
          tc_din    <= {lane[7], lane[6], lane[5], lane[4]};
          tc_encdec <= dec_q ? 1'b1 : (enc_q ? 1'b0 : lane[8][16]);
          state     <= L_GREQ;
        end

        L_GREQ: begin
          g_req_tgl <= ~g_req_tgl;
          state     <= L_GWAIT;
        end

        // golden Dout is ready when ack toggles
        L_GWAIT: begin
          if (ack_sync[1] != ack_q) begin
            ack_q       <= ack_sync[1];
            tc_dout_exp <= g_dout;
            state       <= L_START;
          end
        end

        L_START: begin
          tc_start <= 1'b1;
          state    <= L_WAIT;
        end

        L_WAIT: begin
          if (tc_done) state <= L_EVAL;
        end

        L_EVAL: begin
          vec_cnt <= vec_cnt + 1'b1;
          if (tc_error) begin
            tmo_cnt   <= tmo_cnt + 1'b1;
            tmo_pulse <= 1'b1;
          end else if (!tc_correct) begin
            mism_cnt     <= mism_cnt + 1'b1;
            last_bad_xor <= bad_xor;
            mism_pulse   <= 1'b1;
          end
          if (tc_error || !tc_correct) begin
            last_bad_idx <= vec_cnt;
            if (first_bad_idx == 32'd0) first_bad_idx <= vec_cnt + 1'b1;
          end
          stop_pending <= (tc_error || !tc_correct) && stop_q;
          if (!tc_error && !tc_correct) begin
            pop_sh <= bad_xor;  // count wrong bits serially, mismatches are rare
            pop_i  <= '0;
            state  <= L_POP;
          end else if ((tc_error) && stop_q) state <= L_HALT;
          else state <= L_NEXT;
        end

        L_POP: begin
          bit_err_cnt <= bit_err_cnt + 32'(pop_sh[0]);
          pop_sh      <= pop_sh >> 1;
          pop_i       <= pop_i + 1'b1;
          if (pop_i == 8'd127) state <= stop_pending ? L_HALT : L_NEXT;
        end

        L_NEXT: begin
          for (int i = 0; i < LANES; i++) lane[i] <= xs(lane[i], TA[i], TB[i], TC[i]);
          reached <= (target_q != 32'd0 && vec_cnt >= target_q);
          state   <= L_CMP;
        end

        L_CMP: begin
          if (reached || !run) state <= L_FINISH;
          else state <= L_GEN;
        end

        L_HALT: begin
          halted <= 1'b1;
          if (!run) state <= L_FINISH;
        end

        L_FINISH: begin
          finished <= 1'b1;
          sel      <= 1'b0;
          state    <= L_IDLE;
        end

        default: state <= L_IDLE;
      endcase
    end
  end

endmodule
