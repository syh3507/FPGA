`timescale 1ns / 1ps

module tb_xgmii_rx_axi();

    // --- 接口信号 ---
    logic        clk;
    logic        rst;
    logic [63:0] xgmii_rx_data;
    logic        xgmii_rx_data_valid;
    logic [7:0]  xgmii_rx_ctrl;
    
    logic [63:0] m_axis_tdata;
    logic [7:0]  m_axis_tkeep;
    logic        m_axis_tvalid;
    logic        m_axis_tlast;
    logic        m_axis_tuser;
    
    // --- 实例化待测模块 (DUT) ---
    xgmii_rx_axi #(
        .Data_Width(64),
        .Header_Width(2)
    ) dut (
        .clk(clk),
        .rst(rst),
        .xgmii_rx_data(xgmii_rx_data),
        .xgmii_rx_data_valid(xgmii_rx_data_valid),
        .xgmii_rx_ctrl(xgmii_rx_ctrl),
        .m_axis_rx_tdata(m_axis_tdata),
        .m_axis_rx_tkeep(m_axis_tkeep),
        .m_axis_rx_tvalid(m_axis_tvalid),
        .m_axis_rx_tlast(m_axis_tlast),
        .m_axis_rx_tuser(m_axis_tuser),
        .rx_max_pkt_len(16'd1518), // 恢复为标准最大包长
        .rx_enable(1'b1)
    );

    // --- 时钟生成 (156.25MHz) ---
    initial clk = 0;
    always #3.2 clk = ~clk;

    // ---------------------------------------------------------
    // 基础底层发送 Task (模拟物理层打拍)
    // ---------------------------------------------------------
    task send_xgmii(input [7:0] ctrl, input [63:0] data);
        @(posedge clk);
        #0.1; 
        xgmii_rx_data_valid = 1'b1;
        xgmii_rx_ctrl       = ctrl;
        xgmii_rx_data       = data;
    endtask

    // ---------------------------------------------------------
    // 【核心新增】纯软件计算 CRC32 (右移多项式 0xEDB88320)
    // ---------------------------------------------------------
    function automatic logic [31:0] get_fcs(const ref byte payload[]);
        logic [31:0] crc = 32'hFFFFFFFF;
        for (int i = 0; i < payload.size(); i++) begin
            crc = crc ^ payload[i]; // 每次异或一个字节
            for (int j = 0; j < 8; j++) begin
                if (crc[0]) crc = (crc >> 1) ^ 32'hEDB88320;
                else        crc = (crc >> 1);
            end
        end
        return ~crc; // 最终结果按位取反
    endfunction

    // ---------------------------------------------------------
    // 【核心新增】全自动打包并发送 Task (带正确 CRC 的对齐包)
    // ---------------------------------------------------------
    task send_valid_aligned_pkt(input byte payload[]);
        logic [31:0] fcs;
        byte         full_frame[];
        int          frame_len;
        int          num_beats;
        logic [63:0] data_beat;
        logic [7:0]  ctrl_beat;
        int          byte_idx;
        int          remain;

        // 1. 软件计算出完美的 FCS
        fcs = get_fcs(payload);
        
        // 2. 拼接 [Payload + 4字节FCS]
        frame_len = payload.size() + 4;
        full_frame = new[frame_len];
        foreach(payload[i]) full_frame[i] = payload[i];
        full_frame[frame_len-4] = fcs[7:0];   // LSB 先发
        full_frame[frame_len-3] = fcs[15:8];
        full_frame[frame_len-2] = fcs[23:16];
        full_frame[frame_len-1] = fcs[31:24]; // MSB 后发

        // 3. 发送物理层包头 (START + Preamble)
        send_xgmii(8'h01, 64'hD555_5555_5555_55FB);

        // 4. 发送满 8 字节的数据拍
        num_beats = frame_len / 8;
        byte_idx = 0;
        for (int b = 0; b < num_beats; b++) begin
            data_beat = 64'h0;
            for (int i = 0; i < 8; i++) begin
                data_beat[i*8 +: 8] = full_frame[byte_idx++];
            end
            send_xgmii(8'h00, data_beat);
        end

        // 5. 发送尾部残片 + TERM(0xFD) + IDLE(0x07) 填充
        if (byte_idx <= frame_len) begin
            remain = frame_len - byte_idx; // 取值范围: 0 到 7
            data_beat = 64'h0707_0707_0707_0707;
            ctrl_beat = 8'hFF;
            
            // 填充有效数据
            for (int i = 0; i < remain; i++) begin
                data_beat[i*8 +: 8] = full_frame[byte_idx++];
                ctrl_beat[i] = 1'b0; // 标记为纯数据
            end
            
            // 填入 TERM 符
            data_beat[remain*8 +: 8] = 8'hFD; 
            // ctrl_beat[remain] 之前已经初始化为 1 了，刚好标记为控制符！
            
            send_xgmii(ctrl_beat, data_beat);
        end
    endtask

    // --- 监控器：自动打印 AXIS 输出 ---
    always @(posedge clk) begin
        if (m_axis_tvalid) begin
            $display("[%0t] TDATA: %h | TKEEP: %b | TLAST: %b | TUSER(Err): %b | Len: %0d", 
                     $time, m_axis_tdata, m_axis_tkeep, m_axis_tlast, m_axis_tuser, dut.pkt_len_reg);
            
            // 如果包结束且没有错误，打印欢呼！
            if (m_axis_tlast && m_axis_tuser == 0) begin
                $display("      >>>>> ? PERFECT PACKET RECEIVED! CRC MATCHES! ? <<<<<");
            end
        end
    end

    // ---------------------------------------------------------
    // 测试激励主体
    // ---------------------------------------------------------
    int long_data = 1;
    initial begin
        byte test_payload[];
        
        rst = 1;
        xgmii_rx_data_valid = 0;
        xgmii_rx_ctrl = 8'hFF;
        xgmii_rx_data = 64'h0707_0707_0707_0707;
        #20 rst = 0;
        
        $display("\n========================================================");
        $display(">>> 系统初始化完成，开始测试正常带校验包");
        repeat(3) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);

// ---------------------------------------------------------
        // TC1: 正常短包 (对齐模式) -> 预期 TUSER = 1 (因为我们塞的是假数据，CRC必错)
        // ---------------------------------------------------------
        $display("\n========================================================");
        $display(">>> TC1: 发送 19 字节对齐短包 (预期: 触发 CRC 错误，不触发长度错误)");
        send_xgmii(8'h01, 64'hD555_5555_5555_55FB); // Preamble (不计入长度)
        send_xgmii(8'h00, 64'h1111_2222_3333_4444); // Payload 8 bytes
        send_xgmii(8'h00, 64'hAAAA_BBBB_CCCC_DDDD); // Payload 8 bytes
        send_xgmii(8'hF8, 64'h0707_0707_FD99_FFEE); // Payload 3 bytes + TERM
        repeat(4) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);

        // ---------------------------------------------------------
        // TC2: 超大包测试 -> 预期 TUSER = 1 (触发 rx_max_pkt_len 限制)
        // ---------------------------------------------------------
        $display("\n========================================================");
        $display(">>> TC2: 发送 1600 字节对齐长包 (预期: 触发超长包错误！)");
        send_xgmii(8'h01, 64'hD555_5555_5555_55FB); 
        for ( int j = 0; j < 200; j++ ) begin
            send_xgmii(8'h00, long_data++); 
        end
        send_xgmii(8'h80, 64'hFD00_0000_0000_0000); // TERM
        repeat(4) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);

        // ---------------------------------------------------------
        // TC3: 错位接收测试 (Lane Swapping) 
        // ---------------------------------------------------------
        $display("\n========================================================");
        $display(">>> TC3: 发送 13 字节错位包 (START @ Byte 4)");
        send_xgmii(8'h1F, 64'h5555_55FB_0707_0707); // START + 3 Byte 前导
        send_xgmii(8'h00, 64'h7856_3412_D555_5555); // 剩下的前导 + 4 Byte 载荷
        send_xgmii(8'h00, 64'h9999_8888_0000_0000); // 8 Byte 载荷
        send_xgmii(8'hFE, 64'h0707_0707_0707_FDAA); // 1 Byte 载荷 + TERM
        repeat(4) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);

        // ---------------------------------------------------------
        // TC4: 完美短包 (18 字节有效数据 -> 包含 FCS 共 22 字节)
        // ---------------------------------------------------------
        $display("\n========================================================");
        $display(">>> TC4: 全自动生成带真实 CRC 的包 (18 Bytes 载荷)");
        test_payload = new[18];
        // 随便填入一些 ARP/IP 包的模拟数据
        test_payload = '{8'hFF, 8'hFF, 8'hFF, 8'hFF, 8'hFF, 8'hFF, // Dest MAC: Broadcast
                         8'h11, 8'h22, 8'h33, 8'h44, 8'h55, 8'h66, // Src MAC
                         8'h08, 8'h06,                             // EtherType: ARP
                         8'hAA, 8'hBB, 8'hCC, 8'hDD};              // Payload
                         
        send_valid_aligned_pkt(test_payload);
        repeat(5) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);

        // ---------------------------------------------------------
        // TC5: 完美短包 (刚好 28 字节 -> 加上 FCS 刚好 32 字节，整除无碎拍)
        // ---------------------------------------------------------
        $display("\n========================================================");
        $display(">>> TC5: 全自动生成边界包 (28 Bytes 载荷，整除边界测试)");
        test_payload = new[28];
        for (int i = 0; i < 28; i++) test_payload[i] = i + 1; // 填充 1,2,3...28
                         
        send_valid_aligned_pkt(test_payload);
        repeat(5) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);

        // ---------------------------------------------------------
        // 你依然可以保留之前的那些烂包测试用来确认错误机制...
        // ---------------------------------------------------------
        $display("\n========================================================");
        $display(">>> TC6: 发送乱写的烂包 (预期 TUSER 报错！)");
        send_xgmii(8'h01, 64'hD555_5555_5555_55FB); 
        send_xgmii(8'h00, 64'h1111_2222_3333_4444); 
        send_xgmii(8'hF8, 64'h0707_0707_FD99_FFEE); 
        repeat(4) send_xgmii(8'hFF, 64'h0707_0707_0707_0707);

        $display("\n========================================================");
        $display(">>> 测试全部完成！");
        $finish;
    end

endmodule