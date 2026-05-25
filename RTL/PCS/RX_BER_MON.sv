`timescale 1ns / 1ps

module RX_BER_MON #(
    parameter Header_Width = 2,
    parameter [15:0] CLK_10G3125_125us = 16'h4C4B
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
    input wire logic                          block_locked         ,
    
    /////////////////
    // status flag //
    /////////////////
    output logic                     rx_high_ber
);

    logic [15:0] ber_mon_time_counter_reg , ber_mon_time_counter_next  ;
    logic [4 :0] ber_mon_error_counter_reg, ber_mon_error_counter_next ;
    logic        high_ber_reg,              high_ber_next              ;
    
    assign rx_high_ber = high_ber_reg;
    
    always_comb  begin
        ber_mon_time_counter_next  = ber_mon_time_counter_reg  ;
        ber_mon_error_counter_next = ber_mon_error_counter_reg ;
        high_ber_next              = high_ber_reg              ;
        
        if( !block_locked ) begin
            ber_mon_time_counter_next  = 0 ;
            ber_mon_error_counter_next = 0 ;
            high_ber_next              = 0 ;
        end else begin
//            if( ber_mon_error_counter_reg == 16 && !high_ber_reg ) begin
//                high_ber_next = 1;
//            end else if( high_ber_reg && ber_mon_time_counter_reg == CLK_10G3125_125us && ber_mon_error_counter_reg < 16 ) begin
//                high_ber_next = 0;
//            end
//            if( ber_mon_time_counter_reg == CLK_10G3125_125us ) begin
//                ber_mon_time_counter_next  = 0 ;
//                ber_mon_error_counter_next = 0 ;
//            end
//            if( serdes_rx_head_valid ) begin
//                ber_mon_time_counter_next = ber_mon_time_counter_reg + 1;
//                if( serdes_rx_head != 2'b01 &&  serdes_rx_head != 2'b10 ) begin
//                    ber_mon_error_counter_next = ( ber_mon_error_counter_reg == 16 ) ? 16 : ber_mon_error_counter_reg + 1;
//                end
//            end

            if( serdes_rx_head_valid ) begin
                ber_mon_time_counter_next = ber_mon_time_counter_reg + 1;
                if( serdes_rx_head != 2'b01 &&  serdes_rx_head != 2'b10 ) begin
                    ber_mon_error_counter_next = ( ber_mon_error_counter_reg == 16 ) ? 16 : ber_mon_error_counter_reg + 1;
                end
            end
            if( ber_mon_error_counter_next >= 16 ) begin
                high_ber_next = 1;
            end
            if( ber_mon_time_counter_next >= CLK_10G3125_125us ) begin
                if( ber_mon_error_counter_next < 16 ) begin
                    high_ber_next = 0; 
                end
                ber_mon_time_counter_next  = 0 ;
                ber_mon_error_counter_next = 0 ;
            end
        end
    end
    
    always_ff @( posedge clk ) begin
        if( rst ) begin
            ber_mon_time_counter_reg  <= 0 ;
            ber_mon_error_counter_reg <= 0 ;
            high_ber_reg              <= 0 ;
        end else begin
            ber_mon_time_counter_reg  <= ber_mon_time_counter_next  ;
            ber_mon_error_counter_reg <= ber_mon_error_counter_next ;
            high_ber_reg              <= high_ber_next              ;
        end
    end


endmodule
