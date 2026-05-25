`timescale 1ns / 1ps

module Tx_Scrambler_v2#
(
    parameter Data_Width = 64,
    parameter LFSR_Width = 58
)
(
    ///////////////////
    // Seed and Data //
    ///////////////////
    input  wire logic [Data_Width-1:0] encoded_tx_data,
    input  wire logic [LFSR_Width-1:0] Seed,
    output      logic [Data_Width-1:0] scramblered_data,
    output      logic [LFSR_Width-1:0] next_Seed      
); 

    logic [LFSR_Width-1:0] lfsr_reg;

    always_comb begin
        lfsr_reg = Seed;
        
        for (int i = 0; i < Data_Width; i++) begin
            scramblered_data[i] = encoded_tx_data[i] ^ lfsr_reg[57] ^ lfsr_reg[38];
            lfsr_reg = {lfsr_reg[56:0], scramblered_data[i]};
        end
        
        next_Seed = lfsr_reg;
    end

endmodule