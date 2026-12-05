`timescale 1ns / 1ps
// CDC helpers: 2-FF sync, edge detect, pulse sync, reset sync

module sync_2ff #(
    parameter int W = 1
) (
    input  logic         clk,
    input  logic [W-1:0] d,
    output logic [W-1:0] q
);

  (* ASYNC_REG = "TRUE" *) logic [W-1:0] meta, sync;

  always_ff @(posedge clk) begin
    meta <= d;
    sync <= meta;
  end

  assign q = sync;

endmodule

module edge_det (
    input  logic clk,
    input  logic rst_n,
    input  logic d,
    output logic rise
);

  logic d_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) d_q <= 1'b0;
    else d_q <= d;
  end

  assign rise = d & ~d_q;

endmodule

module pulse_sync (
    input  logic clk_a,
    input  logic rst_a_n,
    input  logic pulse_a,
    input  logic clk_b,
    input  logic rst_b_n,
    output logic pulse_b
);

  logic tgl_a;
  (* ASYNC_REG = "TRUE" *) logic [1:0] tgl_sync;
  logic tgl_b_q;

  always_ff @(posedge clk_a or negedge rst_a_n) begin
    if (!rst_a_n) tgl_a <= 1'b0;
    else if (pulse_a) tgl_a <= ~tgl_a;
  end

  always_ff @(posedge clk_b or negedge rst_b_n) begin
    if (!rst_b_n) begin
      tgl_sync <= '0;
      tgl_b_q  <= 1'b0;
    end else begin
      tgl_sync <= {tgl_sync[0], tgl_a};
      tgl_b_q  <= tgl_sync[1];
    end
  end

  assign pulse_b = tgl_sync[1] ^ tgl_b_q;

endmodule

module rst_sync (
    input  logic clk,
    input  logic arst_n,
    output logic rst_n
);

  (* ASYNC_REG = "TRUE" *) logic [1:0] sync;

  always_ff @(posedge clk or negedge arst_n) begin
    if (!arst_n) sync <= '0;
    else sync <= {sync[0], 1'b1};
  end

  assign rst_n = sync[1];

endmodule

// Multi-bit sync for slowly changing values: 2-FF sync, then accept a new value only
// when two consecutive samples agree (a bus changing during sampling is rejected)
module stable_sync #(
    parameter int W = 32
) (
    input  logic         clk,
    input  logic [W-1:0] d,
    output logic [W-1:0] q
);

  logic [W-1:0] s, prev;

  sync_2ff #(
      .W(W)
  ) u_s (
      .clk(clk),
      .d  (d),
      .q  (s)
  );

  always_ff @(posedge clk) begin
    prev <= s;
    if (s == prev) q <= s;
  end

endmodule
