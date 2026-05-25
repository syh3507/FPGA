`timescale 1ns / 1ps

module tb_Tx_GearBox();

    // ==========================================
    // 参数与信号声明
    // ==========================================
    parameter Data_Width = 64;
    parameter Header_Width = 2;

    logic clk = 0;
    logic rst = 0;

    // 输入信号
    logic [Data_Width-1:0]   serdes_tx_data;
    logic                    serdes_tx_data_valid;
    logic [Header_Width-1:0] serdes_tx_hdr;
    logic                    serdes_tx_hdr_valid;
    logic                    serdes_tx_gbx_sync;

    // 输出信号
    wire                     serdes_tx_gbx_req_stall;
    wire                     serdes_tx_gbx_req_sync;
    wire [Data_Width-1:0]    phy_line_tx_data;
    wire                     phy_line_tx_data_valid;

    // ==========================================
    // 实例化被测模块 (DUT)
    // ==========================================
    Tx_GearBox #(
        .Data_Width(Data_Width),
        .Header_Width(Header_Width)
    ) dut (
        .clk(clk),
        .rst(rst),
        .serdes_tx_data(serdes_tx_data),
        .serdes_tx_data_valid(serdes_tx_data_valid),
        .serdes_tx_hdr(serdes_tx_hdr),
        .serdes_tx_hdr_valid(serdes_tx_hdr_valid),
        .serdes_tx_gbx_sync(serdes_tx_gbx_sync),
        .serdes_tx_gbx_req_stall(serdes_tx_gbx_req_stall),
        .serdes_tx_gbx_req_sync(serdes_tx_gbx_req_sync),
        .phy_line_tx_data(phy_line_tx_data),
        .phy_line_tx_data_valid(phy_line_tx_data_valid)
    );

    // ==========================================
    // 时钟生成 (156.25MHz 周期为 6.4ns)
    // ==========================================
    always #3.2 clk = ~clk;

    // ==========================================
    // 测试激励
    // ==========================================
    int pkt_cnt = 0;

    initial begin
        // 1. 初始化
        rst = 1;
        serdes_tx_gbx_sync   = 0;
        serdes_tx_data       = 0;
        serdes_tx_hdr        = 0;
        serdes_tx_data_valid = 0;
        serdes_tx_hdr_valid  = 0;
        
        #30;
        rst = 0;
        @(posedge clk);
        $display("========================================");
        $display("   TX GearBox Testbench Started"   );
        $display("========================================");

        // 2. 连续发包测试 (发送 70 个 66-bit 数据块，测试跨越两次 stall)
        while (pkt_cnt < 70) begin
            @(posedge clk);
            
            // 核心交互逻辑：如果没有被反压 (stall 为 0)，则正常发新数据
            if (!serdes_tx_gbx_req_stall) begin
                // 造一些容易辨认的测试数据：高32位是标志符，低32位是包序号
                serdes_tx_data       <= {32'hA1A2_B1B2, pkt_cnt[31:0]};
                serdes_tx_hdr        <= (pkt_cnt % 2 == 0) ? 2'b01 : 2'b10;
                serdes_tx_data_valid <= 1;
                serdes_tx_hdr_valid  <= 1;
                pkt_cnt++;
            end 
            // 如果遇到反压 (stall 为 1)，则上游 PHY 必须暂停发数据
            else begin
                serdes_tx_data_valid <= 0;
                serdes_tx_hdr_valid  <= 0;
                $display("[%0t] ** Stall Detected! Upstream paused for 1 cycle. **", $time);
            end
        end

        // 3. 数据发送完毕，拉低 valid，等待最后积压的数据排空
        @(posedge clk);
        serdes_tx_data_valid <= 0;
        serdes_tx_hdr_valid  <= 0;

        // 跑一会空闲时钟让移位寄存器清空
        #200;
        $display("========================================");
        $display("   TX GearBox Testbench Finished");
        $display("========================================");
        $finish;
    end

    // ==========================================
    // 输出波形自动打印
    // ==========================================
    always_ff @(posedge clk) begin
        if (phy_line_tx_data_valid && !rst) begin
            $display("Time=%0t | VALID OUT | Output 64-bit Data: %h", $time, phy_line_tx_data);
        end
    end

endmodule