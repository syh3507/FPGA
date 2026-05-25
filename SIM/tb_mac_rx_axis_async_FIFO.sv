`timescale 1ns / 1ps

module tb_mac_rx_axis_async_FIFO();

    // --- 接口声明 ---
    logic        clkw = 0;
    logic        rstw = 1;
    logic [63:0] s_axis_tdata = 0;
    logic [7:0]  s_axis_tkeep = 0;
    logic        s_axis_tvalid = 0;
    logic        s_axis_tlast = 0;
    logic        s_axis_tuser = 0;

    logic        clkr = 0;
    logic        rstr = 1;
    logic [63:0] m_axis_tdata;
    logic [7:0]  m_axis_tkeep;
    logic        m_axis_tvalid;
    logic        m_axis_tlast;
    logic        m_axis_tuser;
    logic        m_axis_tready = 0;

    // --- 实例化待测模块 (DUT) ---
    mac_rx_axis_async_FIFO #(
        .Data_Width(64),
        .Addr_Width(12) // 深度 4096 拍，足够容纳多个 1518 字节的以太网帧
    ) dut (
        .clkw(clkw), .rstw(rstw),
        .s_axis_rx_tdata(s_axis_tdata), .s_axis_rx_tkeep(s_axis_tkeep),
        .s_axis_rx_tvalid(s_axis_tvalid), .s_axis_rx_tlast(s_axis_tlast), .s_axis_rx_tuser(s_axis_tuser),
        
        .clkr(clkr), .rstr(rstr),
        .m_axis_rx_tdata(m_axis_tdata), .m_axis_rx_tkeep(m_axis_tkeep),
        .m_axis_rx_tvalid(m_axis_tvalid), .m_axis_rx_tlast(m_axis_tlast), .m_axis_rx_tuser(m_axis_tuser),
        .m_axis_rx_tready(m_axis_tready)
    );

    // --- 时钟生成 ---
    // 写时钟: 156.25MHz (周期 6.4ns) - 代表 10G 物理层时钟
    always #3.2 clkw = ~clkw;
    // 读时钟: 200MHz (周期 5ns) - 代表用户应用层时钟
    always #2.5 clkr = ~clkr;

    // =========================================================
    // 基础发送 Task
    // =========================================================
    task send_beat(input [63:0] data, input [7:0] keep, input last, input user);
        @(posedge clkw);
        #0.1;
        s_axis_tvalid = 1'b1;
        s_axis_tdata  = data;
        s_axis_tkeep  = keep;
        s_axis_tlast  = last;
        s_axis_tuser  = user;
    endtask

    task send_idle(input int cycles);
        repeat(cycles) begin
            @(posedge clkw);
            #0.1;
            s_axis_tvalid = 1'b0;
        end
    endtask

    // =========================================================
    // 高级发包引擎：自动生成任意长度的逼真以太网帧
    // =========================================================
    task send_eth_packet(input int length_bytes, input bit force_error);
        byte pkt[];
        int num_beats;
        int remain_bytes;
        logic [63:0] tdata;
        logic [7:0]  tkeep;

        // 1. 构建真实的包内容
        pkt = new[length_bytes];
        for (int i=0; i<6; i++) pkt[i] = 8'hFF;       // 目的 MAC (广播)
        for (int i=6; i<12; i++) pkt[i] = 8'hAA + i;  // 源 MAC (伪造)
        if (length_bytes >= 14) begin
            pkt[12] = 8'h08; pkt[13] = 8'h00;         // EtherType: IPv4
        end
        // 填充 Payload，用递增序列方便观察
        for (int i=14; i<length_bytes; i++) pkt[i] = i[7:0]; 

        // 2. 计算需要发送的拍数
        num_beats = length_bytes / 8;
        remain_bytes = length_bytes % 8;

        // 3. 循环发送完整的 8 字节数据拍
        for (int i=0; i<num_beats; i++) begin
            for (int j=0; j<8; j++) tdata[j*8 +: 8] = pkt[i*8 + j];
            tkeep = 8'hFF;
            
            // 如果刚好整除，这拍就是最后一拍
            if (i == num_beats - 1 && remain_bytes == 0) begin
                send_beat(tdata, tkeep, 1'b1, force_error);
            end else begin
                send_beat(tdata, tkeep, 1'b0, 1'b0);
            end
        end

        // 4. 发送尾部不对齐的残片
        if (remain_bytes > 0) begin
            tdata = 64'h0;
            tkeep = 8'h0;
            for (int i=0; i<remain_bytes; i++) begin
                tdata[i*8 +: 8] = pkt[num_beats*8 + i];
                tkeep[i] = 1'b1;
            end
            send_beat(tdata, tkeep, 1'b1, force_error); // 这是最后一拍
        end
    endtask

    // =========================================================
    // 读端 Monitor：自动统计长度与验证
    // =========================================================
    int rx_pkt_count = 0;
    int current_rx_len = 0;
    
    // 统计 tkeep 里有多少个 1
    function int count_keep(input [7:0] keep);
        int cnt = 0;
        for(int i=0; i<8; i++) if(keep[i]) cnt++;
        return cnt;
    endfunction

    always @(posedge clkr) begin
        if (m_axis_tvalid && m_axis_tready) begin
            current_rx_len += count_keep(m_axis_tkeep);
            
            if (m_axis_tlast) begin
                rx_pkt_count++;
                $display("[%0t] ? READ DOMAIN: 成功接收第 %0d 个包！总长度 = %0d Bytes", 
                         $time, rx_pkt_count, current_rx_len);
                current_rx_len = 0; // 重置计数器迎接下一个包
            end
        end
    end

    // =========================================================
    // 随机反压线程 (模拟下游 TCP 协议栈拥堵)
    // =========================================================
    logic enable_random_stall = 0;
    always @(posedge clkr) begin
        if (enable_random_stall) begin
            // 产生 50% 概率的随时拥堵，疯狂折磨 Skid Buffer
            m_axis_tready <= $urandom_range(0, 1);
        end else begin
            m_axis_tready <= 1'b1;
        end
    end

    // =========================================================
    // 主测试流程
    // =========================================================
    initial begin
        // --- 初始化复位 ---
        $display("\n========================================================");
        $display(">>> 系统复位中...");
        #20;
        rstw = 0; rstr = 0;
        #100;

        // --- TC1: 标准 64 字节最小以太网帧 ---
        $display("\n========================================================");
        $display(">>> TC1: 发送 64 Bytes 最小以太网包 (无拥堵)");
        send_eth_packet(64, 0); // 长度 64，错误标志 0
        send_idle(10);          // 等待包传输完毕
        #200;

        // --- TC2: 1518 字节 MTU 巨型帧 ---
        $display("\n========================================================");
        $display(">>> TC2: 发送 1518 Bytes 真实 MTU 满载以太网包 (需要 190 拍写入)");
        send_eth_packet(1518, 0);
        send_idle(10);
        #1000; // 长包跨域需要更多时间

        // --- TC3: 发送 1000 字节的烂包 ---
        $display("\n========================================================");
        $display(">>> TC3: 发送 1000 Bytes 的带错包 (TUSER=1, 预期被完美回滚销毁)");
        send_eth_packet(1000, 1); // 错误标志 1
        send_idle(10);
        #500; // 等待，验证读端绝对不会有任何输出

        // --- TC4: 背靠背满血输出测试 ---
        $display("\n========================================================");
        $display(">>> TC4: 背靠背连发 3 个中等包，仅间隔 1 拍 IDLE");
        send_eth_packet(128, 0);
        send_idle(1); // 极短的 1 拍间隔
        send_eth_packet(256, 0);
        send_idle(1);
        send_eth_packet(512, 0);
        send_idle(10);
        #1000;

        // --- TC5: 极限反压与拥堵测试 ---
        $display("\n========================================================");
        $display(">>> TC5: 开启读端随机反压，同时发送一个 1518 Bytes 的 MTU 帧");
        enable_random_stall = 1; // 让下游 TCP 协议栈疯狂抖动
        send_eth_packet(1518, 0);
        send_idle(10);
        
        #5000; // 由于下游抖动，读出 1518 字节需要花费两倍以上的时间
        enable_random_stall = 0;
        m_axis_tready = 1;
        #500;

        // --- 结果核对 ---
        $display("\n========================================================");
        $display(">>> 测试结束！");
        $display(">>> 预期接收包数: 6 个 (TC1(1) + TC2(1) + TC4(3) + TC5(1))");
        $display(">>> 实际接收包数: %0d 个", rx_pkt_count);
        
        if (rx_pkt_count == 6) 
            $display(">>> ? 完美！你的 FIFO 成功扛住了 10G 网络的真实流量轰炸！");
        else                
            $display(">>> ? 丢包或异常，请检查波形！");
            
        $finish;
    end

endmodule