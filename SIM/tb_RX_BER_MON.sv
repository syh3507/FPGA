`timescale 1ns / 1ps

module tb_RX_BER_MON();
    logic clk;
    logic rst;
    logic [1:0] head;
    logic valid;
    logic locked;
    logic hi_ber;

    // 实例化 DUT，缩短时间窗口用于快速仿真
    RX_BER_MON #(
        .CLK_10G3125_125us(16'd100) 
    ) dut (
        .clk(clk),
        .rst(rst),
        .serdes_rx_head(head),
        .serdes_rx_head_valid(valid),
        .block_locked(locked),
        .rx_high_ber(hi_ber)
    );

    // 100MHz 时钟
    initial clk = 0;
    always #5 clk = ~clk;

    // 模拟 Gearbox 吐出同步头的任务 (带停顿)
    task send_blocks(input int count, input [1:0] h_type);
        repeat(count) begin
            head  = h_type;
            valid = 1;
            @(posedge clk);
            valid = 0;
            // 模拟 10G Gearbox 的 32:33 比例，偶尔停顿
            repeat(1) @(posedge clk); 
        end
    endtask

    initial begin
        // 初始化
        rst = 1; head = 0; valid = 0; locked = 0;
        #50 rst = 0;
        @(posedge clk);

        $display("\n--- 场景 1: 未锁定状态下输入乱码 ---");
        // 此时 locked=0，输入再多错头，hi_ber 也应保持 0
        locked = 0;
        send_blocks(20, 2'b00); 
        #20;
        if (!hi_ber) $display("PASS: 未锁定状态未发生误报。");

        $display("\n--- 场景 2: 锁定后输入少量错误 (不足16个) ---");
        locked = 1;
        send_blocks(10, 2'b11); // 发送 10 个错头
        send_blocks(90, 2'b01); // 凑满一个窗口 (100)
        #20;
        if (!hi_ber) $display("PASS: 少量错误被容忍，hi_ber 未拉高。");

        $display("\n--- 场景 3: 注入大量错误触发报警 ---");
        send_blocks(16, 2'b11); // 连续发 16 个错头
        #20;
        if (hi_ber) $display("PASS: 满 16 个错误，hi_ber 成功立即拉高！");

        $display("\n--- 场景 4: 链路恢复，自动解除警报 ---");
        // 继续发正确的数据，填满当前窗口并进入下一个窗口
        send_blocks(84 , 2'b10); 
        send_blocks(100, 2'b01); 
        #20;
        if (!hi_ber) $display("PASS: 窗口刷新后无新错误，hi_ber 成功拉低解除警报！");

        #50 $finish;
    end
endmodule