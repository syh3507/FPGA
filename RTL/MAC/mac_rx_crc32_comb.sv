`timescale 1ns / 1ps

module mac_rx_crc32_comb (
    input  logic [31:0] crc_in,
    input  logic [63:0] data_in,
    input  logic [7:0]  keep_in,
    output logic [31:0] crc_out
);

    logic [31:0] crc_temp;
    int          valid_bits;

    always_comb begin
        case (keep_in)
            8'b0000_0001: valid_bits = 8;
            8'b0000_0011: valid_bits = 16;
            8'b0000_0111: valid_bits = 24;
            8'b0000_1111: valid_bits = 32;
            8'b0001_1111: valid_bits = 40;
            8'b0011_1111: valid_bits = 48;
            8'b0111_1111: valid_bits = 56;
            8'b1111_1111: valid_bits = 64;
            default:      valid_bits = 0; 
        endcase
    end

    always_comb begin
        crc_temp = crc_in;
        
        for (int i = 0; i < 64; i++) begin
            if (i < valid_bits) begin
                if (crc_temp[0] ^ data_in[i]) begin
                    crc_temp = (crc_temp >> 1) ^ 32'hEDB88320;
                end else begin
                    crc_temp = (crc_temp >> 1);
                end
            end
        end
        crc_out = crc_temp;
    end

endmodule