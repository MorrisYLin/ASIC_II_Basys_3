`timescale 1ns / 1ps
// Measures clk_meas frequency in kHz

module freq_meter #(
    parameter int REF_HZ  = 100_000_000,
    parameter int GATE_MS = 1
) (
    input  logic        clk_ref,
    input  logic        clk_meas,
    input  logic        rst_n,
    output logic [31:0] freq_khz
);

  localparam int GATE_CYCLES = REF_HZ / 1000 * GATE_MS;
  localparam int GATE_W = $clog2(GATE_CYCLES);

  logic [GATE_W-1:0] gate_cnt;
  logic gate_tgl;
  logic [31:0] meas_cnt;
  logic [31:0] meas_snap;
  logic snap_tgl;
  (* ASYNC_REG = "TRUE" *) logic [1:0] gate_sync;
  logic gate_q;
  (* ASYNC_REG = "TRUE" *) logic [1:0] snap_sync;
  logic snap_q;

  // clk_ref: gate timer
  always_ff @(posedge clk_ref or negedge rst_n) begin
    if (!rst_n) begin
      gate_cnt <= '0;
      gate_tgl <= 1'b0;
    end else if (gate_cnt == GATE_W'(GATE_CYCLES - 1)) begin
      gate_cnt <= '0;
      gate_tgl <= ~gate_tgl;
    end else begin
      gate_cnt <= gate_cnt + 1'b1;
    end
  end

  // clk_meas: count, snapshot on gate edge
  always_ff @(posedge clk_meas or negedge rst_n) begin
    if (!rst_n) begin
      gate_sync <= '0;
      gate_q    <= 1'b0;
      meas_cnt  <= '0;
      meas_snap <= '0;
      snap_tgl  <= 1'b0;
    end else begin
      gate_sync <= {gate_sync[0], gate_tgl};
      gate_q    <= gate_sync[1];
      if (gate_sync[1] ^ gate_q) begin
        meas_snap <= meas_cnt;
        meas_cnt  <= 32'd1;
        snap_tgl  <= ~snap_tgl;
      end else begin
        meas_cnt <= meas_cnt + 1'b1;
      end
    end
  end

  // clk_ref: capture snapshot
  always_ff @(posedge clk_ref or negedge rst_n) begin
    if (!rst_n) begin
      snap_sync <= '0;
      snap_q    <= 1'b0;
      freq_khz  <= '0;
    end else begin
      snap_sync <= {snap_sync[0], snap_tgl};
      snap_q    <= snap_sync[1];
      if (snap_sync[1] ^ snap_q) freq_khz <= meas_snap / GATE_MS;
    end
  end

endmodule
