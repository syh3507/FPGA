`timescale 1ns / 1ps

module tb_PHY_TX_10G();

    // --- 1. 参数设置 ---
    parameter Data_Width   = 64;
    parameter Header_Width = 2;
    parameter LFSR_Width   = 58;

    // --- 2. 信号声明 ---
    logic clk = 0;
    logic rst = 0;

    // 上游 XGMII 接口信号 (模拟 MAC 层输入)
    logic [Data_Width-1:0]   xgmii_tx_data;
    logic                    xgmii_tx_data_valid;
    logic [Data_Width/8-1:0] xgmii_tx_ctrl;
    logic                    xgmii_tx_gbx_sync;

    // 反压与同步信号观测
    wire                     phy_tx_gbx_req_stall;
    wire                     phy_tx_gbx_req_sync;
    
    // PMA/Serdes 侧输出信号观测
    wire [Data_Width-1:0]    phy_line_tx_data;
    wire                     phy_line_tx_data_valid;
    
    wire [Data_Width/8-1:0]  xgmii_encode_ctrl_error;

    // --- 3. 实例化顶层 DUT ---
    PHY_TX_10G #(
        .Data_Width(Data_Width),
        .Header_Width(Header_Width),
        .LFSR_Width(LFSR_Width)
    ) dut (
        .clk                     (clk),
        .rst                     (rst),
        .xgmii_tx_data           (xgmii_tx_data),
        .xgmii_tx_data_valid     (xgmii_tx_data_valid),
        .xgmii_tx_ctrl           (xgmii_tx_ctrl),
        .xgmii_tx_gbx_sync       (xgmii_tx_gbx_sync),
        .phy_tx_gbx_req_stall    (phy_tx_gbx_req_stall),
        .phy_tx_gbx_req_sync     (phy_tx_gbx_req_sync),
        .phy_line_tx_data        (phy_line_tx_data),
        .phy_line_tx_data_valid  (phy_line_tx_data_valid),
        .xgmii_encode_ctrl_error (xgmii_encode_ctrl_error)
    );

    // --- 4. 时钟生成 (156.25MHz for 10GBASE-R) ---
    always #3.2 clk = ~clk;

    // --- 5. 辅助 Task：发送单拍 XGMII 数据 ---
    // 带有 Stall 处理：如果收到 Gearbox 的反压，则保持当前状态等待
    task send_xgmii_block(input logic [63:0] data, input logic [7:0] ctrl);
        begin
            // 检查反压，如果 Gearbox 请求 stall，则暂停送新数据
            while (phy_tx_gbx_req_stall) begin
                @(posedge clk);
            end
            xgmii_tx_data       <= data;
            xgmii_tx_ctrl       <= ctrl;
            xgmii_tx_data_valid <= 1'b1;
            @(posedge clk);
        end
    endtask

    // --- 6. 测试激励注入 ---
    initial begin
        // 初始化信号
        rst                 = 1;
        xgmii_tx_data       = '0;
        xgmii_tx_ctrl       = '0;
        xgmii_tx_data_valid = 0;
        xgmii_tx_gbx_sync   = 0;

        #30;
        rst = 0;
        @(posedge clk);
        
        $display("\n[%0t] 测试开始：发送 IDLE 序列...", $time);
        // 发送 5 拍 IDLE
        repeat(5) send_xgmii_block(64'h0707_0707_0707_0707, 8'hFF);

        $display("\n[%0t] 注入 START 字符与载荷...", $time);
        // START 字符 (Lane 0), 后接 7 字节数据
        send_xgmii_block(64'hAA_BB_CC_DD_EE_FF_11_FB, 8'h01); 

        $display("\n[%0t] 连续发送纯数据载荷，触发 Gearbox 反压机制...", $time);
        // 连续发送 35 拍纯数据 (Ctrl = 0)
        // 这个长度足以触发 Gearbox 在第 32 拍产生的 Stall 信号
        for (int i = 0; i < 35; i++) begin
            send_xgmii_block({32'h12345678, 32'(i)}, 8'h00);
        end

        $display("\n[%0t] 注入 TERM 字符结束数据包...", $time);
        // TERM 字符 (Lane 0)
        send_xgmii_block(64'h07_07_07_07_07_07_07_FD, 8'hFF);

        $display("\n[%0t] 发送 IDLE 序列冲刷流水线...", $time);
        // 继续发送 IDLE 将流水线内的数据全部挤出
        repeat(10) send_xgmii_block(64'h0707_0707_0707_0707, 8'hFF);

        // 停止发送
        xgmii_tx_data_valid = 0;
        #100;
        
        $display("\n[%0t] 测试完成！", $time);
        $finish;
    end

    // --- 7. 结果观测与打印 ---
    always_ff @(posedge clk) begin
        if (!rst && phy_line_tx_data_valid) begin
            $display("[%0t] [PMA TX OUT] Valid: 1 | Data: %h", $time, phy_line_tx_data);
        end
        if (!rst && phy_tx_gbx_req_stall) begin
            $display("[%0t] [GEARBOX STALL] Gearbox 请求上游暂停发送 (Stall=1)！", $time);
        end
    end

endmodule