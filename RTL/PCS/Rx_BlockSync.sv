`timescale 1ns / 1ps

module Rx_BlockSync #
(
    parameter Header_Width        = 2,
    parameter BITSLIP_HIGH_CYCLES = 0,  // +1
    parameter BITSLIP_LOW_CYCLES  = 7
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
    input wire logic [Header_Width-1:0]       serdes_rx_head       ,
    input wire logic                          serdes_rx_head_valid , 
    output logic                               rx_gbx_bitslip       ,
    
    ///////////////
    // lock flag //
    ///////////////
    output logic                     block_locked
);

    logic [10:0] sh_cnt_reg         = 0, sh_cnt_next         ;
    logic [6 :0] sh_invalid_cnt_reg = 0, sh_invalid_cnt_next ;
    logic        rx_block_reg       = 0, rx_block_next       ;
    logic        bit_slip_reg       = 0, bit_slip_next       ;
    logic [$clog2(BITSLIP_LOW_CYCLES+1):0] bit_slip_cnt_reg = 0, bit_slip_cnt_next;
    
    assign rx_gbx_bitslip = bit_slip_reg;
    assign block_locked   = rx_block_reg;
    
    always_ff @( posedge clk ) begin
        if( rst ) begin
           sh_cnt_reg         <= 0;
           sh_invalid_cnt_reg <= 0;
           rx_block_reg       <= 0;
           bit_slip_reg       <= 0;
           bit_slip_cnt_reg   <= 0;
        end else begin
            sh_cnt_reg         <= sh_cnt_next         ; 
            sh_invalid_cnt_reg <= sh_invalid_cnt_next ; 
            rx_block_reg       <= rx_block_next       ; 
            bit_slip_reg       <= bit_slip_next       ; 
            bit_slip_cnt_reg   <= bit_slip_cnt_next   ;
        end
    end  

    always_comb begin
        sh_cnt_next         = sh_cnt_reg        ;
        sh_invalid_cnt_next = sh_invalid_cnt_reg;
        rx_block_next       = rx_block_reg      ;
        bit_slip_next       = bit_slip_reg      ;
        bit_slip_cnt_next   = bit_slip_cnt_reg  ;
        
        if( bit_slip_cnt_reg != 0 ) begin
            bit_slip_cnt_next = bit_slip_cnt_reg-1;
        end else if( bit_slip_reg ) begin
            bit_slip_next      = 0;
            bit_slip_cnt_next  = BITSLIP_LOW_CYCLES;     
        end else begin
            if( !rx_block_reg ) begin
                if( sh_invalid_cnt_reg == 0 && sh_cnt_reg == 64 ) begin
                    sh_cnt_next         = 0;
                    sh_invalid_cnt_next = 0;
                    rx_block_next       = 1;
                end else if( serdes_rx_head_valid ) begin
                    sh_cnt_next = sh_cnt_reg+1;
                    if( serdes_rx_head != 2'b10 && serdes_rx_head != 2'b01 ) begin
                        sh_cnt_next         = 0;
                        sh_invalid_cnt_next = 0;
                        bit_slip_next     = 1;
                        bit_slip_cnt_next = BITSLIP_HIGH_CYCLES;
                    end
                end
            end else begin
                if( sh_invalid_cnt_reg == 16 ) begin
                    sh_cnt_next         = 0; 
                    sh_invalid_cnt_next = 0; 
                    bit_slip_next       = 1; 
                    bit_slip_cnt_next   = BITSLIP_HIGH_CYCLES;
                    rx_block_next       = 0;
                end else if( sh_invalid_cnt_reg < 16 && sh_cnt_reg == 64 ) begin
                    sh_cnt_next         = 0;        
                    sh_invalid_cnt_next = 0;
                end else if( serdes_rx_head_valid ) begin
                    sh_cnt_next = sh_cnt_reg+1;
                    if( serdes_rx_head != 2'b10 && serdes_rx_head != 2'b01 ) begin
                        sh_invalid_cnt_next = sh_invalid_cnt_next + 1;
                    end
                end
            end
        end
                   
    end


endmodule
