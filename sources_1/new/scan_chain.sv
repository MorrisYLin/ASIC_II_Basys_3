// Scan chain for top integration
//   s_in  -> scan_in_registers                    -> scan_out_registers -> s_out
//   LSB   -> {EN, EncDec, Kin[0:127], Din[0:127]} -> Dout[0:127]        -> MSB

module scan_chain (
    // I/O interface
    input logic s_clk,             // Clock signal
    input logic s_rst_n,           // Scan chain reset, low active, can reuse the AES RSTn signal
    input logic s_update,          // Update signal
    input logic s_in,              // Serial chain input
    output logic s_out,            // Scan chain output
    // Interface to AES module
    output logic aes_EN,           // Connect to AES EN signal
    output logic aes_EncDec,       // Connect to AES EncDec signal
    output logic [127:0] aes_Kin,  // Connect to AES Kin
    output logic [127:0] aes_Din,  // Connect to AES Din
    input logic [127:0] aes_Dout   // Connect to AES Dout
);

    logic [385:0] scan_reg; // Scan register, higher bits are scan out and lower bits are scan in
    assign s_out = scan_reg[385]; // Output the MSB of the scan register

    always_ff @(posedge s_clk or negedge s_rst_n) begin
        if (!s_rst_n) begin
            scan_reg <= '0;
            aes_EN <= '0;
            aes_EncDec <= '0;
            aes_Kin <= '0;
            aes_Din <= '0;
        end else begin
            if (s_update) begin
                // update the scan input from scan registers to local registers
                aes_EN <= scan_reg[0];
                aes_EncDec <= scan_reg[1];
                aes_Kin <= scan_reg[129:2];
                aes_Din <= scan_reg[257:130];
                // update the scan output from aes_Dout to scan registers
                scan_reg[385:258] <= aes_Dout;
            end
            else begin
                scan_reg <= {scan_reg[384:0], s_in}; // Shift operation
            end
        end
    end

endmodule
