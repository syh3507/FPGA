`timescale 1ns / 1ps

module RX_DeScrambler#
(
    parameter Data_Width = 64,
    parameter LFSR_Width = 58
)
(
    ///////////////////
    // Seed and Data //
    ///////////////////
    input  wire logic [Data_Width-1:0] serdes_rx_data     ,
    input  wire logic [LFSR_Width-1:0] Seed               ,
    output      logic [Data_Width-1:0] descramblered_data ,
    output      logic [LFSR_Width-1:0] next_Seed          
    
); 

    logic [LFSR_Width-1:0] lfsr_reg;

    always_comb begin
        lfsr_reg = Seed;
        
        for (int i = 0; i < Data_Width; i++) begin
            descramblered_data[i] = serdes_rx_data[i] ^ lfsr_reg[57] ^ lfsr_reg[38];
            lfsr_reg = {lfsr_reg[56:0], serdes_rx_data[i]};
        end
        
        next_Seed = lfsr_reg;
    end

endmodule
