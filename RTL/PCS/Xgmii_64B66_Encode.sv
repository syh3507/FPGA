`timescale 1ns / 1ps

module Xgmii_64B66_Encode#(
    parameter Data_Width = 64,
    parameter Header_Width = 2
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

    ////////////////////////////////
    // Encoded Data and Sync Flag //
    ////////////////////////////////
    output logic [Data_Width-1:0]    encoded_tx_data            ,
    output logic                     encoded_tx_data_valid      ,
    output logic [Header_Width-1:0]  encoded_tx_head            ,
    output logic                     encoded_tx_head_valid      ,
    output logic                     encoded_tx_gbx_sync        ,

    ////////////////////////////
    // State and Config(Res) //
    ////////////////////////////
    output logic [Data_Width/8-1:0]  xgmii_encode_ctrl_error

);

    assign encoded_tx_gbx_sync = xgmii_tx_gbx_sync;
    
    typedef enum logic [7:0] {
        XGMII_IDLE   = 8'h07,
        XGMII_LPI    = 8'h06,
        XGMII_START  = 8'hfb,
        XGMII_TERM   = 8'hfd,
        XGMII_ERROR  = 8'hfe,
        XGMII_SEQ_OS = 8'h9c,
        XGMII_RES_0  = 8'h1c,
        XGMII_RES_1  = 8'h3c,
        XGMII_RES_2  = 8'h7c,
        XGMII_RES_3  = 8'hbc,
        XGMII_RES_4  = 8'hdc,
        XGMII_RES_5  = 8'hf7,
        XGMII_SIG_OS = 8'h5c
    } xgmii_ctrl_byte_t;
    
    typedef enum logic [6:0] {
        CTRL_IDLE  = 7'h00,
        CTRL_LPI   = 7'h06,
        CTRL_ERROR = 7'h1e,
        CTRL_RES_0 = 7'h2d,
        CTRL_RES_1 = 7'h33,
        CTRL_RES_2 = 7'h4b,
        CTRL_RES_3 = 7'h55,
        CTRL_RES_4 = 7'h66,
        CTRL_RES_5 = 7'h78
    } encode_ctrl_7bit_t;
    
    typedef enum logic [3:0] {
        O_SEQ_OS = 4'h0,
        O_SIG_OS = 4'hf
    } encode_order_set_t;
    
    typedef enum logic [1:0] {
        SYNC_DATA = 2'b10,
        SYNC_CTRL = 2'b01
    } encode_sync_head_t;
    
    typedef enum logic [7:0] {
        BLOCK_TYPE_CTRL     = 8'h1e, // C7 C6 C5 C4 C3 C2 C1 C0 BT
        BLOCK_TYPE_OS_4     = 8'h2d, // D7 D6 D5 O4 C3 C2 C1 C0 BT
        BLOCK_TYPE_START_4  = 8'h33, // D7 D6 D5    C3 C2 C1 C0 BT
        BLOCK_TYPE_OS_START = 8'h66, // D7 D6 D5    O0 D3 D2 D1 BT
        BLOCK_TYPE_OS_04    = 8'h55, // D7 D6 D5 O4 O0 D3 D2 D1 BT
        BLOCK_TYPE_START_0  = 8'h78, // D7 D6 D5 D4 D3 D2 D1    BT
        BLOCK_TYPE_OS_0     = 8'h4b, // C7 C6 C5 C4 O0 D3 D2 D1 BT
        BLOCK_TYPE_TERM_0   = 8'h87, // C7 C6 C5 C4 C3 C2 C1    BT
        BLOCK_TYPE_TERM_1   = 8'h99, // C7 C6 C5 C4 C3 C2    D0 BT
        BLOCK_TYPE_TERM_2   = 8'haa, // C7 C6 C5 C4 C3    D1 D0 BT
        BLOCK_TYPE_TERM_3   = 8'hb4, // C7 C6 C5 C4    D2 D1 D0 BT
        BLOCK_TYPE_TERM_4   = 8'hcc, // C7 C6 C5    D3 D2 D1 D0 BT
        BLOCK_TYPE_TERM_5   = 8'hd2, // C7 C6    D4 D3 D2 D1 D0 BT
        BLOCK_TYPE_TERM_6   = 8'he1, // C7    D5 D4 D3 D2 D1 D0 BT
        BLOCK_TYPE_TERM_7   = 8'hff  //    D6 D5 D4 D3 D2 D1 D0 BT
    } encode_block_type_t;
    
    logic [55:0] encode_ctrl_7bit;
    
    always_comb begin
        encode_ctrl_7bit        = '0;
        xgmii_encode_ctrl_error = '0;
        if( xgmii_tx_data_valid ) begin
            for( integer i = 0; i < 8; i=i+1 ) begin
                if( xgmii_tx_ctrl[i] ) begin
                     case( xgmii_tx_data[i*8+:8] )
                         XGMII_IDLE  :begin
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_IDLE   ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                         
                         XGMII_LPI   :begin                        
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_LPI    ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                       
                         XGMII_ERROR :begin                          
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_ERROR  ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                        
                         XGMII_RES_0 :begin                            
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_RES_0  ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                        
                         XGMII_RES_1 :begin                           
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_RES_1  ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                           
                         XGMII_RES_2 :begin                           
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_RES_2  ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                           
                         XGMII_RES_3 :begin                           
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_RES_3  ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                          
                         XGMII_RES_4 :begin                           
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_RES_4  ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                           
                         XGMII_RES_5 :begin                             
                             encode_ctrl_7bit[i*7+:7]    =  CTRL_RES_5  ;
                             xgmii_encode_ctrl_error[i]  =  0           ;
                         end                                          
                         default     :begin                          
                             xgmii_encode_ctrl_error[i]  =  1           ;
                         end
                     endcase
                end
            end
        end
        
    end

    always_ff @(posedge clk) begin
        if(rst) begin
            encoded_tx_data        <=  0 ;
            encoded_tx_head        <=  0 ;
            encoded_tx_data_valid  <=  0 ;
            encoded_tx_head_valid  <=  0 ;
        end else begin
            if( xgmii_tx_data_valid ) begin
                if( xgmii_tx_ctrl == 8'h0 ) begin
                    encoded_tx_head  <=  SYNC_DATA          ;
                    encoded_tx_data  <=  xgmii_tx_data[63:0];
                end else if( xgmii_tx_ctrl == 8'hFF && xgmii_tx_data[7:0] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:7], 7'b0, BLOCK_TYPE_TERM_0 };
                end else if( xgmii_tx_ctrl == 8'hFF && xgmii_tx_data[7:0] !== XGMII_TERM )  begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:0], BLOCK_TYPE_CTRL };
                end else if( xgmii_tx_ctrl == 8'hFE && xgmii_tx_data[15:8] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:14], 6'b0, xgmii_tx_data[7:0], BLOCK_TYPE_TERM_1 };
                end else if( xgmii_tx_ctrl == 8'hFC && xgmii_tx_data[23:16] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:21], 5'b0, xgmii_tx_data[15:0], BLOCK_TYPE_TERM_2 };
                end else if( xgmii_tx_ctrl == 8'hF8 && xgmii_tx_data[31:24] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:28], 4'b0, xgmii_tx_data[23:0], BLOCK_TYPE_TERM_3 };
                end else if( xgmii_tx_ctrl == 8'hF0 && xgmii_tx_data[39:32] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:35], 3'b0, xgmii_tx_data[31:0], BLOCK_TYPE_TERM_4 };
                end else if( xgmii_tx_ctrl == 8'hE0 && xgmii_tx_data[47:40] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:42], 2'b0, xgmii_tx_data[39:0], BLOCK_TYPE_TERM_5 };
                end else if( xgmii_tx_ctrl == 8'hC0 && xgmii_tx_data[55:48] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:49], 1'b0, xgmii_tx_data[47:0], BLOCK_TYPE_TERM_6 };
                end else if( xgmii_tx_ctrl == 8'h80 && xgmii_tx_data[63:56] == XGMII_TERM ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { xgmii_tx_data[55:0], BLOCK_TYPE_TERM_7 };
                end else if( xgmii_tx_ctrl == 8'h1F && xgmii_tx_data[39:32] == XGMII_SEQ_OS ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { xgmii_tx_data[63:40], O_SEQ_OS, encode_ctrl_7bit[27:0], BLOCK_TYPE_OS_4 };
                end else if( xgmii_tx_ctrl == 8'h1F && xgmii_tx_data[39:32] == XGMII_START ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { xgmii_tx_data[63:40], 4'b0, encode_ctrl_7bit[27:0], BLOCK_TYPE_START_4 };
                end else if( xgmii_tx_ctrl == 8'h11 && xgmii_tx_data[39:32] == XGMII_START && xgmii_tx_data[7:0] == XGMII_SEQ_OS ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { xgmii_tx_data[63:40], 4'b0, O_SEQ_OS, xgmii_tx_data[31:8], BLOCK_TYPE_OS_START };
                end else if( xgmii_tx_ctrl == 8'h11 && xgmii_tx_data[39:32] == XGMII_SEQ_OS && xgmii_tx_data[7:0] == XGMII_SEQ_OS ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { xgmii_tx_data[63:40], O_SEQ_OS, O_SEQ_OS, xgmii_tx_data[31:8], BLOCK_TYPE_OS_04 };
                end else if( xgmii_tx_ctrl == 8'h01 && xgmii_tx_data[7:0] == XGMII_START ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { xgmii_tx_data[63:8], BLOCK_TYPE_START_0 };
                end else if( xgmii_tx_ctrl == 8'hF1 && xgmii_tx_data[7:0] == XGMII_SEQ_OS ) begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { encode_ctrl_7bit[55:28], O_SEQ_OS, xgmii_tx_data[31:8], BLOCK_TYPE_OS_0 };
                end else begin
                    encoded_tx_head  <=  SYNC_CTRL          ;
                    encoded_tx_data  <=  { {8{CTRL_ERROR}}, BLOCK_TYPE_CTRL };
                end
                encoded_tx_data_valid  <=  1 ;
                encoded_tx_head_valid  <=  1 ;
            end else begin
                encoded_tx_head        <=  0 ;
                encoded_tx_data        <=  0 ;
                encoded_tx_data_valid  <=  0 ;  
                encoded_tx_head_valid  <=  0 ;
            end
                
        end
    end


endmodule
