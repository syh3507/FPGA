`timescale 1ns / 1ps

module Tx_GearBox# 
(
    parameter Data_Width = 64,
    parameter Header_Width = 2
)
(
    /////////////////
    // CLK and RST //
    /////////////////
    input wire logic                      clk       ,
    input wire logic                      rst       ,
    
    //////////////////////////
    // Serdes Data and Head //
    //////////////////////////
    input  wire logic [Data_Width-1:0]    serdes_tx_data            ,
    input  wire logic                     serdes_tx_data_valid      ,
    input  wire logic [Header_Width-1:0]  serdes_tx_hdr             ,
    input  wire logic                     serdes_tx_hdr_valid       ,
    input  wire logic                     serdes_tx_gbx_sync        ,
    output wire logic                     serdes_tx_gbx_req_stall   ,
    output wire logic                     serdes_tx_gbx_req_sync    ,
    
    ////////////////////////////
    // Data and Signal to PMA //
    ////////////////////////////
    output  logic [Data_Width-1:0]   phy_line_tx_data       ,      
    output  logic                    phy_line_tx_data_valid 
);

    // 【核心修复】：扩大寄存器位宽！136 bits = 64 * 2 + 8。
    // 这足以容纳因为流水线延迟导致 now_ptr 飙升到 130 时的所有数据，彻底消灭截断 Bug。
    logic [135:0]                               temp_data = '0;          
    logic [$clog2(Data_Width/Header_Width):0]   seq_cnt   = '0;          
    logic [7:0]                                 now_ptr   = '0; // 扩展 ptr 位宽防止内部溢出

    assign serdes_tx_gbx_req_sync = 0;
    
    // 提前 2 拍预警，给上游流水线留出响应时间
    assign serdes_tx_gbx_req_stall = ( seq_cnt == 30 );
    
    wire trans_flag = now_ptr >= 64;
    wire rcv_flag   = serdes_tx_data_valid && serdes_tx_hdr_valid;
    
    always_ff @( posedge clk ) begin
        if( rst || serdes_tx_gbx_sync ) begin
            temp_data      <= 0;
            seq_cnt        <= 0;
            now_ptr        <= 0;
        end else begin
            if (seq_cnt == 32) begin
                seq_cnt <= 0;
            end else if (rcv_flag) begin
                seq_cnt <= seq_cnt + 1;
            end
        
            case( {rcv_flag, trans_flag} )
                2'b00:begin
                    phy_line_tx_data_valid <= 0;
                end
                2'b01:begin
                    now_ptr                <= now_ptr - 64;
                    phy_line_tx_data       <= temp_data[63:0];
                    phy_line_tx_data_valid <= 1;
                    temp_data              <= temp_data >> 64;
                end
                2'b10:begin
                    now_ptr                <= now_ptr + 66;
                    phy_line_tx_data_valid <= 0;
                    // 注意左移时补充足够的 0 (70'd0) 以匹配 136 bit 宽
                    temp_data              <= temp_data | ({70'd0,serdes_tx_data,serdes_tx_hdr} << now_ptr);
                end
                2'b11:begin
                    now_ptr                <= now_ptr + 2;
                    phy_line_tx_data       <= temp_data[63:0];
                    phy_line_tx_data_valid <= 1;
                    temp_data              <= (temp_data >> 64) | ({70'd0,serdes_tx_data,serdes_tx_hdr} << (now_ptr-64));
                end
                default:begin
                // error state
                end
            endcase
        end
    end

endmodule
