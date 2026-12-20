`timescale 1ns/1ps

module mac_pe (

    input wire clk,
    input wire rst,

    // Accumulator controls
    input wire acc_clear,
    input wire bias_load,

    // Weight controls
    input wire weight_load,
    input wire weight_commit,

    // MAC control
    input wire mac_en,

    // Inputs
    input wire signed [7:0] activation,
    input wire signed [7:0] weight_in,
    input wire signed [31:0] bias,

    // Weight registers
    output reg signed [7:0] weight_active,
    output reg signed [7:0] weight_shadow,

    // Outputs
    output reg signed [31:0] accumulator,
    output reg valid_out

);

    // Signed multiplication
    wire signed [15:0] product;

    // Sign-extended product
    wire signed [31:0] product_extended;

    assign product = activation * weight_active;

    assign product_extended = {
        {16{product[15]}},
        product
    };

    // Sequential operation
    always @(posedge clk) begin

        if (rst) begin

            accumulator <= 32'sd0;
            weight_active <= 8'sd0;
            weight_shadow <= 8'sd0;
            valid_out <= 1'b0;

        end

        else if (acc_clear) begin

            accumulator <= 32'sd0;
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

        else if (bias_load) begin

            accumulator <= bias;
            valid_out <= 1'b0;

        end

        else if (mac_en) begin

            accumulator <= accumulator + product_extended;
            valid_out <= 1'b1;

        end

        else begin

            valid_out <= 1'b0;

        end

    end

endmodule
