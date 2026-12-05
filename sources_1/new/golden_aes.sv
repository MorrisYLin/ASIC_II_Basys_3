`timescale 1ns / 1ps
// Golden model: an unmodified AES_Comp on the FPGA, run on a fixed clock.
// Request/ack use toggle handshakes, so the clock that drives the chip can be swept
// while this block stays on clk_g. kin/din/encdec must stay stable from the req toggle
// until the ack toggle. dout holds its value until the next request.

module golden_aes #(
    parameter int TIMEOUT = 4096
) (
    input  logic         clk_g,
    input  logic         rst_g_n,
    // request side (clk_req domain, wrapped in 2-FF syncs here)
    input  logic         req_tgl,      // toggles to request one operation
    input  logic         encdec,       // 0 = encrypt, 1 = decrypt
    input  logic [127:0] kin,
    input  logic [127:0] din,
    output logic         ack_tgl,      // toggles when dout is valid
    output logic [127:0] dout,
    output logic         fail          // golden FSM timed out (should never happen)
);

  (* ASYNC_REG = "TRUE" *) logic [1:0] req_sync;
  logic req_q;  // last request value that was consumed
  logic new_req;

  always_ff @(posedge clk_g or negedge rst_g_n) begin
    if (!rst_g_n) begin
      req_sync <= '0;
    end else begin
      req_sync <= {req_sync[0], req_tgl};
    end
  end

  assign new_req = req_sync[1] ^ req_q;

  typedef enum logic [3:0] {
    G_IDLE,
    G_RESET,
    G_KEY,
    G_KEY_WAIT,
    G_DATA,
    G_BUSY,
    G_DONE
  } gstate_t;

  gstate_t state;

  logic [127:0] kin_q, din_q;
  logic         encdec_q;
  logic         aes_rst_n, krdy, drdy;
  logic [127:0] aes_dout;
  logic         bsy, kvld, dvld;
  logic [  3:0] rst_cnt;
  logic [ 15:0] wd;

  AES_Comp u_golden (
      .Kin   (kin_q),
      .Din   (din_q),
      .Dout  (aes_dout),
      .Krdy  (krdy),
      .Drdy  (drdy),
      .EncDec(encdec_q),
      .RSTn  (aes_rst_n),
      .EN    (1'b1),
      .CLK   (clk_g),
      .BSY   (bsy),
      .Kvld  (kvld),
      .Dvld  (dvld)
  );

  always_ff @(posedge clk_g or negedge rst_g_n) begin
    if (!rst_g_n) begin
      state     <= G_IDLE;
      kin_q     <= '0;
      din_q     <= '0;
      encdec_q  <= 1'b0;
      aes_rst_n <= 1'b0;
      req_q     <= 1'b0;
      krdy      <= 1'b0;
      drdy      <= 1'b0;
      dout      <= '0;
      ack_tgl   <= 1'b0;
      fail      <= 1'b0;
      rst_cnt   <= '0;
      wd        <= '0;
    end else begin
      krdy <= 1'b0;
      drdy <= 1'b0;
      wd   <= wd + 1'b1;

      case (state)
        G_IDLE: begin
          wd <= '0;
          if (new_req) begin
            req_q     <= req_sync[1];
            kin_q     <= kin;
            din_q     <= din;
            encdec_q  <= encdec;
            aes_rst_n <= 1'b0;  // reset between operations, like the chip controller does
            rst_cnt   <= '0;
            fail      <= 1'b0;
            state     <= G_RESET;
          end
        end

        G_RESET: begin
          rst_cnt <= rst_cnt + 1'b1;
          if (rst_cnt == 4'd3) begin
            aes_rst_n <= 1'b1;
            state     <= G_KEY;
          end
        end

        // Krdy until the key is accepted: encrypt sets Kvld at once, decrypt runs the key
        // schedule first (BSY high, Kvld when it ends)
        G_KEY: begin
          krdy  <= 1'b1;
          state <= G_KEY_WAIT;
        end

        G_KEY_WAIT: begin
          if (kvld) begin
            state <= G_DATA;
          end else if (wd == 16'(TIMEOUT)) begin
            fail  <= 1'b1;
            state <= G_DONE;
          end
        end

        G_DATA: begin
          if (!bsy) begin
            drdy  <= 1'b1;
            state <= G_BUSY;
          end else if (wd == 16'(TIMEOUT)) begin
            fail  <= 1'b1;
            state <= G_DONE;
          end
        end

        G_BUSY: begin
          if (dvld) begin
            dout  <= aes_dout;
            state <= G_DONE;
          end else if (wd == 16'(TIMEOUT)) begin
            fail  <= 1'b1;
            state <= G_DONE;
          end
        end

        G_DONE: begin
          ack_tgl <= ~ack_tgl;
          state   <= G_IDLE;
        end

        default: state <= G_IDLE;
      endcase
    end
  end

endmodule
