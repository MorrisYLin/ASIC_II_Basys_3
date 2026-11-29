`timescale 1ns / 1ps
// Emulated AES chip: scan_chain + AES_Comp, ports match the chip pins

module emulated_asic (
    // scan interface
    input  logic s_clk,
    input  logic s_update,
    input  logic s_in,
    output logic s_out,
    // core control / handshake
    input  logic RSTn,
    input  logic CLK,
    input  logic Krdy,
    input  logic Drdy,
    output logic BSY,
    output logic Kvld,
    output logic Dvld
);

    logic         aes_EN;
    logic         aes_EncDec;
    logic [127:0] aes_Kin;
    logic [127:0] aes_Din;
    logic [127:0] aes_Dout;

    scan_chain u_scan_chain (
        .s_clk      (s_clk),
        .s_rst_n    (RSTn),
        .s_update   (s_update),
        .s_in       (s_in),
        .s_out      (s_out),
        .aes_EN     (aes_EN),
        .aes_EncDec (aes_EncDec),
        .aes_Kin    (aes_Kin),
        .aes_Din    (aes_Din),
        .aes_Dout   (aes_Dout)
    );

    AES_Comp u_aes (
        .Kin    (aes_Kin),
        .Din    (aes_Din),
        .Dout   (aes_Dout),
        .Krdy   (Krdy),
        .Drdy   (Drdy),
        .EncDec (aes_EncDec),
        .RSTn   (RSTn),
        .EN     (aes_EN),
        .CLK    (CLK),
        .BSY    (BSY),
        .Kvld   (Kvld),
        .Dvld   (Dvld)
    );

endmodule
