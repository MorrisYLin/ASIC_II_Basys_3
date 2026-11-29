`timescale 1ns / 1ps
// Divide-by-N clock divider

module clk_div #(
    parameter int N = 1024
) (
    input  logic clk_in,
    input  logic rst_n,
    output logic clk_out
);

  localparam int HALF = N / 2;
  localparam int CNT_W = (HALF > 1) ? $clog2(HALF) : 1;

  logic [CNT_W-1:0] cnt;

  always_ff @(posedge clk_in or negedge rst_n) begin
    if (!rst_n) begin
      cnt     <= '0;
      clk_out <= 1'b0;
    end else if (cnt == CNT_W'(HALF - 1)) begin
      cnt     <= '0;
      clk_out <= ~clk_out;
    end else begin
      cnt <= cnt + 1'b1;
    end
  end

endmodule
