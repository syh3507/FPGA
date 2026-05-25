//`timescale 1ns / 1ps

//module Rx_Gearbox#
//(
//    parameter Data_Width   = 64,
//    parameter Header_Width = 2
//)
//(
//    /////////////////
//    // CLK and RST //
//    /////////////////
//    input wire logic                      clk       ,  // PMA 恢复时钟
//    input wire logic                      rst       ,
    
//    /////////////////////////////
//    // Serdes Data and Bitslip //
//    ///////////////// ///////////
//    output logic [Data_Width-1:0]         serdes_rx_data       ,                      
//    output logic                          serdes_rx_data_valid ,
//    output logic [Header_Width-1:0]       serdes_rx_head       ,
//    output logic                          serdes_rx_head_valid , 
//    input wire logic                      rx_gbx_bitslip       ,
    
//    //////////////
//    // PMA Data //
//    //////////////
//    input wire logic [Data_Width-1:0]     pma_data
//);

//    logic [7:0] ptr = '0, next_ptr = '0;
//    logic [Data_Width*2-1:0] shift_reg = '0, temp_shift_reg = '0;

//    always_comb begin
//        temp_shift_reg = shift_reg | ({64'd0,pma_data} << ptr);
//        next_ptr = ptr + 64;
//        if( rx_gbx_bitslip ) begin
//            temp_shift_reg = temp_shift_reg >> 1;
//            next_ptr = next_ptr - 1;
//        end
//    end
    
//    always_ff @( posedge clk ) begin
//        if( rst ) begin
//            shift_reg            <= 0;
//            ptr                  <= 0;
//            serdes_rx_data       <= 0;
//            serdes_rx_data_valid <= 0;
//            serdes_rx_head       <= 0;
//            serdes_rx_head_valid <= 0;
//        end else begin
//            if( next_ptr >= 66 )begin
//                serdes_rx_data       <= temp_shift_reg[65:2] ;
//                serdes_rx_data_valid <= 1                    ;
//                serdes_rx_head       <= temp_shift_reg[1:0]  ;
//                serdes_rx_head_valid <= 1                    ;
//                shift_reg            <= temp_shift_reg >> 66 ;
//                ptr                  <= next_ptr - 66        ;
//            end else begin
//                serdes_rx_data_valid <= 0                    ;
//                serdes_rx_head_valid <= 0                    ;
//                shift_reg            <= temp_shift_reg       ;
//                ptr                  <= next_ptr             ;
//            end
//        end
//    end


//endmodule


//`timescale 1ns / 1ps

//module Rx_Gearbox#
//(
//    parameter Data_Width   = 64,
//    parameter Header_Width = 2
//)
//(
//    /////////////////
//    // CLK and RST //
//    /////////////////
//    input wire logic                      clk       ,  // PMA 恢复时钟
//    input wire logic                      rst       ,
    
//    /////////////////////////////
//    // Serdes Data and Bitslip //
//    /////////////////////////////
//    output logic [Data_Width-1:0]         serdes_rx_data       ,                      
//    output logic                          serdes_rx_data_valid ,
//    output logic [Header_Width-1:0]       serdes_rx_head       ,
//    output logic                          serdes_rx_head_valid , 
//    input wire logic                      rx_gbx_bitslip       ,
    
//    //////////////
//    // PMA Data //
//    //////////////
//    input wire logic [Data_Width-1:0]     pma_data
//);

//    logic [7:0] ptr = '0;
//    logic [Data_Width*2+1:0] shift_reg = '0;

//    wire pma_data_in_valid = 1;
//    wire serdes_rx_valid = ptr >= 66;
    
//    always_ff @( posedge clk ) begin
//        if( rst ) begin
//            shift_reg  <= 0;
//            ptr        <= 0;
//            serdes_rx_data_valid  <= 0;
//            serdes_rx_head_valid  <= 0;
//        end else begin
//            case({pma_data_in_valid,serdes_rx_valid,rx_gbx_bitslip}) 
//                3'b100:begin
//                    shift_reg <= shift_reg | ({66'd0,pma_data} << ptr);
//                    ptr       <= ptr + 64;
//                    serdes_rx_data_valid  <= 0;
//                    serdes_rx_head_valid  <= 0;
//                end
//                3'b101:begin
//                    shift_reg <= (shift_reg | ({66'd0,pma_data} << ptr)) >> 1;
//                    ptr       <= ptr + 63;
//                    serdes_rx_data_valid  <= 0;
//                    serdes_rx_head_valid  <= 0;
//                end
//                3'b110:begin
//                    shift_reg <= ( (shift_reg >> 66) | ({66'd0,pma_data} << (ptr-66)) );
//                    ptr       <= ptr - 2;
//                    serdes_rx_data        <= shift_reg[65:2];
//                    serdes_rx_head        <= shift_reg[1:0] ;
//                    serdes_rx_data_valid  <= 1;
//                    serdes_rx_head_valid  <= 1;             
//                end
//                3'b111:begin
//                    shift_reg <= ( (shift_reg >> 67) | ({66'd0,pma_data} << (ptr-67)) );
//                    ptr       <= ptr - 3;
//                    serdes_rx_data        <= shift_reg[65:2];
//                    serdes_rx_head        <= shift_reg[1:0] ;
//                    serdes_rx_data_valid  <= 1;
//                    serdes_rx_head_valid  <= 1;   
//                end
//                default:begin
//                    shift_reg  <= 0;
//                    ptr        <= 0;
//                    serdes_rx_data_valid  <= 0;
//                    serdes_rx_head_valid  <= 0;
//                end
//            endcase
//        end
//    end


//endmodule

`timescale 1ns / 1ps

module Rx_Gearbox#
(
    parameter Data_Width   = 64,
    parameter Header_Width = 2
)
(
    /////////////////
    // CLK and RST //
    /////////////////
    input wire logic                      clk       ,  // PMA 恢复时钟
    input wire logic                      rst       ,
    
    /////////////////////////////
    // Serdes Data and Bitslip //
    /////////////////////////////
    output logic [Data_Width-1:0]         serdes_rx_data       ,                      
    output logic                          serdes_rx_data_valid ,
    output logic [Header_Width-1:0]       serdes_rx_head       ,
    output logic                          serdes_rx_head_valid , 
    input wire logic                      rx_gbx_bitslip       ,
    
    //////////////
    // PMA Data //
    //////////////
    input wire logic [Data_Width-1:0]     pma_data             ,
    // 【新增】：为了在环回仿真中响应 TX 的停顿，必须引入 PMA valid 信号
    input wire logic                      pma_data_valid 
);

    logic [7:0] ptr = '0;
    logic [129:0] shift_reg = '0; // 容量保持 130 bits

    always_ff @( posedge clk ) begin
        if( rst ) begin
            shift_reg            <= 0;
            ptr                  <= 0;
            serdes_rx_data_valid <= 0;
            serdes_rx_head_valid <= 0;
        end else begin
            // 使用中间变量进行级联计算，避免任何 case 分支引发的边界溢出
            // 将 temp_reg 设为 200 bits 宽，防止 pma_data 左移时最高位被截断丢失
            automatic logic [7:0]   next_ptr;
            automatic logic [199:0] temp_reg; 

            // 1. 继承当前状态
            next_ptr = ptr;
            temp_reg = {70'd0, shift_reg};

            // 2. 吃入新数据 (正确处理 valid 停顿)
            if (pma_data_valid) begin
                temp_reg = temp_reg | ({136'd0, pma_data} << next_ptr);
                next_ptr = next_ptr + 64;
            end

            // 3. 处理 Bitslip 滑窗 (丢弃 1 bit)
            if (rx_gbx_bitslip && next_ptr > 0) begin
                temp_reg = temp_reg >> 1;
                next_ptr = next_ptr - 1;
            end

            // 4. 判断是否足够吐出 66-bit 数据
            if (next_ptr >= 66) begin
                serdes_rx_data       <= temp_reg[65:2];
                serdes_rx_head       <= temp_reg[1:0];
                serdes_rx_data_valid <= 1;
                serdes_rx_head_valid <= 1;
                
                shift_reg <= temp_reg[195:66];
                ptr       <= next_ptr - 66;
            end else begin
                serdes_rx_data_valid <= 0;
                serdes_rx_head_valid <= 0;
                
                shift_reg <= temp_reg[129:0];
                ptr       <= next_ptr;
            end
        end
    end

endmodule