`timescale 1ns / 1ps

module PHY_RX_10G
#(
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
    
    //////////////
    // PMA Data //
    //////////////
    input wire logic [Data_Width-1:0]     pma_data       ,
    input wire logic                      pma_data_valid , 

    ///////////////////
    // Xgmii Data Rx //
    ///////////////////    
    output logic [Data_Width-1:0]         xgmii_rx_data         ,
    output logic                          xgmii_rx_data_valid   ,
    output logic [Data_Width/8-1:0]       xgmii_rx_ctrl         ,
    
    /////////////////
    // status flag //
    /////////////////
    output logic                     rx_high_ber  ,
    output logic                     block_locked

);

    logic  [Data_Width-1:0]         serdes_rx_data       ;
    logic                           serdes_rx_data_valid ;
    logic  [Header_Width-1:0]       serdes_rx_head       ;
    logic                           serdes_rx_head_valid ;
    logic                           rx_gbx_bitslip       ;
    
    Rx_Gearbox#(
        .Data_Width  ( 64 ),
        .Header_Width( 2  )
    ) Rx_Gearbox_inst (
          .clk                    ( clk                  ),
          .rst                    ( rst                  ),
          .serdes_rx_data         ( serdes_rx_data       ),
          .serdes_rx_data_valid   ( serdes_rx_data_valid ),
          .serdes_rx_head         ( serdes_rx_head       ),
          .serdes_rx_head_valid   ( serdes_rx_head_valid ),
          .rx_gbx_bitslip         ( rx_gbx_bitslip       ),
          .pma_data               ( pma_data             ),
          .pma_data_valid         ( pma_data_valid       )
    );
    
    logic [Data_Width-1:0]   encoded_rx_data       ;
    logic                    encoded_rx_data_valid ;
    logic [Header_Width-1:0] encoded_rx_hdr        ;
    logic                    encoded_rx_hdr_valid  ;         
    logic                    rx_high_ber_out       ;
    logic                    block_locked_out      ;

    Eth_10G_PHY_Rx_if#(
        .Data_Width   ( 64 ),
        .Header_Width (  2 ),
        .LFSR_Width   ( 58 )
    ) Eth_10G_PHY_Rx_if_inst (
        .clk                   ( clk                   ),
        .rst                   ( rst                   ),
        .serdes_rx_data        ( serdes_rx_data        ),
        .serdes_rx_data_valid  ( serdes_rx_data_valid  ),
        .serdes_rx_head        ( serdes_rx_head        ),
        .serdes_rx_head_valid  ( serdes_rx_head_valid  ),
        .rx_gbx_bitslip        ( rx_gbx_bitslip        ),
        .encoded_rx_data       ( encoded_rx_data       ),
        .encoded_rx_data_valid ( encoded_rx_data_valid ),
        .encoded_rx_hdr        ( encoded_rx_hdr        ),
        .encoded_rx_hdr_valid  ( encoded_rx_hdr_valid  ),
        .rx_high_ber_out       ( rx_high_ber           ),
        .block_locked_out      ( block_locked          )
    );
    
    Xgmii_64B66_Decode_v2#(
        .Data_Width   (64),
        .Header_Width ( 2)
    ) Xgmii_64B66_Decode_v2_inst(
        .clk                   ( clk                   ),
        .rst                   ( rst                   ),
        .encoded_rx_data       ( encoded_rx_data       ),
        .encoded_rx_data_valid ( encoded_rx_data_valid ),
        .encoded_rx_hdr        ( encoded_rx_hdr        ),
        .encoded_rx_hdr_valid  ( encoded_rx_hdr_valid  ),
        .xgmii_rx_data         ( xgmii_rx_data         ),
        .xgmii_rx_data_valid   ( xgmii_rx_data_valid   ),
        .xgmii_rx_ctrl         ( xgmii_rx_ctrl         ),
        .rx_high_ber           ( rx_high_ber           ),
        .block_locked          ( block_locked          )
    );

endmodule
