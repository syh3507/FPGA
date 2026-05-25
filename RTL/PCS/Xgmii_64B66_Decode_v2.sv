`timescale 1ns / 1ps

module Xgmii_64B66_Decode_v2#(
    parameter Data_Width = 64,
    parameter Header_Width = 2
)
(
    input wire logic                      clk       ,
    input wire logic                      rst       ,
    
    // Descrambler Data
    input wire logic [Data_Width-1:0]     encoded_rx_data       ,
    input wire logic                      encoded_rx_data_valid ,
    input wire logic [Header_Width-1:0]   encoded_rx_hdr        ,
    input wire logic                      encoded_rx_hdr_valid  ,
    
    // Xgmii Data Rx
    output logic [Data_Width-1:0]         xgmii_rx_data         ,
    output logic                          xgmii_rx_data_valid   ,
    output logic [Data_Width/8-1:0]       xgmii_rx_ctrl         ,
    
    // Status flag
    input wire logic                      rx_high_ber   ,
    input wire logic                      block_locked
);

    // -----------------------------------------
    // 常量定义
    // -----------------------------------------
    localparam [7:0] XGMII_IDLE   = 8'h07,
                     XGMII_LPI    = 8'h06,
                     XGMII_START  = 8'hfb,
                     XGMII_TERM   = 8'hfd,
                     XGMII_ERROR  = 8'hfe,
                     XGMII_SEQ_OS = 8'h9c,
                     XGMII_SIG_OS = 8'h5c;

    localparam [7:0] BT_CTRL        = 8'h1e, BT_OS_4        = 8'h2d,
                     BT_START_4     = 8'h33, BT_OS_START    = 8'h66,
                     BT_OS_04       = 8'h55, BT_START_0     = 8'h78,
                     BT_OS_0        = 8'h4b, BT_TERM_0      = 8'h87,
                     BT_TERM_1      = 8'h99, BT_TERM_2      = 8'haa,
                     BT_TERM_3      = 8'hb4, BT_TERM_4      = 8'hcc,
                     BT_TERM_5      = 8'hd2, BT_TERM_6      = 8'he1,
                     BT_TERM_7      = 8'hff;

    localparam [1:0] SYNC_DATA = 2'b10, 
                     SYNC_CTRL = 2'b01;

    // -----------------------------------------
    // 帧上下文状态机
    // -----------------------------------------
    typedef enum logic {
        ST_IDLE = 1'b0,
        ST_DATA = 1'b1
    } state_t;
    
    state_t state_reg, state_next;

    logic [Data_Width-1:0]   data_next;
    logic                    valid_next; 
    logic [Data_Width/8-1:0] ctrl_next;

    // -----------------------------------------
    // 解码辅助函数
    // -----------------------------------------
    function [7:0] decode_xgmii_8bits(input [6:0] ctrl_code);
        case(ctrl_code)
            7'h00: return XGMII_IDLE;
            7'h06: return XGMII_LPI;
            7'h1e: return XGMII_ERROR;
            default: return XGMII_ERROR;
        endcase
    endfunction

    function [7:0] decode_os(input [3:0] os_code);
        case(os_code)
            4'h0: return XGMII_SEQ_OS;
            4'hf: return XGMII_SIG_OS;
            default: return XGMII_ERROR;
        endcase
    endfunction

    // -----------------------------------------
    // 组合逻辑：下一状态与数据计算
    // -----------------------------------------
    always_comb begin
        // 默认保持原值 (冻结状态)
        data_next  = xgmii_rx_data;
        valid_next = xgmii_rx_data_valid;
        ctrl_next  = xgmii_rx_ctrl;
        state_next = state_reg;
        
        // 1. 最高优先级保护：没锁或者误码太高，强制发 Local Fault
        if (rx_high_ber || !block_locked) begin
            ctrl_next  = 8'h01; // Lane 0 is Ctrl(0x01), others Data
            data_next  = 64'h01_00_00_9C_01_00_00_9C; // XGMII Local Fault Sequence
            valid_next = 1'b1;  // 必须发给 MAC 层让它知道断了
            state_next = ST_IDLE; 
        end 
        else begin
            // 2. 有效数据到达时处理
            if (encoded_rx_hdr_valid && encoded_rx_data_valid) begin
                valid_next = 1'b1;
                
                // --- 数据块 (01) ---
                if (encoded_rx_hdr == SYNC_DATA) begin
                    if (state_reg == ST_DATA) begin
                        data_next = encoded_rx_data;
                        ctrl_next = 8'h00;
                    end else begin 
                        // 错误：在 IDLE 状态收到纯数据！替换为 ERROR
                        ctrl_next = 8'hFF;
                        data_next = {8{XGMII_ERROR}};
                    end
                end 
                
                // --- 控制块 (10) ---
                else if (encoded_rx_hdr == SYNC_CTRL) begin
                    
                    case (encoded_rx_data[7:0])
                        BT_CTRL: begin
                            ctrl_next = 8'hFF;
                            data_next[ 7: 0] = decode_xgmii_8bits(encoded_rx_data[14: 8]);
                            data_next[15: 8] = decode_xgmii_8bits(encoded_rx_data[21:15]);
                            data_next[23:16] = decode_xgmii_8bits(encoded_rx_data[28:22]);
                            data_next[31:24] = decode_xgmii_8bits(encoded_rx_data[35:29]);
                            data_next[39:32] = decode_xgmii_8bits(encoded_rx_data[42:36]);
                            data_next[47:40] = decode_xgmii_8bits(encoded_rx_data[49:43]);
                            data_next[55:48] = decode_xgmii_8bits(encoded_rx_data[56:50]);
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[63:57]);
                            // 如果帧被异常截断 (在 DATA 状态收到 IDLE)，强行回 IDLE 状态
                            if (state_reg == ST_DATA) state_next = ST_IDLE;
                        end
                        BT_START_0: begin
                            ctrl_next = 8'h01;
                            data_next[ 7: 0] = XGMII_START;
                            data_next[63: 8] = encoded_rx_data[63: 8]; 
                            state_next = ST_DATA;
                        end
                        BT_START_4: begin
                            ctrl_next = 8'h1F;
                            data_next[ 7: 0] = decode_xgmii_8bits(encoded_rx_data[14: 8]);
                            data_next[15: 8] = decode_xgmii_8bits(encoded_rx_data[21:15]);
                            data_next[23:16] = decode_xgmii_8bits(encoded_rx_data[28:22]);
                            data_next[31:24] = decode_xgmii_8bits(encoded_rx_data[35:29]);
                            data_next[39: 32] = XGMII_START;
                            data_next[63: 40] = encoded_rx_data[63: 40]; 
                            state_next = ST_DATA;
                        end
                        BT_OS_START: begin
                            ctrl_next = 8'h11;
                            data_next[ 7: 0 ] = decode_os(encoded_rx_data[35:32]);
                            data_next[31: 8 ] = encoded_rx_data[31: 8 ];
                            data_next[39: 32] = XGMII_START;
                            data_next[63: 40] = encoded_rx_data[63: 40]; 
                            state_next = ST_DATA; 
                        end
                        BT_TERM_0: begin
                            ctrl_next = 8'hFF;
                            data_next[ 7: 0] = XGMII_TERM;
                            data_next[15: 8] = decode_xgmii_8bits(encoded_rx_data[14: 8]);
                            data_next[23:16] = decode_xgmii_8bits(encoded_rx_data[21:15]);
                            data_next[31:24] = decode_xgmii_8bits(encoded_rx_data[28:22]);
                            data_next[39:32] = decode_xgmii_8bits(encoded_rx_data[35:29]);
                            data_next[47:40] = decode_xgmii_8bits(encoded_rx_data[42:36]);
                            data_next[55:48] = decode_xgmii_8bits(encoded_rx_data[49:43]);
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[56:50]);
                            state_next = ST_IDLE; // 帧结束了
                        end
                        BT_TERM_1: begin
                            ctrl_next = 8'hFE; 
                            data_next[ 7: 0] = encoded_rx_data[15:8]; 
                            data_next[15: 8] = XGMII_TERM;
                            data_next[23:16] = decode_xgmii_8bits(encoded_rx_data[22:16]);
                            data_next[31:24] = decode_xgmii_8bits(encoded_rx_data[29:23]);
                            data_next[39:32] = decode_xgmii_8bits(encoded_rx_data[36:30]);
                            data_next[47:40] = decode_xgmii_8bits(encoded_rx_data[43:37]);
                            data_next[55:48] = decode_xgmii_8bits(encoded_rx_data[50:44]);
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[57:51]);
                            state_next = ST_IDLE;
                        end
                        BT_TERM_2: begin
                            ctrl_next = 8'hFC;
                            data_next[15: 0] = encoded_rx_data[23: 8]; 
                            data_next[23:16] = XGMII_TERM;
                            data_next[31:24] = decode_xgmii_8bits(encoded_rx_data[30:24]);
                            data_next[39:32] = decode_xgmii_8bits(encoded_rx_data[37:31]);
                            data_next[47:40] = decode_xgmii_8bits(encoded_rx_data[44:38]);
                            data_next[55:48] = decode_xgmii_8bits(encoded_rx_data[51:45]);
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[58:52]);
                            state_next = ST_IDLE;
                        end
                        BT_TERM_3: begin
                            ctrl_next = 8'hF8;
                            data_next[23: 0] = encoded_rx_data[31: 8]; 
                            data_next[31:24] = XGMII_TERM;
                            data_next[39:32] = decode_xgmii_8bits(encoded_rx_data[38:32]);
                            data_next[47:40] = decode_xgmii_8bits(encoded_rx_data[45:39]);
                            data_next[55:48] = decode_xgmii_8bits(encoded_rx_data[52:46]);
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[59:53]);
                            state_next = ST_IDLE;
                        end
                        BT_TERM_4: begin
                            ctrl_next = 8'hF0;
                            data_next[31: 0] = encoded_rx_data[39: 8]; 
                            data_next[39:32] = XGMII_TERM;
                            data_next[47:40] = decode_xgmii_8bits(encoded_rx_data[46:40]);
                            data_next[55:48] = decode_xgmii_8bits(encoded_rx_data[53:47]);
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[60:54]);
                            state_next = ST_IDLE;
                        end
                        BT_TERM_5: begin
                            ctrl_next = 8'hE0;
                            data_next[39: 0] = encoded_rx_data[47: 8]; 
                            data_next[47:40] = XGMII_TERM;
                            data_next[55:48] = decode_xgmii_8bits(encoded_rx_data[54:48]);
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[61:55]);
                            state_next = ST_IDLE;
                        end
                        BT_TERM_6: begin
                            ctrl_next = 8'hC0;
                            data_next[47: 0] = encoded_rx_data[55: 8]; 
                            data_next[55:48] = XGMII_TERM;
                            data_next[63:56] = decode_xgmii_8bits(encoded_rx_data[62:56]);
                            state_next = ST_IDLE;
                        end
                        BT_TERM_7: begin
                            ctrl_next = 8'h80;
                            data_next[55: 0] = encoded_rx_data[63: 8]; 
                            data_next[63:56] = XGMII_TERM;
                            state_next = ST_IDLE;
                        end
                        
                        BT_OS_4: begin
                            ctrl_next = 8'h1F;
                            data_next[ 7: 0] = decode_xgmii_8bits(encoded_rx_data[14: 8]);
                            data_next[15: 8] = decode_xgmii_8bits(encoded_rx_data[21:15]);
                            data_next[23:16] = decode_xgmii_8bits(encoded_rx_data[28:22]);
                            data_next[31:24] = decode_xgmii_8bits(encoded_rx_data[35:29]);
                            data_next[39:32] = decode_os(encoded_rx_data[39:36]); 
                            data_next[63:40] = encoded_rx_data[63:40]; 
                            if (state_reg == ST_DATA) state_next = ST_IDLE;
                        end
                        
                        default: begin
                            // 对于未支持的或完全损坏的类型，输出 ERROR 并重置状态
                            ctrl_next = 8'hFF;
                            data_next = {8{XGMII_ERROR}};
                            state_next = ST_IDLE;
                        end
                    endcase
                end else begin
                    // 同步头非法 (非 01 也非 10)
                    ctrl_next = 8'hFF;
                    data_next = {8{XGMII_ERROR}};
                end
            end else begin
                // Gearbox 速率匹配停顿，本拍拉低下游有效信号
                valid_next = 1'b0;
            end
        end
    end

    // -----------------------------------------
    // 时序逻辑：更新输出寄存器
    // -----------------------------------------
    always_ff @(posedge clk) begin
        if (rst) begin
            xgmii_rx_data       <= '0;
            xgmii_rx_data_valid <= '0;
            xgmii_rx_ctrl       <= '0;
            state_reg           <= ST_IDLE;
        end else begin
            xgmii_rx_data       <= data_next;
            xgmii_rx_data_valid <= valid_next;
            xgmii_rx_ctrl       <= ctrl_next;
            state_reg           <= state_next;
        end
    end  
endmodule