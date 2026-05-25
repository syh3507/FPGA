`timescale 1ns / 1ps

module tb_Tx_Scrambler();

    // --- Parameters ---
    parameter Data_Width = 64;
    parameter LFSR_Width = 58;

    // --- Signals ---
    logic clk;
    logic rst;
    logic sim;

    logic [Data_Width-1:0] encoded_tx_data;
    
    // 外部维护的 Seed 寄存器
    logic [LFSR_Width-1:0] current_Seed;
    wire  [LFSR_Width-1:0] next_Seed_out;
    
    wire  [Data_Width-1:0] scramblered_data;

    // --- DUT Instantiation ---
    Tx_Scrambler #(
        .Data_Width(Data_Width),
        .LFSR_Width(LFSR_Width)
    ) u_Tx_Scrambler (
        .encoded_tx_data  (encoded_tx_data),
        .Seed             (current_Seed),
        .scramblered_data (scramblered_data),
        .next_Seed        (next_Seed_out)
    );

    // --- Clock Generation ---
    initial begin
        clk = 0;
        forever #3.2 clk = ~clk; 
    end

    // --- Seed State Update (模拟时序逻辑) ---
    always_ff @(posedge clk) begin
        if (rst) begin
            // 10G 加扰器初始状态通常为全 1
            current_Seed <= '1; 
        end else begin
            // 把组合逻辑计算出的下一个状态打一拍，变成当前的 Seed
            current_Seed <= next_Seed_out;
        end
    end

    // --- Test Stimulus ---
    initial begin
        sim = 0;
        // 初始化
        rst = 1;
        encoded_tx_data = 64'h0;
        
        #20;
        rst = 0;
        sim = 1;
        @(posedge clk);

        $display("--- Test Started ---");

        // 发送连续的全 0 数据，观察扰码器是否能产生伪随机序列
        encoded_tx_data <= 64'h0000_0000_0000_0000;
        repeat(5) @(posedge clk);

        // 发送真实的数据载荷
        encoded_tx_data <= 64'h1122_3344_5566_7788;
        @(posedge clk);
        encoded_tx_data <= 64'hAABB_CCDD_EEFF_9900;
        @(posedge clk);
        
        // 再次发送全 0
        encoded_tx_data <= 64'h0000_0000_0000_0000;
        repeat(5) @(posedge clk);

        #50;
        sim = 0;
        $display("--- Test Finished ---");
        $finish;
    end

    // --- Monitor 输出观测 ---
    initial begin
        $monitor("Time=%0t | Data_In=%h | Scrambled_Out=%h | Current_Seed=%h", 
                 $time, encoded_tx_data, scramblered_data, current_Seed);
    end

endmodule