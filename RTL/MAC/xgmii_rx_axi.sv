`timescale 1ns / 1ps

module xgmii_rx_axi #
(
    parameter Data_Width   = 64,
    parameter Header_Width = 2
)
(
    /////////////////
    // CLK and RST //
    /////////////////
    input wire logic                      clk       ,
    input wire logic                      rst       ,

    ///////////////////
    // Xgmii Data Rx //
    ///////////////////    
    input wire logic [Data_Width-1:0]     xgmii_rx_data         ,
    input wire logic                      xgmii_rx_data_valid   ,
    input wire logic [Data_Width/8-1:0]   xgmii_rx_ctrl         ,
    
    ////////////////////
    // M_AXIS Data Rx //
    ////////////////////    
    output logic  [Data_Width-1:0]   m_axis_rx_tdata  ,
    output logic  [Data_Width/8-1:0] m_axis_rx_tkeep  ,
    output logic                     m_axis_rx_tvalid ,
    output logic                     m_axis_rx_tlast  ,
    output logic                     m_axis_rx_tuser  , // 1 = Error (Bad FCS or Framing)
     
    ////////////
    // Config //
    ////////////
    input wire logic [15:0] rx_max_pkt_len ,
    input wire logic        rx_enable   
);

    localparam [7:0] XGMII_START  = 8'hfb,
                     XGMII_TERM   = 8'hfd;

    typedef enum logic [2:0] {
        ST_IDLE            = 3'd0,
        ST_PAYLOAD_ALIGNED = 3'd1, // START 在 Byte 0
        ST_FLUSH_ALIGNED   = 3'd2, // 处理 Aligned 包的尾部残余
        ST_PREAMBLE_SWAP   = 3'd3, // START 在 Byte 4，暂存一半前导码
        ST_PAYLOAD_SWAP    = 3'd4, // 错位接收状态
        ST_FLUSH_SWAP      = 3'd5  // 处理 Swapped 包的尾部残余
    } state_t;

    state_t state_reg, state_next;

    logic [Data_Width-1:0]   m_axis_rx_tdata_reg  , m_axis_rx_tdata_next  ;
    logic [Data_Width/8-1:0] m_axis_rx_tkeep_reg  , m_axis_rx_tkeep_next  ;
    logic                    m_axis_rx_tvalid_reg , m_axis_rx_tvalid_next ;
    logic                    m_axis_rx_tlast_reg  , m_axis_rx_tlast_next  ;
    logic                    m_axis_rx_tuser_reg  , m_axis_rx_tuser_next  ;
    
    logic [Data_Width-1:0]   delay_data_reg  , delay_data_next  ;
    logic                    delay_valid_reg , delay_valid_next ;
    
    logic [31:0]             swap_data_reg   , swap_data_next   ;
    logic [3:0]              swap_ctrl_reg   , swap_ctrl_next   ;
    
    logic [2:0]              flush_bytes_reg , flush_bytes_next ;
    logic                    next_is_swap_reg, next_is_swap_next; // 专治极端背靠背

    assign m_axis_rx_tdata  = m_axis_rx_tdata_reg ;
    assign m_axis_rx_tkeep  = m_axis_rx_tkeep_reg ;
    assign m_axis_rx_tvalid = m_axis_rx_tvalid_reg;
    assign m_axis_rx_tlast  = m_axis_rx_tlast_reg ;
    assign m_axis_rx_tuser  = m_axis_rx_tuser_reg ;

    function automatic logic [3:0] get_keep_bytes(input logic [7:0] keep);
        case(keep)
            8'b0000_0001: return 4'd1;
            8'b0000_0011: return 4'd2;
            8'b0000_0111: return 4'd3;
            8'b0000_1111: return 4'd4;
            8'b0001_1111: return 4'd5;
            8'b0011_1111: return 4'd6;
            8'b0111_1111: return 4'd7;
            8'b1111_1111: return 4'd8;
            default:      return 4'd0;
        endcase
    endfunction
    
    logic [15:0] pkt_len_reg, pkt_len_next;
    logic [3:0]  current_keep_bytes;

    // state transfer
    always_ff @(posedge clk) begin
        if( rst || !rx_enable ) begin
            state_reg            <= ST_IDLE;
            m_axis_rx_tdata_reg  <= '0;
            m_axis_rx_tkeep_reg  <= '0;
            m_axis_rx_tvalid_reg <= '0;
            m_axis_rx_tlast_reg  <= '0;
            m_axis_rx_tuser_reg  <= '0;
            delay_data_reg       <= '0;
            delay_valid_reg      <= '0;
            swap_data_reg        <= '0;
            swap_ctrl_reg        <= '0;
            flush_bytes_reg      <= '0;
            next_is_swap_reg     <= '0;
            pkt_len_reg          <= '0;
        end else begin
            state_reg            <= state_next;
            m_axis_rx_tdata_reg  <= m_axis_rx_tdata_next;
            m_axis_rx_tkeep_reg  <= m_axis_rx_tkeep_next;
            m_axis_rx_tvalid_reg <= m_axis_rx_tvalid_next;
            m_axis_rx_tlast_reg  <= m_axis_rx_tlast_next;
            m_axis_rx_tuser_reg  <= m_axis_rx_tuser_next;
            delay_data_reg       <= delay_data_next;
            delay_valid_reg      <= delay_valid_next;
            swap_data_reg        <= swap_data_next;
            swap_ctrl_reg        <= swap_ctrl_next;
            flush_bytes_reg      <= flush_bytes_next;
            next_is_swap_reg     <= next_is_swap_next;
            
            if (m_axis_rx_tvalid_next) begin
                if (m_axis_rx_tlast_next) begin
                    pkt_len_reg <= '0;           
                end else begin
                    pkt_len_reg <= pkt_len_next; 
                end
            end
        end
    end

    // CRC
    logic [31:0] crc_reg, crc_next;
    logic        crc_is_good;
    localparam [31:0] CRC_NUMBER = 32'hDEBB20E3;
    
    mac_rx_crc32_comb u_crc_calc (
        .crc_in   (crc_reg),
        .data_in  (m_axis_rx_tdata_next), 
        .keep_in  (m_axis_rx_tkeep_next), 
        .crc_out  (crc_next)
    );

    // datapath
    logic [63:0] proc_data;    
    logic [7:0]  proc_ctrl;    
    always_comb begin
        state_next            = state_reg;
        delay_data_next       = delay_data_reg;
        delay_valid_next      = delay_valid_reg;
        swap_data_next        = swap_data_reg;
        swap_ctrl_next        = swap_ctrl_reg;
        flush_bytes_next      = flush_bytes_reg;
        next_is_swap_next     = next_is_swap_reg;
        
        m_axis_rx_tdata_next  = delay_data_reg;
        m_axis_rx_tkeep_next  = 8'h00;
        m_axis_rx_tvalid_next = 1'b0;
        m_axis_rx_tlast_next  = 1'b0;
        m_axis_rx_tuser_next  = 1'b0;

        if (state_reg == ST_PAYLOAD_SWAP || state_reg == ST_FLUSH_SWAP) begin
            proc_data = {xgmii_rx_data[31:0], swap_data_reg};
            proc_ctrl = {xgmii_rx_ctrl[3:0], swap_ctrl_reg};
        end else begin
            proc_data = xgmii_rx_data;
            proc_ctrl = xgmii_rx_ctrl;
        end

        if (xgmii_rx_data_valid) begin
            case (state_reg)
                ST_IDLE: begin
                    delay_valid_next = 1'b0;
                    if (xgmii_rx_ctrl[0] && xgmii_rx_data[7:0] == XGMII_START) begin
                        state_next = ST_PAYLOAD_ALIGNED;
                    end else if (xgmii_rx_ctrl[4] && xgmii_rx_data[39:32] == XGMII_START) begin
                        state_next = ST_PREAMBLE_SWAP;
                    end
                end

                ST_PAYLOAD_ALIGNED: begin
                    m_axis_rx_tvalid_next = delay_valid_reg;
                    m_axis_rx_tkeep_next  = 8'hFF;
                    delay_data_next  = proc_data;
                    delay_valid_next = 1'b1;

                    if (proc_ctrl != 0) begin
                        if (proc_ctrl[0] && proc_data[7:0] == XGMII_TERM) begin
                            m_axis_rx_tlast_next = 1'b1;
                            m_axis_rx_tkeep_next = 8'hFF; 
                            delay_valid_next     = 1'b0;
                            if (xgmii_rx_ctrl[4] && xgmii_rx_data[39:32] == XGMII_START) state_next = ST_PREAMBLE_SWAP;
                            else state_next = ST_IDLE;
                        end 
                        else begin
                            if      (proc_ctrl[1] && proc_data[15:8]  == XGMII_TERM) flush_bytes_next = 1;
                            else if (proc_ctrl[2] && proc_data[23:16] == XGMII_TERM) flush_bytes_next = 2;
                            else if (proc_ctrl[3] && proc_data[31:24] == XGMII_TERM) flush_bytes_next = 3;
                            else if (proc_ctrl[4] && proc_data[39:32] == XGMII_TERM) flush_bytes_next = 4;
                            else if (proc_ctrl[5] && proc_data[47:40] == XGMII_TERM) flush_bytes_next = 5;
                            else if (proc_ctrl[6] && proc_data[55:48] == XGMII_TERM) flush_bytes_next = 6;
                            else if (proc_ctrl[7] && proc_data[63:56] == XGMII_TERM) flush_bytes_next = 7;
                            else begin
                                m_axis_rx_tlast_next = 1'b1; m_axis_rx_tuser_next = 1'b1;
                                delay_valid_next = 1'b0; state_next = ST_IDLE;
                            end
                            
                            if (state_next != ST_IDLE) begin
                                state_next = ST_FLUSH_ALIGNED;
                                if (xgmii_rx_ctrl[4] && xgmii_rx_data[39:32] == XGMII_START) next_is_swap_next = 1'b1;
                                else next_is_swap_next = 1'b0;
                            end
                        end
                    end
                end

                ST_FLUSH_ALIGNED: begin
                    m_axis_rx_tvalid_next = 1'b1;
                    m_axis_rx_tlast_next  = 1'b1;
                    delay_valid_next      = 1'b0;
                    
                    case (flush_bytes_reg)
                        1: m_axis_rx_tkeep_next = 8'b0000_0001;
                        2: m_axis_rx_tkeep_next = 8'b0000_0011;
                        3: m_axis_rx_tkeep_next = 8'b0000_0111;
                        4: m_axis_rx_tkeep_next = 8'b0000_1111;
                        5: m_axis_rx_tkeep_next = 8'b0001_1111;
                        6: m_axis_rx_tkeep_next = 8'b0011_1111;
                        7: m_axis_rx_tkeep_next = 8'b0111_1111;
                    endcase

                    if (next_is_swap_reg) begin
                        swap_data_next = xgmii_rx_data[63:32];
                        swap_ctrl_next = xgmii_rx_ctrl[7:4];
                        state_next     = ST_PAYLOAD_SWAP;
                    end else begin
                        if (xgmii_rx_ctrl[0] && xgmii_rx_data[7:0] == XGMII_START) state_next = ST_PAYLOAD_ALIGNED;
                        else if (xgmii_rx_ctrl[4] && xgmii_rx_data[39:32] == XGMII_START) state_next = ST_PREAMBLE_SWAP;
                        else state_next = ST_IDLE;
                    end
                end

                ST_PREAMBLE_SWAP: begin
                    swap_data_next = xgmii_rx_data[63:32];
                    swap_ctrl_next = xgmii_rx_ctrl[7:4];
                    state_next     = ST_PAYLOAD_SWAP;
                end

                ST_PAYLOAD_SWAP: begin
                    m_axis_rx_tvalid_next = delay_valid_reg;
                    m_axis_rx_tkeep_next  = 8'hFF;
                    delay_data_next  = proc_data;
                    delay_valid_next = 1'b1;
                    
                    swap_data_next   = xgmii_rx_data[63:32];
                    swap_ctrl_next   = xgmii_rx_ctrl[7:4];

                    if (proc_ctrl != 0) begin
                        if (proc_ctrl[0] && proc_data[7:0] == XGMII_TERM) begin
                            m_axis_rx_tlast_next = 1'b1;
                            m_axis_rx_tkeep_next = 8'hFF; 
                            delay_valid_next     = 1'b0;
                            if (xgmii_rx_ctrl[0] && xgmii_rx_data[7:0] == XGMII_START) state_next = ST_PAYLOAD_ALIGNED;
                            else if (xgmii_rx_ctrl[4] && xgmii_rx_data[39:32] == XGMII_START) state_next = ST_PREAMBLE_SWAP;
                            else state_next = ST_IDLE;
                        end 
                        else begin
                            if      (proc_ctrl[1] && proc_data[15:8]  == XGMII_TERM) flush_bytes_next = 1;
                            else if (proc_ctrl[2] && proc_data[23:16] == XGMII_TERM) flush_bytes_next = 2;
                            else if (proc_ctrl[3] && proc_data[31:24] == XGMII_TERM) flush_bytes_next = 3;
                            else if (proc_ctrl[4] && proc_data[39:32] == XGMII_TERM) flush_bytes_next = 4;
                            else if (proc_ctrl[5] && proc_data[47:40] == XGMII_TERM) flush_bytes_next = 5;
                            else if (proc_ctrl[6] && proc_data[55:48] == XGMII_TERM) flush_bytes_next = 6;
                            else if (proc_ctrl[7] && proc_data[63:56] == XGMII_TERM) flush_bytes_next = 7;
                            else begin
                                m_axis_rx_tlast_next = 1'b1; m_axis_rx_tuser_next = 1'b1;
                                delay_valid_next = 1'b0; state_next = ST_IDLE;
                            end
                            
                            if (state_next != ST_IDLE) begin
                                state_next = ST_FLUSH_SWAP;
                                if (xgmii_rx_ctrl[4] && xgmii_rx_data[39:32] == XGMII_START) next_is_swap_next = 1'b1;
                                else next_is_swap_next = 1'b0;
                            end
                        end
                    end
                end

                ST_FLUSH_SWAP: begin
                    m_axis_rx_tvalid_next = 1'b1;
                    m_axis_rx_tlast_next  = 1'b1;
                    delay_valid_next      = 1'b0;
                    
                    case (flush_bytes_reg)
                        1: m_axis_rx_tkeep_next = 8'b0000_0001;
                        2: m_axis_rx_tkeep_next = 8'b0000_0011;
                        3: m_axis_rx_tkeep_next = 8'b0000_0111;
                        4: m_axis_rx_tkeep_next = 8'b0000_1111;
                        5: m_axis_rx_tkeep_next = 8'b0001_1111;
                        6: m_axis_rx_tkeep_next = 8'b0011_1111;
                        7: m_axis_rx_tkeep_next = 8'b0111_1111;
                    endcase

                    if (next_is_swap_reg) begin
                        swap_data_next = xgmii_rx_data[63:32];
                        swap_ctrl_next = xgmii_rx_ctrl[7:4];
                        state_next     = ST_PAYLOAD_SWAP;
                    end else begin
                        if (xgmii_rx_ctrl[0] && xgmii_rx_data[7:0] == XGMII_START) state_next = ST_PAYLOAD_ALIGNED;
                        else if (xgmii_rx_ctrl[4] && xgmii_rx_data[39:32] == XGMII_START) state_next = ST_PREAMBLE_SWAP;
                        else state_next = ST_IDLE;
                    end
                end
            endcase
        end else begin
            m_axis_rx_tvalid_next = 1'b0;
        end
        
        current_keep_bytes = get_keep_bytes(m_axis_rx_tkeep_next);
        if (m_axis_rx_tvalid_next) begin
            if (pkt_len_reg + current_keep_bytes < 16'hFFFF) begin
                pkt_len_next = pkt_len_reg + current_keep_bytes;
            end else begin
                pkt_len_next = 16'hFFFF; 
            end
        end else begin
            pkt_len_next = pkt_len_reg;
        end
        
        crc_is_good = (crc_next == CRC_NUMBER);
        if (m_axis_rx_tvalid_next && m_axis_rx_tlast_next) begin
            if (!crc_is_good || (pkt_len_next > rx_max_pkt_len)) begin
                m_axis_rx_tuser_next = 1'b1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if( rst || !rx_enable ) begin
            crc_reg <= 32'hFFFFFFFF;
        end else begin
            if (m_axis_rx_tvalid_next) begin
                if (m_axis_rx_tlast_next) begin
                    crc_reg <= 32'hFFFFFFFF; 
                end else begin
                    crc_reg <= crc_next;
                end
            end
        end
    end

endmodule