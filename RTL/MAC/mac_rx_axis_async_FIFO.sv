`timescale 1ns / 1ps

module mac_rx_axis_async_FIFO#(
    parameter Data_Width = 64,
    parameter Addr_Width = 12  
)
(
    ///////////////////////
    // WRITE CLK and RST //
    ///////////////////////
    input wire logic                      clkw       ,   // CDC 156.25MHz
    input wire logic                      rstw       ,
    ////////////////////
    // S_AXIS Data Rx //
    ////////////////////    
    input wire logic  [Data_Width-1:0]   s_axis_rx_tdata  ,
    input wire logic  [Data_Width/8-1:0] s_axis_rx_tkeep  ,
    input wire logic                     s_axis_rx_tvalid ,
    input wire logic                     s_axis_rx_tlast  ,
    input wire logic                     s_axis_rx_tuser  , // 1 = Error (Bad FCS or Framing)

    //////////////////////
    // READ CLK and RST //
    //////////////////////
    input wire logic                      clkr       ,   // user 200MHz
    input wire logic                      rstr       ,
    ////////////////////
    // M_AXIS Data Tx //
    ////////////////////    
    output logic  [Data_Width-1:0]   m_axis_rx_tdata  ,
    output logic  [Data_Width/8-1:0] m_axis_rx_tkeep  ,
    output logic                     m_axis_rx_tvalid ,
    output logic                     m_axis_rx_tlast  ,
    output logic                     m_axis_rx_tuser  ,
    input wire logic                 m_axis_rx_tready
);
    // inst ram
    logic [Addr_Width-1:0] addr_w; 
    logic [73:0] data_w; 
    logic [Addr_Width-1:0] addr_r;
    logic [73:0] data_r;
    logic                  we;
    
    simple_dual_port_ram #(
        .DATA_WIDTH ( 74 ),
        .ADDR_WIDTH ( 12 )
    ) simple_dual_port_ram_inst (
        .clk_w   ( clkw  ),
        .we      ( we     ),
        .addr_w  ( addr_w ),
        .data_w  ( data_w ),
        .clk_r   ( clkr  ),
        .addr_r  ( addr_r ),
        .data_r  ( data_r )
    );
    
    ////////////////
    // FIFO logic //
    ////////////////
    logic [Addr_Width:0] w_ptr;               // CDC clk domain
    logic [Addr_Width:0] w_commit_ptr;        // CDC clk domain
    logic [Addr_Width:0] w_commit_ptr_gray;   // CDC clk domain
    logic [Addr_Width:0] r_ptr_gray_sync;     // CDC clk domain
    logic [Addr_Width:0] r_ptr_sync;          // CDC clk domain
    
    logic [Addr_Width:0] r_ptr;                   // user clk domain
    logic [Addr_Width:0] r_ptr_gray;              // user clk domain
    logic [Addr_Width:0] w_commit_ptr_gray_sync;  // user clk domain
    logic [Addr_Width:0] w_commit_ptr_sync;       // user clk domain
    
    logic [Addr_Width:0] r_ptr_sync_gray_pre0;
    logic [Addr_Width:0] w_commit_ptr_sync_gray_pre0;
    
    logic full;
    logic empty;
    
    assign empty = (r_ptr == w_commit_ptr_sync);
    assign full = (w_ptr[Addr_Width] != r_ptr_sync[Addr_Width]) && 
                  (w_ptr[Addr_Width-1:0] == r_ptr_sync[Addr_Width-1:0]);
                  
    always_ff @(posedge clkw) begin
        if (rstw) w_commit_ptr_gray <= '0;
        else      w_commit_ptr_gray <= bin_to_gray(w_commit_ptr);
    end
    
    always_ff @(posedge clkr) begin
        if (rstr) r_ptr_gray <= '0;
        else      r_ptr_gray <= bin_to_gray(r_ptr);
    end 
    
    // sync action
    always_ff @( posedge clkr ) begin
        if( rstr ) begin
            w_commit_ptr_sync_gray_pre0 <= 0;
            w_commit_ptr_gray_sync      <= 0;
        end else begin
            w_commit_ptr_sync_gray_pre0 <= w_commit_ptr_gray;
            w_commit_ptr_gray_sync      <= w_commit_ptr_sync_gray_pre0; 
        end
    end
    assign w_commit_ptr_sync = gray_to_bin(w_commit_ptr_gray_sync);
    
    always_ff @( posedge clkw ) begin
        if( rstw ) begin
            r_ptr_sync_gray_pre0 <= 0;
            r_ptr_gray_sync      <= 0;
        end else begin
            r_ptr_sync_gray_pre0 <= r_ptr_gray;
            r_ptr_gray_sync     <= r_ptr_sync_gray_pre0; 
        end
    end
    assign r_ptr_sync = gray_to_bin(r_ptr_gray_sync);
    
    // FIFO RAM WRITE
    logic [73:0] data_w_in;
    assign data_w_in = { s_axis_rx_tuser, s_axis_rx_tlast, s_axis_rx_tkeep, s_axis_rx_tdata };
    
    always_ff @(posedge clkw) begin
        if( rstw ) begin
            we <= 0;
            w_ptr <= 0;
            w_commit_ptr <= 0;
        end else begin
            if( s_axis_rx_tvalid && !full ) begin
                if( !s_axis_rx_tlast ) begin
                    data_w <= data_w_in;
                    we     <= 1;
                    addr_w <= w_ptr[Addr_Width-1:0];
                    w_ptr  <= w_ptr + 1; 
                end else begin
                    if( s_axis_rx_tuser ) begin
                        we    <= 0;
                        w_ptr <= w_commit_ptr;
                    end else begin
                        data_w <= data_w_in;
                        we     <= 1;
                        addr_w <= w_ptr[Addr_Width-1:0];
                        w_ptr  <= w_ptr + 1; 
                        w_commit_ptr <= w_ptr + 1;
                    end
                end
            end else begin
                we <= 0;
            end                
        end                       
    end                           
    
    // FIFO RAM READ
    logic [73:0] out_reg;
    logic        out_valid;
    logic [73:0] skid_reg;
    logic        skid_valid;
    logic        data_r_valid; 
    logic        fetch_en;     
    
    assign addr_r = r_ptr[Addr_Width-1:0];
    
    assign fetch_en = ~empty && (!out_valid || !skid_valid || m_axis_rx_tready);

    always_ff @(posedge clkr) begin
        if (rstr) begin
            r_ptr <= 0;
            data_r_valid <= 0;
        end else begin
            if (fetch_en) r_ptr <= r_ptr + 1;
            data_r_valid <= fetch_en; 
        end
    end
    
    always_ff @(posedge clkr) begin
        if( rstr ) begin
            out_valid  <= 0;
            skid_valid <= 0;
            out_reg    <= '0;
            skid_reg   <= '0;
        end else begin
            if (m_axis_rx_tready || !out_valid) begin
                if (skid_valid) begin
                    out_reg    <= skid_reg;
                    out_valid  <= 1;
                    if (data_r_valid) begin
                        skid_reg   <= data_r;
                        skid_valid <= 1;
                    end else begin
                        skid_valid <= 0;
                    end
                end else if (data_r_valid) begin
                    out_reg    <= data_r;
                    out_valid  <= 1;
                    skid_valid <= 0;
                end else begin
                    out_valid  <= 0;
                end
            end 
            else if (!skid_valid && data_r_valid) begin
                skid_reg   <= data_r;
                skid_valid <= 1;
            end
        end
    end
    
    assign m_axis_rx_tvalid = out_valid;
    assign {m_axis_rx_tuser, m_axis_rx_tlast, m_axis_rx_tkeep, m_axis_rx_tdata} = out_reg;
    
    // bin to gray
    function automatic logic [Addr_Width:0] bin_to_gray (input logic [Addr_Width:0] bin_val);
        return bin_val ^ (bin_val >> 1);
    endfunction
    
    // gray to bin
    function automatic logic [Addr_Width:0] gray_to_bin (input logic [Addr_Width:0] gray_val);
        logic [Addr_Width:0] bin_val;
        bin_val[Addr_Width] = gray_val[Addr_Width];
        for (int i = Addr_Width-1; i >= 0; i--) begin
            bin_val[i] = bin_val[i+1] ^ gray_val[i];
        end
        return bin_val;
    endfunction

endmodule
