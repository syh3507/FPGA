`timescale 1ns / 1ps

module Eth_10G_PHY_Tx_if#
(
    parameter Data_Width   = 64,
    parameter Header_Width = 2 ,
    parameter LFSR_Width   = 58
)
(
    /////////////////
    // CLK and RST //
    /////////////////
    input wire logic                      clk       ,
    input wire logic                      rst       ,
    
    ////////////////////////////////
    // Encoded Data and Sync Flag //
    ////////////////////////////////
    input wire logic [Data_Width-1:0]    encoded_tx_data            , 
    input wire logic                     encoded_tx_data_valid      , 
    input wire logic [Header_Width-1:0]  encoded_tx_head            , 
    input wire logic                     encoded_tx_head_valid      , 
    input wire logic                     encoded_tx_gbx_sync        , 

    //////////////////////////
    // Serdes Data and Head //
    //////////////////////////
    output logic [Data_Width-1:0]    serdes_tx_data            ,
    output logic                     serdes_tx_data_valid      ,
    output logic [Header_Width-1:0]  serdes_tx_hdr             ,
    output logic                     serdes_tx_hdr_valid       ,
    
    /////////////////////
    // GearbBox Signal //
    /////////////////////
    output logic                     serdes_tx_gbx_sync        ,
    
    input wire logic                 serdes_tx_gbx_req_stall   ,
    input wire logic                 serdes_tx_gbx_req_sync    ,
    output logic                     xgmii_tx_gbx_req_stall    ,
    output logic                     xgmii_tx_gbx_req_sync

    );
    always_ff @(posedge clk) begin
        if( rst ) serdes_tx_gbx_sync  <= 0; 
        else serdes_tx_gbx_sync <= encoded_tx_gbx_sync;
    end
    
    assign xgmii_tx_gbx_req_stall = serdes_tx_gbx_req_stall ;
    assign xgmii_tx_gbx_req_sync  = serdes_tx_gbx_req_sync  ;

    logic [LFSR_Width-1:0] LFSR_Seed      = '1;
    logic [LFSR_Width-1:0] LSFE_Seed_next = '1;
    
    logic [Data_Width-1:0] Scramblered_data = '0;
    
    Tx_Scrambler_v2#(
        .Data_Width( 64 ),
        .LFSR_Width( 58 )
    ) Tx_Scrambler_u (
         .encoded_tx_data  (  encoded_tx_data   ) ,
         .Seed             (  LFSR_Seed         ) ,
         .scramblered_data (  Scramblered_data  ) ,
         .next_Seed        (  LSFE_Seed_next    )
    );
    
    always_ff @(posedge clk) begin
        if(rst) begin
            LFSR_Seed  <= {58{1'b1}};
        end else begin
//            if( encoded_tx_data_valid && encoded_tx_head_valid && !serdes_tx_gbx_req_stall  ) begin
            if( encoded_tx_data_valid && encoded_tx_head_valid ) begin
                LFSR_Seed  <= LSFE_Seed_next;
            end
        end
    end
    
    always_ff @(posedge clk) begin
        if( rst ) begin
            serdes_tx_data        <=  0 ;
            serdes_tx_data_valid  <=  0 ;
            serdes_tx_hdr         <=  0 ;
            serdes_tx_hdr_valid   <=  0 ;
        end else begin
//            if( encoded_tx_data_valid && encoded_tx_head_valid && !serdes_tx_gbx_req_stall ) begin
           if( encoded_tx_data_valid && encoded_tx_head_valid ) begin
                serdes_tx_data        <=  Scramblered_data ;
                serdes_tx_data_valid  <=  1'b1             ;
                serdes_tx_hdr         <=  encoded_tx_head  ;
                serdes_tx_hdr_valid   <=  1'b1             ;
            end else begin
                serdes_tx_data_valid  <=  0 ;
                serdes_tx_hdr_valid   <=  0 ;
            end
        end
    end

endmodule
