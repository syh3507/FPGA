`timescale 1ns / 1ps


module Eth_10G_PHY_Rx_if #
(
    parameter Data_Width  = 64,
    parameter Header_Width = 2,
    parameter LFSR_Width   =58
)
(
    /////////////////
    // CLK and RST //
    /////////////////
    input wire logic                      clk       ,  // PMA ª÷∏¥ ±÷”
    input wire logic                      rst       ,

    /////////////////////////////
    // Serdes Data and Bitslip //
    /////////////////////////////
    input wire logic [Data_Width-1  :0]       serdes_rx_data       ,
    input wire logic                          serdes_rx_data_valid ,
    input wire logic [Header_Width-1:0]       serdes_rx_head       ,
    input wire logic                          serdes_rx_head_valid , 
    output logic                               rx_gbx_bitslip       ,
    
    //////////////////////
    // Descrambler Data //
    //////////////////////
    output logic [Data_Width-1:0]   encoded_rx_data       ,
    output logic                    encoded_rx_data_valid ,
    output logic [Header_Width-1:0] encoded_rx_hdr        ,
    output logic                    encoded_rx_hdr_valid  ,
     
    /////////////////
    // status flag //
    /////////////////
    output logic                     rx_high_ber_out  ,
    output logic                     block_locked_out
    
);
    logic block_locked  ;
    assign block_locked_out = block_locked;
    Rx_BlockSync#(
        .Header_Width        ( 2 ),
        .BITSLIP_HIGH_CYCLES ( 0 ),
        .BITSLIP_LOW_CYCLES  ( 7 )
    ) Rx_BlockSync_inst (
        .clk                   ( clk                  ) ,
        .rst                   ( rst                  ) ,
        .serdes_rx_head        ( serdes_rx_head       ) ,
        .serdes_rx_head_valid  ( serdes_rx_head_valid ) ,
        .rx_gbx_bitslip        ( rx_gbx_bitslip       ) ,
        .block_locked          ( block_locked         )
    );
    
    
    logic rx_high_ber;
    assign rx_high_ber_out = rx_high_ber;
    RX_BER_MON#(
        .Header_Width      ( 2        ),                  
        .CLK_10G3125_125us ( 16'h4C4B )
    ) RX_BER_MON_inst (
        .clk                   ( clk                  ) ,
        .rst                   ( rst                  ) ,
        .serdes_rx_head        ( serdes_rx_head       ) ,
        .serdes_rx_head_valid  ( serdes_rx_head_valid ) ,
        .block_locked          ( block_locked         ) ,
        .rx_high_ber           ( rx_high_ber          ) 
    );

    logic [LFSR_Width-1: 0] LFSR_Seed      = '1 ;
    logic [LFSR_Width-1: 0] LSFE_Seed_next = '1 ;
    logic [Data_Width-1: 0] descramblered_data  ;
    RX_DeScrambler#(
        .Data_Width ( 64 ),
        .LFSR_Width ( 58 )
    ) RX_DeScrambler_inst (
        .serdes_rx_data     ( serdes_rx_data     ) ,  
        .Seed               ( LFSR_Seed               ) ,
        .descramblered_data ( descramblered_data ) ,
        .next_Seed          ( LSFE_Seed_next          )
    );
    
    always_ff @(posedge clk) begin
        if(rst) begin
            LFSR_Seed  <= {58{1'b1}};
        end else begin
            if( serdes_rx_data_valid && serdes_rx_head_valid ) begin
                LFSR_Seed  <= LSFE_Seed_next;
            end
        end
    end
    
    always_ff @(posedge clk) begin
        if( rst ) begin
            encoded_rx_data        <=  0 ;
            encoded_rx_data_valid  <=  0 ;
            encoded_rx_hdr         <=  0 ;
            encoded_rx_hdr_valid   <=  0 ;
        end else begin
            if( serdes_rx_data_valid && serdes_rx_head_valid && block_locked ) begin
                encoded_rx_data        <=  descramblered_data ;
                encoded_rx_data_valid  <=  1'b1             ;
                encoded_rx_hdr         <=  serdes_rx_head  ;
                encoded_rx_hdr_valid   <=  1'b1             ;
            end else begin
                encoded_rx_data_valid  <=  0 ;
                encoded_rx_hdr_valid   <=  0 ;
            end
        end
    end


endmodule
