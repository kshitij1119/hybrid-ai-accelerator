`timescale 1ns/1ps

module accumulator_buffer (

    input wire clk,
    input wire rst,

    // Write interface
    input wire wr_en,
    input wire wr_bank,
    input wire [3:0] wr_addr,
    input wire signed [31:0] wr_data,

    // Read interface
    input wire rd_en,
    input wire rd_bank,
    input wire [3:0] rd_addr,

    output reg signed [31:0] rd_data,
    output reg rd_valid

);

    // Two banks, sixteen INT32 entries each.
    reg signed [31:0] bank0 [0:15];
    reg signed [31:0] bank1 [0:15];

    always @(posedge clk) begin

        if (rst) begin

            rd_data <= 32'sd0;
            rd_valid <= 1'b0;

        end else begin

            // Write operation
            if (wr_en) begin

                if (!wr_bank)
                    bank0[wr_addr] <= wr_data;

                else
                    bank1[wr_addr] <= wr_data;

            end

            // Synchronous read operation
            if (rd_en) begin

                if (!rd_bank)
                    rd_data <= bank0[rd_addr];

                else
                    rd_data <= bank1[rd_addr];

                rd_valid <= 1'b1;

            end else begin

                rd_valid <= 1'b0;

            end

        end

    end

endmodule