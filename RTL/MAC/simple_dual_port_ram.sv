`timescale 1ns / 1ps

module simple_dual_port_ram #(
    parameter DATA_WIDTH = 74, 
    parameter ADDR_WIDTH = 12  
)(
    ///////////////
    // WRITE CLK //
    ///////////////
    input  wire logic                  clk_w,
    input  wire logic                  we,      
    input  wire logic [ADDR_WIDTH-1:0] addr_w, 
    input  wire logic [DATA_WIDTH-1:0] data_w, 
    
    //////////////
    // READ CLK //
    //////////////
    input  wire logic                  clk_r,
    input  wire logic [ADDR_WIDTH-1:0] addr_r,  
    output logic      [DATA_WIDTH-1:0] data_r   
);

    (* ram_style = "block" *) 
    logic [DATA_WIDTH-1:0] mem [0 : (1<<ADDR_WIDTH)-1];

    always_ff @(posedge clk_w) begin
        if (we) begin
            mem[addr_w] <= data_w;
        end
    end

    always_ff @(posedge clk_r) begin
        data_r <= mem[addr_r];
    end
endmodule