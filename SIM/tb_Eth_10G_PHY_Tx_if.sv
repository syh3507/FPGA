`timescale 1ns / 1ps

module tb_Eth_10G_PHY_Tx_if();

    // --- Parameters ---
    parameter Data_Width   = 64;
    parameter Header_Width = 2;
    parameter LFSR_Width   = 58;

    // --- Signals ---
    logic clk;
    logic rst;

    // Inputs from Encoder
    logic [Data_Width-1:0]   encoded_tx_data;
    logic                    encoded_tx_data_valid;
    logic [Header_Width-1:0] encoded_tx_head;
    logic                    encoded_tx_head_valid;
    logic                    encoded_tx_gbx_sync;

    // Outputs to Gearbox
    logic [Data_Width-1:0]   serdes_tx_data;
    logic                    serdes_tx_data_valid;
    logic [Header_Width-1:0] serdes_tx_hdr;
    logic                    serdes_tx_hdr_valid;
    logic                    serdes_tx_gbx_sync;

    // Gearbox Feedback
    logic                    serdes_tx_gbx_req_stall;
    logic                    serdes_tx_gbx_req_sync;
    
    // Outputs to Encoder (Pass-through)
    logic                    xgmii_tx_gbx_req_stall;
    logic                    xgmii_tx_gbx_req_sync;

    // --- DUT Instantiation ---
    Eth_10G_PHY_Tx_if #(
        .Data_Width(Data_Width),
        .Header_Width(Header_Width),
        .LFSR_Width(LFSR_Width)
    ) dut (
        .clk                     (clk),
        .rst                     (rst),
        .encoded_tx_data         (encoded_tx_data),
        .encoded_tx_data_valid   (encoded_tx_data_valid),
        .encoded_tx_head         (encoded_tx_head),
        .encoded_tx_head_valid   (encoded_tx_head_valid),
        .encoded_tx_gbx_sync     (encoded_tx_gbx_sync),
        
        .serdes_tx_data          (serdes_tx_data),
        .serdes_tx_data_valid    (serdes_tx_data_valid),
        .serdes_tx_hdr           (serdes_tx_hdr),
        .serdes_tx_hdr_valid     (serdes_tx_hdr_valid),
        .serdes_tx_gbx_sync      (serdes_tx_gbx_sync),
        
        .serdes_tx_gbx_req_stall (serdes_tx_gbx_req_stall),
        .serdes_tx_gbx_req_sync  (serdes_tx_gbx_req_sync),
        .xgmii_tx_gbx_req_stall  (xgmii_tx_gbx_req_stall),
        .xgmii_tx_gbx_req_sync   (xgmii_tx_gbx_req_sync)
    );

    // --- Clock Generation ---
    initial begin
        clk = 0;
        forever #5 clk = ~clk; 
    end

    // --- Test Stimulus ---
    initial begin
        // 1. 初始化
        rst                     = 1;
        encoded_tx_data         = 0;
        encoded_tx_data_valid   = 0;
        encoded_tx_head         = 0;
        encoded_tx_head_valid   = 0;
        encoded_tx_gbx_sync     = 0;
        serdes_tx_gbx_req_stall = 0;
        serdes_tx_gbx_req_sync  = 0;
        
        #20;
        rst = 0;
        @(posedge clk);

        $display("--- 1. Normal Transmission Test ---");
        // 发送第一组有效数据
        encoded_tx_data       = 64'hAAAA_BBBB_CCCC_DDDD;
        encoded_tx_head       = 2'b01; // Data Block
        encoded_tx_data_valid = 1;
        encoded_tx_head_valid = 1;
        encoded_tx_gbx_sync   = 1;     // 发送一个同步标志
        @(posedge clk);

        // 发送第二组有效数据
        encoded_tx_data       = 64'h1111_2222_3333_4444;
        encoded_tx_head       = 2'b10; // Control Block
        encoded_tx_gbx_sync   = 0;
        @(posedge clk);

        $display("--- 2. Gearbox Stall Test (Pause) ---");
        // Gearbox 突然发出 Stall 信号 (通常每 33 个时钟周期会发生一次以插入同步头)
        // 此时由于上游收到 xgmii stall 信号，上游数据应该保持不变
        serdes_tx_gbx_req_stall = 1;
        // 假设上游乖乖保持了上一拍的数据 (模拟真实行为)
        encoded_tx_data       = 64'h9999_8888_7777_6666; 
        encoded_tx_head       = 2'b01;
        
        // 维持 Stall 两拍
        @(posedge clk);
//        @(posedge clk);

        $display("--- 3. Resume Transmission ---");
        // 解除 Stall
        serdes_tx_gbx_req_stall = 0;
        // 上游数据不变，等待被处理
        @(posedge clk);

        // 新的数据到来
        encoded_tx_data       = 64'hFFFF_EEEE_DDDD_CCCC;
        @(posedge clk);

        // 停止发送
        encoded_tx_data_valid = 0;
        encoded_tx_head_valid = 0;
        @(posedge clk);
        @(posedge clk);

        $display("--- Test Finished ---");
        $finish;
    end

    // --- Monitor 输出监控 ---
    always_ff @(posedge clk) begin
        if (!rst) begin
            $display("Time=%0t | Stall=%b | Enc_Data=%h | Valid_In=%b | Out_Valid=%b | Serdes_Data=%h", 
                     $time, serdes_tx_gbx_req_stall, encoded_tx_data, encoded_tx_data_valid, serdes_tx_data_valid, serdes_tx_data);
        end
    end

endmodule