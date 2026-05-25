`timescale 1ns / 1ps

module PHY_10G#
(
    parameter Data_Width   = 64,
    parameter Header_Width = 2,
    parameter LFSR_Width   = 58
)
(
    /////////////////
    // CLK and RST //
    /////////////////
    input wire logic                      rx_clk       ,  
    input wire logic                      rx_rst       ,
    input wire logic                      tx_clk       ,  
    input wire logic                      tx_rst       ,
    
    //////////////////////////////
    // Xgmii Data and Sync Flag //
    //////////////////////////////
    input  wire logic [Data_Width-1:0]    xgmii_tx_data         ,
    input  wire logic                     xgmii_tx_data_valid   ,
    input  wire logic [Data_Width/8-1:0]  xgmii_tx_ctrl         ,
    input  wire logic                     xgmii_tx_gbx_sync     ,
    
    output logic                          phy_tx_gbx_req_stall   ,
    output logic                          phy_tx_gbx_req_sync    ,    
    ///////////////////
    // Xgmii Data Rx //
    ///////////////////    
    output logic [Data_Width-1:0]         xgmii_rx_data         ,
    output logic                          xgmii_rx_data_valid   ,
    output logic [Data_Width/8-1:0]       xgmii_rx_ctrl         ,
    
    ////////////////////////////
    // Data and Signal to PMA //
    ////////////////////////////
    output  logic [Data_Width-1:0]   phy_line_tx_data       ,          
    output  logic                    phy_line_tx_data_valid ,    
     //////////////
    // PMA Data //
    //////////////
    input wire logic [Data_Width-1:0]     pma_data       ,
    input wire logic                      pma_data_valid , 
    
    ////////////////////////////
    // State and Config(Res) //
    ////////////////////////////
    output logic [Data_Width/8-1:0]  xgmii_encode_ctrl_error ,
    output logic                     rx_high_ber  ,
    output logic                     block_locked 
);

    PHY_TX_10G#(
        .Data_Width   ( 64 ),
        .Header_Width (  2 ),
        .LFSR_Width   ( 58 )
    ) PHY_TX_10G_inst(
        .clk                     ( tx_clk                   ),
        .rst                     ( tx_rst                   ),
        .xgmii_tx_data           ( xgmii_tx_data            ),
        .xgmii_tx_data_valid     ( xgmii_tx_data_valid      ),
        .xgmii_tx_ctrl           ( xgmii_tx_ctrl            ),
        .xgmii_tx_gbx_sync       ( xgmii_tx_gbx_sync        ),
        .phy_tx_gbx_req_stall    ( phy_tx_gbx_req_stall     ),
        .phy_tx_gbx_req_sync     ( phy_tx_gbx_req_sync      ),
        .phy_line_tx_data        ( phy_line_tx_data         ),
        .phy_line_tx_data_valid  ( phy_line_tx_data_valid   ),
        .xgmii_encode_ctrl_error ( xgmii_encode_ctrl_error  )
    );
    
    PHY_RX_10G#(
        .Data_Width   ( 64 ),
        .Header_Width (  2 ),
        .LFSR_Width   ( 58 )
    ) PHY_RX_10G_inst(
        .clk                 ( rx_clk              ),
        .rst                 ( rx_rst              ),
        .pma_data            ( pma_data            ),
        .pma_data_valid      ( pma_data_valid      ),
        .xgmii_rx_data       ( xgmii_rx_data       ),
        .xgmii_rx_data_valid ( xgmii_rx_data_valid ),
        .xgmii_rx_ctrl       ( xgmii_rx_ctrl       ),
        .rx_high_ber         ( rx_high_ber         ),
        .block_locked        ( block_locked        )
    );

endmodule
