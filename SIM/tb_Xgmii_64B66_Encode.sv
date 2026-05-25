`timescale 1ns / 1ps

module tb_Xgmii_64B66_Encode();

    // ==========================
    // Parameters
    // ==========================
    parameter Data_Width   = 64;
    parameter Header_Width = 2;

    // ==========================
    // Signals
    // ==========================
    logic clk;
    logic rst;

    logic [Data_Width-1:0]   xgmii_tx_data;
    logic                    xgmii_tx_data_valid;
    logic [Data_Width/8-1:0] xgmii_tx_ctrl;
    logic                    xgmii_tx_gbx_sync;

    logic [Data_Width-1:0]   encoded_tx_data;
    logic                    encoded_tx_data_valid;
    logic [Header_Width-1:0] encoded_tx_head;
    logic                    encoded_tx_head_valid;
    logic                    encoded_tx_gbx_sync;
    logic [Data_Width/8-1:0] xgmii_encode_ctrl_error;

    // ==========================
    // DUT Instantiation
    // ==========================
    Xgmii_64B66_Encode #(
        .Data_Width   (Data_Width),
        .Header_Width (Header_Width)
    ) u_Xgmii_64B66_Encode (
        .clk                     (clk),
        .rst                     (rst),
        .xgmii_tx_data           (xgmii_tx_data),
        .xgmii_tx_data_valid     (xgmii_tx_data_valid),
        .xgmii_tx_ctrl           (xgmii_tx_ctrl),
        .xgmii_tx_gbx_sync       (xgmii_tx_gbx_sync),
        
        .encoded_tx_data         (encoded_tx_data),
        .encoded_tx_data_valid   (encoded_tx_data_valid),
        .encoded_tx_head         (encoded_tx_head),
        .encoded_tx_head_valid   (encoded_tx_head_valid),
        .encoded_tx_gbx_sync     (encoded_tx_gbx_sync),
        .xgmii_encode_ctrl_error (xgmii_encode_ctrl_error)
    );

    // ==========================
    // Clock Generation (156.25 MHz typical for 10G)
    // ==========================
    initial begin
        clk = 0;
        forever #3.2 clk = ~clk; 
    end

    // ==========================
    // Test Vectors
    // ==========================
    initial begin
        // 1. 初始化信号
        rst                 = 1;
        xgmii_tx_data       = '0;
        xgmii_tx_ctrl       = '0;
        xgmii_tx_data_valid = 0;
        xgmii_tx_gbx_sync   = 0;

        // 等待复位结束
        #20;
        rst = 0;
        @(posedge clk);
        
        $display("--- Test Started ---");

        // ----------------------------------------------------
        // Case 1: 纯控制字符 - 连续发送 IDLE (0x07)
        // ----------------------------------------------------
        xgmii_tx_data_valid <= 1;
        xgmii_tx_ctrl       <= 8'hFF;                 // 所有字节都是 Control
        xgmii_tx_data       <= {{7{8'h07}},8'h1c};            // 8个 IDLE 字符
        @(posedge clk);

        // ----------------------------------------------------
        // Case 2: Start 字符在 Lane 0 (Block Type 0x78)
        // ----------------------------------------------------
        // Byte 0: START (0xFB), Byte 1~7: Data
        xgmii_tx_ctrl       <= 8'h01;                 // Bit 0 为 1 (Control)，其余为 0 (Data)
        xgmii_tx_data       <= {56'h11223344556677, 8'hFB};
        @(posedge clk);

        // ----------------------------------------------------
        // Case 3: 纯数据传输
        // ----------------------------------------------------
        xgmii_tx_ctrl       <= 8'h00;                 // 全为数据
        xgmii_tx_data       <= 64'hAABBCCDDEEFF1122;
        @(posedge clk);

        // ----------------------------------------------------
        // Case 4: 连续的纯数据传输
        // ----------------------------------------------------
        xgmii_tx_ctrl       <= 8'h00;
        xgmii_tx_data       <= 64'h9988776655443322;
        @(posedge clk);

        // ----------------------------------------------------
        // Case 5: Terminate 字符在 Lane 3 (Block Type 0xB4)
        // ----------------------------------------------------
        // Byte 0~2: Data, Byte 3: TERM (0xFD), Byte 4~7: IDLE (0x07)
        xgmii_tx_ctrl       <= 8'hF8;                 // Bit 3-7 为 Control
        xgmii_tx_data       <= {32'h07070707, 8'hFD, 24'hAA55AA}; 
        @(posedge clk);

        // ----------------------------------------------------
        // Case 6: 恢复空闲状态 (IDLE)
        // ----------------------------------------------------
        xgmii_tx_ctrl       <= 8'hFF;
        xgmii_tx_data       <= {8{8'h07}};
        @(posedge clk);

        // 停止有效数据
        xgmii_tx_data_valid <= 0;
        xgmii_tx_ctrl       <= 8'h00;
        xgmii_tx_data       <= '0;
        
        #50;
        $display("--- Test Finished ---");
        $finish;
    end

    // ==========================
    // Monitor 输出观测
    // ==========================
    initial begin
        $monitor("Time = %0t | Valid = %b | Sync_Head = %b | Encoded_Data = %h | XGMII_Ctrl = %h", 
                 $time, 
                 encoded_tx_data_valid, 
                 encoded_tx_head, 
                 encoded_tx_data,
                 xgmii_tx_ctrl);
    end

endmodule