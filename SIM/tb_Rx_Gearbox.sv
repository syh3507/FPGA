`timescale 1ns / 1ps

module tb_Rx_Gearbox;

    // 参数定义
    parameter Data_Width   = 64;
    parameter Header_Width = 2;

    // 信号声明
    logic                    clk;
    logic                    rst;
    logic [Data_Width-1:0]   serdes_rx_data;
    logic                    serdes_rx_data_valid;
    logic [Header_Width-1:0] serdes_rx_head;
    logic                    serdes_rx_head_valid;
    logic                    rx_gbx_bitslip;
    logic [Data_Width-1:0]   pma_data;

    // 实例化待测模块 (DUT)
    Rx_Gearbox #(
        .Data_Width  (Data_Width),
        .Header_Width(Header_Width)
    ) dut (
        .clk                 (clk),
        .rst                 (rst),
        .serdes_rx_data      (serdes_rx_data),
        .serdes_rx_data_valid(serdes_rx_data_valid),
        .serdes_rx_head      (serdes_rx_head),
        .serdes_rx_head_valid(serdes_rx_head_valid),
        .rx_gbx_bitslip      (rx_gbx_bitslip),
        .pma_data            (pma_data)
    );

    // 生成 156.25MHz 时钟 (周期 6.4ns)
    initial begin
        clk = 0;
        forever #3.2 clk = ~clk;
    end

    // 模拟 PMA 数据流，每拍递增方便观察错位
    always_ff @(posedge clk) begin
        if (rst) begin
            pma_data <= 64'h0000_0000_0000_0001; // 从 1 开始
        end else begin
            // 简单模拟伪随机或连续数据，这里用简单的累加器
            pma_data <= pma_data + 64'h0000_0000_0000_0001; 
        end
    end

    // 测试序列
    initial begin
        // 初始化信号
        rst            = 1;
        rx_gbx_bitslip = 0;
        
        // 保持复位
        #20;
        @(posedge clk);
        rst = 0;

        // 阶段 1：观察正常运作状态
        // 预期表现：前两个周期 accum = 64, 128 -> 第 2 周期 valid 输出
        // 接下来它会以 "输出 32 次 valid，暂停 1 次" 的规律循环。
        #500; 

        // 阶段 2：注入 Bitslip
        // 等待一个时钟周期边缘，产生一次单拍 bitslip
        @(posedge clk);
        rx_gbx_bitslip = 1;
        @(posedge clk);
        rx_gbx_bitslip = 0;

        // 观察 slip 后数据的平移情况
        #200;

        // 再注入一次 Bitslip
        @(posedge clk);
        rx_gbx_bitslip = 1;
        @(posedge clk);
        rx_gbx_bitslip = 0;

        // 观察稳定态
        #1000;
        $finish;
    end

endmodule