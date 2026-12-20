`timescale 1ns/1ps

module systolic_pe (
    input wire clk,
    input wire rst,

    // Weight configuration
    input wire weight_load,
    input wire weight_commit,
    input wire signed [7:0] weight_in,

    // Activation and partial sum inputs
    input wire signed [7:0] activation_in,
    input wire signed [31:0] psum_in,
    input wire valid_in,

    // Partial sum outputs
    output reg signed [31:0] psum_out,
    output reg valid_out,

    // Weight visibility for verification
    output reg signed [7:0] weight_active,
    output reg signed [7:0] weight_shadow
);

    // Signed INT8 x INT8 = signed INT16
    wire signed [15:0] product;

    // Extend product to INT32
    wire signed [31:0] product_extended;

    // Next partial sum
    wire signed [31:0] psum_next;

    assign product = activation_in * weight_active;

    assign product_extended =
        {{16{product[15]}}, product};

    assign psum_next = psum_in + product_extended;

    always @(posedge clk) begin

        if (rst) begin

            weight_active <= 8'sd0;
            weight_shadow <= 8'sd0;

            psum_out <= 32'sd0;
            valid_out <= 1'b0;

        end

        else if (weight_load) begin

            weight_shadow <= weight_in;
            valid_out <= 1'b0;

        end

        else if (weight_commit) begin

            weight_active <= weight_shadow;
            valid_out <= 1'b0;

        end

        else if (valid_in) begin

            psum_out <= psum_next;
            valid_out <= 1'b1;

        end

        else begin

            valid_out <= 1'b0;

        end

    end

endmodule
