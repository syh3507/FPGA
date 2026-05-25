`timescale 1ns / 1ps

module PHY_TX_10G#
(
    parameter Data_Width   = 64,
    parameter Header_Width = 2,
    parameter LFSR_Width   = 58
)
(
    /////////////////
    // CLK and RST //
    /////////////////
    input wire logic                      clk       ,
    input wire logic                      rst       ,

    //////////////////////////////
    // Xgmii Data and Sync Flag //
    //////////////////////////////
    input  wire logic [Data_Width-1:0]    xgmii_tx_data         ,
    input  wire logic                     xgmii_tx_data_valid   ,
    input  wire logic [Data_Width/8-1:0]  xgmii_tx_ctrl         ,
    input  wire logic                     xgmii_tx_gbx_sync     ,
    
    output logic                          phy_tx_gbx_req_stall   ,
    output logic                          phy_tx_gbx_req_sync    ,                  
    ////////////////////////////
    // Data and Signal to PMA //
    ////////////////////////////
    output  logic [Data_Width-1:0]   phy_line_tx_data       ,          
    output  logic                    phy_line_tx_data_valid ,    
    
    ////////////////////////////
    // State and Config(Res) //
    ////////////////////////////
    output logic [Data_Width/8-1:0]  xgmii_encode_ctrl_error
); 
      
    ////////////////////////////////                             
    // Encoded Data and Sync Flag //                             
    ////////////////////////////////                             
    logic [Data_Width-1:0]    encoded_tx_data            ;
    logic                     encoded_tx_data_valid      ;    
    logic [Header_Width-1:0]  encoded_tx_head            ;    
    logic                     encoded_tx_head_valid      ;    
    logic                     encoded_tx_gbx_sync        ;
    
    //////////////////////////                                       
    // Serdes Data and Head //                                       
    //////////////////////////                                       
    logic [Data_Width-1:0]    serdes_tx_data            ;
    logic                     serdes_tx_data_valid      ;
    logic [Header_Width-1:0]  serdes_tx_hdr             ;
    logic                     serdes_tx_hdr_valid       ;
    logic                     serdes_tx_gbx_sync        ;
    logic                     serdes_tx_gbx_req_stall   ;
    logic                     serdes_tx_gbx_req_sync    ;

    Xgmii_64B66_Encode #(
        .Data_Width   ( 64 ),
        .Header_Width ( 2  )
    ) Xgmii_64B66_Encode_u(
        .clk                     ( clk                       )    ,
        .rst                     ( rst                       )    ,
        .xgmii_tx_data           ( xgmii_tx_data             )    ,
        .xgmii_tx_data_valid     ( xgmii_tx_data_valid       )    ,
        .xgmii_tx_ctrl           ( xgmii_tx_ctrl             )    ,
        .xgmii_tx_gbx_sync       ( xgmii_tx_gbx_sync         )    ,
        .encoded_tx_data         ( encoded_tx_data           )    ,
        .encoded_tx_data_valid   ( encoded_tx_data_valid     )    ,
        .encoded_tx_head         ( encoded_tx_head           )    ,
        .encoded_tx_head_valid   ( encoded_tx_head_valid     )    ,
        .encoded_tx_gbx_sync     ( encoded_tx_gbx_sync       )    ,
        .xgmii_encode_ctrl_error ( xgmii_encode_ctrl_error   )
    );
    
    Eth_10G_PHY_Tx_if #(
        .Data_Width   ( 64 ),
        .Header_Width ( 2  ),
        .LFSR_Width   ( 58 )
    ) Eth_10G_PHY_Tx_if_u(
        .clk                     ( clk                     ) ,
        .rst                     ( rst                     ) ,
        .encoded_tx_data         ( encoded_tx_data         ) , 
        .encoded_tx_data_valid   ( encoded_tx_data_valid   ) , 
        .encoded_tx_head         ( encoded_tx_head         ) , 
        .encoded_tx_head_valid   ( encoded_tx_head_valid   ) , 
        .encoded_tx_gbx_sync     ( encoded_tx_gbx_sync     ) , 
        .serdes_tx_data          ( serdes_tx_data          ) ,
        .serdes_tx_data_valid    ( serdes_tx_data_valid    ) ,
        .serdes_tx_hdr           ( serdes_tx_hdr           ) ,
        .serdes_tx_hdr_valid     ( serdes_tx_hdr_valid     ) ,
        .serdes_tx_gbx_sync      ( serdes_tx_gbx_sync      ) ,
        .serdes_tx_gbx_req_stall ( serdes_tx_gbx_req_stall ) ,
        .serdes_tx_gbx_req_sync  ( serdes_tx_gbx_req_sync  ) ,
        .xgmii_tx_gbx_req_stall  ( phy_tx_gbx_req_stall    ) ,
        .xgmii_tx_gbx_req_sync   ( phy_tx_gbx_req_sync     )
    );

    Tx_GearBox #(
        .Data_Width   ( 64 ),
        .Header_Width ( 2  )
    ) Tx_GearBox_u (
        .clk                     ( clk                     )  ,
        .rst                     ( rst                     )  ,
        .serdes_tx_data          ( serdes_tx_data          )  ,
        .serdes_tx_data_valid    ( serdes_tx_data_valid    )  ,
        .serdes_tx_hdr           ( serdes_tx_hdr           )  ,
        .serdes_tx_hdr_valid     ( serdes_tx_hdr_valid     )  ,
        .serdes_tx_gbx_sync      ( serdes_tx_gbx_sync      )  ,
        .serdes_tx_gbx_req_stall ( serdes_tx_gbx_req_stall )  ,
        .serdes_tx_gbx_req_sync  ( serdes_tx_gbx_req_sync  )  ,
        .phy_line_tx_data        ( phy_line_tx_data        )  ,      
        .phy_line_tx_data_valid  ( phy_line_tx_data_valid  )
    );

endmodule
