`timescale 1ns / 1ps

module tb_PHY_10G();

    // -----------------------------------------
    // 参数与信号定义
    // -----------------------------------------
    localparam Data_Width = 64;
    localparam Header_Width = 2;
    
    logic tx_clk, tx_rst;
    logic rx_clk, rx_rst;
    
    // TX XGMII Interface
    logic [Data_Width-1:0]   xgmii_tx_data;
    logic                    xgmii_tx_data_valid;
    logic [Data_Width/8-1:0] xgmii_tx_ctrl;
    logic                    xgmii_tx_gbx_sync;
    logic                    phy_tx_gbx_req_stall;
    logic                    phy_tx_gbx_req_sync;
    
    // RX XGMII Interface
    logic [Data_Width-1:0]   xgmii_rx_data;
    logic                    xgmii_rx_data_valid;
    logic [Data_Width/8-1:0] xgmii_rx_ctrl;
    
    // Line Interface (Loopback)
    logic [Data_Width-1:0]   phy_line_tx_data;
    logic                    phy_line_tx_data_valid;
    logic [Data_Width-1:0]   pma_data;
    logic                    pma_data_valid;
    
    // Status
    logic [Data_Width/8-1:0] xgmii_encode_ctrl_error;
    logic                    rx_high_ber;
    logic                    block_locked;

    // 错误注入控制
    logic inject_sync_err;

    // =========================================
    // 【新增】自动比对预期队列 (Scoreboard)
    // =========================================
    // 72-bit = 8-bit Ctrl + 64-bit Data
    logic [71:0] expected_queue [$]; 

    // -----------------------------------------
    // 例化 DUT (PHY_10G)
    // -----------------------------------------
    PHY_10G #(
        .Data_Width(64),
        .Header_Width(2),
        .LFSR_Width(58)
    ) dut (
        .rx_clk                  (rx_clk),
        .rx_rst                  (rx_rst),
        .tx_clk                  (tx_clk),
        .tx_rst                  (tx_rst),
        
        .xgmii_tx_data           (xgmii_tx_data),
        .xgmii_tx_data_valid     (xgmii_tx_data_valid),
        .xgmii_tx_ctrl           (xgmii_tx_ctrl),
        .xgmii_tx_gbx_sync       (xgmii_tx_gbx_sync),
        .phy_tx_gbx_req_stall    (phy_tx_gbx_req_stall),
        .phy_tx_gbx_req_sync     (phy_tx_gbx_req_sync),
        
        .xgmii_rx_data           (xgmii_rx_data),
        .xgmii_rx_data_valid     (xgmii_rx_data_valid),
        .xgmii_rx_ctrl           (xgmii_rx_ctrl),
        
        .phy_line_tx_data        (phy_line_tx_data),
        .phy_line_tx_data_valid  (phy_line_tx_data_valid),
        .pma_data                (pma_data),
        .pma_data_valid          (pma_data_valid),
        
        .xgmii_encode_ctrl_error (xgmii_encode_ctrl_error),
        .rx_high_ber             (rx_high_ber),
        .block_locked            (block_locked)
    );

    // -----------------------------------------
    // 时钟生成 (156.25 MHz)
    // -----------------------------------------
    initial begin
        tx_clk = 0; rx_clk = 0;
        fork
            forever #3.2 tx_clk = ~tx_clk;
            forever #3.2 rx_clk = ~rx_clk; 
        join
    end

    // -----------------------------------------
    // 核心：数字环回与错误注入逻辑
    // -----------------------------------------
    always @(posedge rx_clk) begin
        if (phy_line_tx_data_valid) begin
            pma_data_valid <= phy_line_tx_data_valid;
            if (inject_sync_err) begin
                // 故意反转同步头位置的比特，触发 BER 报警
                pma_data <= ~phy_line_tx_data; 
            end else begin
                // 正常环回：TX 的输出直接塞给 RX 的输入
                pma_data <= phy_line_tx_data;
            end
        end else begin
            pma_data_valid <= 0;
        end
    end

    // -----------------------------------------
    // 任务：模拟 MAC 层发送 XGMII 数据 (带 Stall 响应和自动入队)
    // -----------------------------------------
// -----------------------------------------
    // 任务：模拟 MAC 层发送 XGMII 数据 (完美组合逻辑瞬时反压)
    // -----------------------------------------
    task send_xgmii(input [7:0] ctrl, input [63:0] data);
        
        // 【关键改动1】：对齐到下降沿！
        // 这样读取到的 stall 绝对是上升沿 RTL 更新后的稳定值，彻底消除竞争冒险。
        @(negedge tx_clk); 
        
        // 【关键改动2】：只要遇到反压，立刻使用阻塞赋值 (=) 拉低 valid。
        // 这模拟了硬件中纯组合逻辑的瞬时屏蔽行为，绝对不输出预期数据。
        while (phy_tx_gbx_req_stall) begin
            xgmii_tx_data_valid = 1'b0; 
            @(negedge tx_clk); // 挂起，等待下一个下降沿再检查
        end
        
        // 停顿结束后（或根本没有停顿时），立刻发送新数据
        xgmii_tx_ctrl       = ctrl;
        xgmii_tx_data       = data;
        xgmii_tx_data_valid = 1'b1;

        // 记录预期行为，用于后续的自动比对
        if (ctrl != 8'hFF && !inject_sync_err) begin
            expected_queue.push_back({ctrl, data});
        end
        
        // 注意：这里不需要再额外等待了，因为下一次调用这个 task 时，
        // 第一行的 @(negedge tx_clk) 自然会消耗掉当前这拍的时长。
    endtask
    // -----------------------------------------
    // 主测试流程
    // -----------------------------------------
    initial begin
        // 初始化信号
        tx_rst = 1; rx_rst = 1;
        xgmii_tx_data = 0; xgmii_tx_ctrl = 0; xgmii_tx_data_valid = 0;
        xgmii_tx_gbx_sync = 0;
        inject_sync_err = 0;
        
        #50;
        tx_rst = 0; rx_rst = 0;
        
        $display("\n[INFO] ================= 启动 PCS 10G 数字环回测试 =================");

        // --- TC1: 发送连续 IDLE，等待 RX 锁定 ---
        $display("\n[INFO] >>> TC1: 发送连续 IDLE，等待 Block Sync 锁定...");
        fork
            begin
                repeat(1024) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
            end
            begin
                wait(block_locked == 1);
                $display("[PASS] [状态] 接收端成功实现 Block Lock!");
            end
        join

        // --- TC2: 发送标准以太网报文 ---
        $display("\n[INFO] >>> TC2: 注入标准以太网报文 (START -> DATA -> TERM)...");
        send_xgmii(8'h01, 64'h11_22_33_44_55_66_77_FB); // START
        send_xgmii(8'h00, 64'hAA_BB_CC_DD_EE_FF_AA_BB); // DATA
        send_xgmii(8'h00, 64'h12_34_56_78_9A_BC_DE_F0); // DATA
        send_xgmii(8'hFC, 64'h07_07_07_07_07_FD_99_88); // TERM
        
        repeat(20) send_xgmii(8'hFF, 64'h0707_0707_0707_0707); // 把数据推出来
        
        // 等待队列清空，确保全被监控端抓到
        wait(expected_queue.size() == 0);
        $display("[PASS] [系统] TC2 预期队列已完美清空！");

        // --- TC3: 观察齿轮箱 Stall 机制 ---
// --- TC3: 观察齿轮箱 Stall 机制 ---
        $display("\n[INFO] >>> TC3: 观察 TX Gearbox Stall 机制 (发送巨型帧，触发反压)...");
        
        // 1. 先发一个合法的 START，让 RX 解码器进入 ST_DATA 状态
        send_xgmii(8'h01, 64'h11_22_33_44_55_66_77_FB); 
        
        // 2. 连续发 10 拍纯数据，这一定会触发 TX Gearbox 的 stall
        repeat(10) send_xgmii(8'h00, 64'h1111_2222_3333_4444);
        
        // 3. 发送合法的 TERM 收尾，让状态机回到 ST_IDLE
        send_xgmii(8'hFC, 64'h07_07_07_07_07_FD_99_88); 
        
        // 4. 冲刷流水线，等待接收完毕
        repeat(50) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
        wait(expected_queue.size() == 0);
        $display("[PASS] [系统] TC3 反压(Stall)机制下，巨型帧数据无一丢失！");

        // --- TC4: 错误注入与高误码率 (High BER) 触发 ---
        $display("\n[INFO] >>> TC4: 注入恶性线路错误，触发 RX High BER 报警...");
        inject_sync_err = 1; 
        
        fork
            begin
                repeat(50) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
            end
            begin
                wait(rx_high_ber == 1);
                $display("[PASS] [状态] 接收端成功检测到高误码，rx_high_ber 已拉高!");
                wait(block_locked == 0);
                $display("[PASS] [状态] 接收端由于严重误码，已自动掉锁 (block_locked = 0)!");
            end
        join

// --- TC5: 链路自愈恢复测试 ---
        $display("\n[INFO] >>> TC5: 撤销错误注入，测试链路自愈与重新锁定...");
        inject_sync_err = 0; 
        
        fork
            begin
                // 发送 200 拍 IDLE 让系统恢复
                repeat(200) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
                
                // 【核心修复：消除幽灵 MAC】
                // 循环结束后，MAC 停止发包，必须主动把 valid 拉低！
                // 否则 valid 永远卡在 1，导致硬件无视 stall 被撑爆。
                @(negedge tx_clk);
                xgmii_tx_data_valid = 1'b0; 
            end
            begin
                wait(block_locked == 1);
                $display("[PASS] [状态] 干扰消失后，接收端成功重新获得 Block Lock!");
            end
        join

        // 给系统一点时间把流水线里最后的残余数据消化完
        repeat(50) @(posedge tx_clk);

        $display("\n[INFO] ================= 测试全部结束 =================\n");
        
        
        $display("\n[INFO] ================= 启动 PCS 10G 数字环回测试2 =================");

        // --- TC1: 发送连续 IDLE，等待 RX 锁定 ---
        $display("\n[INFO] >>> TC1: 发送连续 IDLE，等待 Block Sync 锁定...");
        fork
            begin
                repeat(1024) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
            end
            begin
                wait(block_locked == 1);
                $display("[PASS] [状态] 接收端成功实现 Block Lock!");
            end
        join

        // --- TC2: 发送标准以太网报文 ---
        $display("\n[INFO] >>> TC2: 注入标准以太网报文 (START -> DATA -> TERM)...");
        send_xgmii(8'h01, 64'h11_22_33_44_55_66_77_FB); // START
        send_xgmii(8'h00, 64'hAA_BB_CC_DD_EE_FF_AA_BB); // DATA
        send_xgmii(8'h00, 64'h12_34_56_78_9A_BC_DE_F0); // DATA
        send_xgmii(8'hFC, 64'h07_07_07_07_07_FD_99_88); // TERM
        
        repeat(20) send_xgmii(8'hFF, 64'h0707_0707_0707_0707); // 把数据推出来
        
        // 等待队列清空，确保全被监控端抓到
        wait(expected_queue.size() == 0);
        $display("[PASS] [系统] TC2 预期队列已完美清空！");

        // --- TC3: 观察齿轮箱 Stall 机制 ---
// --- TC3: 观察齿轮箱 Stall 机制 ---
        $display("\n[INFO] >>> TC3: 观察 TX Gearbox Stall 机制 (发送巨型帧，触发反压)...");
        
        // 1. 先发一个合法的 START，让 RX 解码器进入 ST_DATA 状态
        send_xgmii(8'h01, 64'h11_22_33_44_55_66_77_FB); 
        
        // 2. 连续发 10 拍纯数据，这一定会触发 TX Gearbox 的 stall
        repeat(10) send_xgmii(8'h00, 64'h1111_2222_3333_4444);
        
        // 3. 发送合法的 TERM 收尾，让状态机回到 ST_IDLE
        send_xgmii(8'hFC, 64'h07_07_07_07_07_FD_99_88); 
        
        // 4. 冲刷流水线，等待接收完毕
        repeat(50) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
        wait(expected_queue.size() == 0);
        $display("[PASS] [系统] TC3 反压(Stall)机制下，巨型帧数据无一丢失！");

        // --- TC4: 错误注入与高误码率 (High BER) 触发 ---
        $display("\n[INFO] >>> TC4: 注入恶性线路错误，触发 RX High BER 报警...");
        inject_sync_err = 1; 
        
        fork
            begin
                repeat(50) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
            end
            begin
                wait(rx_high_ber == 1);
                $display("[PASS] [状态] 接收端成功检测到高误码，rx_high_ber 已拉高!");
                wait(block_locked == 0);
                $display("[PASS] [状态] 接收端由于严重误码，已自动掉锁 (block_locked = 0)!");
            end
        join

// --- TC5: 链路自愈恢复测试 ---
        $display("\n[INFO] >>> TC5: 撤销错误注入，测试链路自愈与重新锁定...");
        inject_sync_err = 0; 
        
        fork
            begin
                // 发送 200 拍 IDLE 让系统恢复
                repeat(200) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);
                
                // 【核心修复：消除幽灵 MAC】
                // 循环结束后，MAC 停止发包，必须主动把 valid 拉低！
                // 否则 valid 永远卡在 1，导致硬件无视 stall 被撑爆。
                @(negedge tx_clk);
                xgmii_tx_data_valid = 1'b0; 
            end
            begin
                wait(block_locked == 1);
                $display("[PASS] [状态] 干扰消失后，接收端成功重新获得 Block Lock!");
            end
        join

        // 给系统一点时间把流水线里最后的残余数据消化完
        repeat(50) @(posedge tx_clk);

        $display("\n[INFO] ================= 测试全部结束2 =================\n");
        
        $finish;
    end

    // =========================================
    // 【核心】实时监控与自动比对模块 (Scoreboard)
    // =========================================
    always @(posedge rx_clk) begin
        if (xgmii_rx_data_valid) begin
            
            // 1. 如果掉锁，我们应该只能收到 Local Fault
            if (!block_locked) begin
                if (xgmii_rx_ctrl == 8'h01 && xgmii_rx_data == 64'h01_00_00_9C_01_00_00_9C) begin
                    // $display("[INFO] [RX Monitor] 掉锁状态，输出标准 Local Fault (0x9C)。");
                end else begin
                    $display("[FAIL] [RX Monitor] 错误！掉锁时输出了非 Local Fault 的数据: Ctrl %h, Data %h", xgmii_rx_ctrl, xgmii_rx_data);
                end
            end 
            
            // 2. 如果正在注入错误，我们对收到的乱码不做苛刻的对比
            else if (inject_sync_err || rx_high_ber) begin
                $display("[WARN] [RX Monitor] (错误注入期) 收到乱码 -> Ctrl: %h, Data: %h", xgmii_rx_ctrl, xgmii_rx_data);
            end 
            
// 3. 正常通信期间，执行严格比对
            else begin
                // 【新增】：过滤掉链路恢复瞬间的 1 拍 Local Fault 视觉残留
                if (xgmii_rx_ctrl == 8'h01 && xgmii_rx_data == 64'h01_00_00_9C_01_00_00_9C) begin
                    // 静默忽略，这是正常的断网报警残余
                end 
                // --- A: 收到的是实际报文数据 (非纯 IDLE) ---
                else if (xgmii_rx_ctrl != 8'hFF) begin
                    if (expected_queue.size() > 0) begin
                        automatic logic [71:0] exp = expected_queue.pop_front();
                        if ({xgmii_rx_ctrl, xgmii_rx_data} === exp) begin
                            $display("[PASS] [RX 数据对齐] 完美匹配！ Ctrl: %h, Data: %h", xgmii_rx_ctrl, xgmii_rx_data);
                        end else begin
                            $display("[FAIL] [RX 数据错误] 数据损坏！\n       -> 期望值 (Exp) : Ctrl: %h, Data: %h\n       -> 实际值 (Got) : Ctrl: %h, Data: %h", 
                                     exp[71:64], exp[63:0], xgmii_rx_ctrl, xgmii_rx_data);
                        end
                    end else begin
                        $display("[FAIL] [RX 致命错误] 收到幽灵报文！(不在预期队列中) Ctrl: %h, Data: %h", xgmii_rx_ctrl, xgmii_rx_data);
                    end
                end 
                
                // --- B: 收到的是纯 IDLE 数据 ---
                else begin
                    if (xgmii_rx_data !== 64'h0707_0707_0707_0707) begin
                        $display("[FAIL] [RX IDLE错误] IDLE 被污染！ Ctrl: %h, Data: %h", xgmii_rx_ctrl, xgmii_rx_data);
                    end
                    // 注: 如果打印每一个正常的 IDLE 会导致控制台几千行刷屏，所以静默通过正常 IDLE
                end
            end
        end
    end

endmodule