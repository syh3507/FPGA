`timescale 1ns / 1ps

module tb_Xgmii_Decode();

    // -----------------------------------------
    // 信号定义
    // -----------------------------------------
    logic        clk;
    logic        rst;
    
    logic [63:0] encoded_rx_data;
    logic        encoded_rx_data_valid;
    logic [1:0]  encoded_rx_hdr;
    logic        encoded_rx_hdr_valid;
    
    logic [63:0] xgmii_rx_data;
    logic        xgmii_rx_data_valid;
    logic [7:0]  xgmii_rx_ctrl;
    
    logic        rx_high_ber;
    logic        block_locked;

    // -----------------------------------------
    // 例化 DUT
    // -----------------------------------------
    Xgmii_64B66_Decode_v2 #(
        .Data_Width(64),
        .Header_Width(2)
    ) dut (
        .clk                   (clk),
        .rst                   (rst),
        .encoded_rx_data       (encoded_rx_data),
        .encoded_rx_data_valid (encoded_rx_data_valid),
        .encoded_rx_hdr        (encoded_rx_hdr),
        .encoded_rx_hdr_valid  (encoded_rx_hdr_valid),
        .xgmii_rx_data         (xgmii_rx_data),
        .xgmii_rx_data_valid   (xgmii_rx_data_valid),
        .xgmii_rx_ctrl         (xgmii_rx_ctrl),
        .rx_high_ber           (rx_high_ber),
        .block_locked          (block_locked)
    );

    // -----------------------------------------
    // 时钟生成 (156.25 MHz -> T=6.4ns)
    // -----------------------------------------
    initial clk = 0;
    always #3.2 clk = ~clk;

    // -----------------------------------------
    // 测试任务 (Tasks)
    // -----------------------------------------
    // 发送激励（在下降沿发送，保证建立/保持时间）
    task send_block(input [1:0] hdr, input [63:0] data, input valid);
        @(negedge clk);
        encoded_rx_hdr        = hdr;
        encoded_rx_data       = data;
        encoded_rx_hdr_valid  = valid;
        encoded_rx_data_valid = valid;
    endtask

    // 检查结果（在下一个下降沿检查上一拍的处理结果）
    task check_result(input string case_name, input [7:0] exp_ctrl, input [63:0] exp_data, input exp_valid);
        @(negedge clk);
        if (xgmii_rx_data_valid !== exp_valid) begin
            $error("[%s] FAIL! Valid mismatch. Exp: %b, Got: %b", case_name, exp_valid, xgmii_rx_data_valid);
        end else if (exp_valid && (xgmii_rx_ctrl !== exp_ctrl || xgmii_rx_data !== exp_data)) begin
            $error("[%s] FAIL! \nExp Ctrl: %h, Data: %h \nGot Ctrl: %h, Data: %h", 
                   case_name, exp_ctrl, exp_data, xgmii_rx_ctrl, xgmii_rx_data);
        end else begin
            $display("[%s] PASS.", case_name);
        end
    endtask

    // -----------------------------------------
    // 主测试流程
    // -----------------------------------------
    initial begin
        // 1. 初始化
        rst = 1;
        rx_high_ber = 0;
        block_locked = 0;
        encoded_rx_data = 0;
        encoded_rx_hdr = 0;
        encoded_rx_data_valid = 0;
        encoded_rx_hdr_valid = 0;
        #20;
        rst = 0;

        $display("\n=================== 启动 64B/66B 解码器测试 ===================");

        // --- Test Case 1: 未锁定状态测试 ---
        send_block(2'b01, 64'h0000_0000_0000_001E, 1);
        check_result("TC1: Unlocked State", 8'h01, 64'h0100009C_0100009C, 1);

        // 获得锁定
        @(negedge clk);
        block_locked = 1;

        // --- Test Case 2: 正常的 IDLE 块 ---
        // 0x1E类型，后续全是 0x00(解压后为0x07)
        send_block(2'b01, 64'h0000_0000_0000_001E, 1);
        check_result("TC2: Pure IDLE Block", 8'hFF, 64'h0707_0707_0707_0707, 1);

        // --- Test Case 3: 正常的报文开始 (START) ---
        // 0x78类型，报文数据 D1~D7 = 11 22 33 44 55 66 77
        send_block(2'b01, 64'h7766_5544_3322_1178, 1);
        check_result("TC3: START Block", 8'h01, 64'h7766_5544_3322_11FB, 1);

        // --- Test Case 4: 正常的纯数据 (DATA) ---
        // SYNC_DATA (2'b10), 报文数据全是 0xAA
        send_block(2'b10, 64'hAAAA_AAAA_AAAA_AAAA, 1);
        check_result("TC4: Pure DATA Block", 8'h00, 64'hAAAA_AAAA_AAAA_AAAA, 1);

        // --- Test Case 5: 正常的报文结束 (TERM_1) ---
        // 0x99类型，D0=0xBB, 后面全空闲
        send_block(2'b01, 64'h0000_0000_0000_BB99, 1);
        check_result("TC5: TERMINATE 1 Block", 8'hFE, 64'h0707_0707_0707_FDBB, 1);

        // --- Test Case 6: Gearbox 速率匹配停顿 ---
        // Valid 拉低一拍
        send_block(2'b01, 64'h0, 0);
        check_result("TC6: Gearbox Stall (Valid=0)", 8'hxx, 64'hxx, 0);

        // --- Test Case 7: 有序集 (Sequence Ordered Set) ---
        // 0x2D类型，O4=0(SEQ_OS), 后面跟数据 11 22 33
        // [39:36]=0, [63:40]=332211
        send_block(2'b01, 64'h3322_1100_0000_002D, 1);
        check_result("TC7: Sequence OS Block", 8'h1F, 64'h3322_119C_0707_0707, 1);

        // --- Test Case 8: 错误注入 - 在 IDLE 状态收到纯数据 ---
        send_block(2'b10, 64'hFFFF_FFFF_FFFF_FFFF, 1);
        check_result("TC8: Error Inject (Data in IDLE)", 8'hFF, 64'hFEFE_FEFE_FEFE_FEFE, 1);

        // --- Test Case 9: 错误注入 - 报文被异常截断 ---
        // 先发送一个 START 进入 DATA 状态
        send_block(2'b01, 64'h7766_5544_3322_1178, 1);
        check_result("TC9.1: Enter DATA State", 8'h01, 64'h7766_5544_3322_11FB, 1);
        // 没发 TERM，直接发一个纯 IDLE 块 (模拟线路上丢了结束符)
        send_block(2'b01, 64'h0000_0000_0000_001E, 1);
        check_result("TC9.2: Truncated Frame (IDLE in DATA)", 8'hFF, 64'h0707_0707_0707_0707, 1);

        // 验证状态机是否成功恢复到了 IDLE
        send_block(2'b01, 64'h0000_0000_0000_001E, 1);
        check_result("TC9.3: State recovered to IDLE", 8'hFF, 64'h0707_0707_0707_0707, 1);

        // --- Test Case 10: High BER 报警测试 ---
        @(negedge clk);
        rx_high_ber = 1; // 突然误码率飙升
        send_block(2'b01, 64'h0000_0000_0000_001E, 1);
        check_result("TC10: High BER Triggered", 8'h01, 64'h0100009C_0100009C, 1);

        $display("=================== 所有测试用例执行完毕！ ===================\n");
        $finish;
    end
endmodule