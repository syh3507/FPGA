`timescale 1ns / 1ps

module tb_Rx_BlockSync();

    logic       clk;
    logic       rst;
    logic [1:0] serdes_rx_head;
    logic       serdes_rx_head_valid;
    logic       rx_gbx_bitslip;
    logic       block_locked;

    // 实例化修正后的模块
    Rx_BlockSync uut (
        .clk(clk),
        .rst(rst),
        .serdes_rx_head(serdes_rx_head),
        .serdes_rx_head_valid(serdes_rx_head_valid),
        .rx_gbx_bitslip(rx_gbx_bitslip),
        .block_locked(block_locked)
    );

    // 时钟生成
    initial clk = 0;
    always #3.2 clk = ~clk;

    // 任务：发送一个同步头
    task send_header(input [1:0] head);
        begin
            serdes_rx_head <= head;
            serdes_rx_head_valid <= 1;
            @(posedge clk);
            serdes_rx_head_valid <= 0;
            // 模拟 10GBASE-R Gearbox，每 33 拍有效一次，这里简单用间隔模拟
            @(posedge clk); 
        end
    endtask

    initial begin
        // 初始化
        rst = 1;
        serdes_rx_head = 2'b00;
        serdes_rx_head_valid = 0;
        #20;
        rst = 0;
        #20;

        $display("--- 阶段 1：模拟未对齐的乱码，预期会不断触发 bitslip ---");
        repeat(5) begin
            send_header(2'b11); // 非法头
            // 等待 bitslip_low_cycles 冷却时间过去
            repeat(10) @(posedge clk); 
        end

        $display("--- 阶段 2：模拟成功对齐，连续发送 64 个合法头 ---");
        repeat(80) send_header(2'b01);
        
        // 此时 block_locked 应该为 1
        #10;
        if(block_locked) $display(">> 测试通过：已成功拉高 block_locked！");
        else $display(">> 测试失败：未能锁定！");

        $display("--- 阶段 3：锁定状态下注入少量错误 (少于 16 个)，预期保持锁定 ---");
        repeat(10) send_header(2'b00); // 10 个错误
        repeat(54) send_header(2'b10); // 54 个正确 (凑满一个 64 的窗口)
        
        #10;
        if(block_locked) $display(">> 测试通过：少量错误未导致失锁，容错机制正常！");
        else $display(">> 测试失败：过早失锁！");

        $display("--- 阶段 4：注入连续超过 16 个错误，预期立即失锁 ---");
        repeat(16) send_header(2'b11);
        
        #10;
        if(!block_locked) $display(">> 测试通过：达到 16 个错误阈值，成功拉低 block_locked 并触发 Bitslip！");
        else $display(">> 测试失败：未能正确失锁！");

        #100;
        $finish;
    end

    // 波形记录 (适用于 Vivado/ModelSim)
    initial begin
        $dumpfile("tb_Rx_BlockSync.vcd");
        $dumpvars(0, tb_Rx_BlockSync);
    end

endmodule