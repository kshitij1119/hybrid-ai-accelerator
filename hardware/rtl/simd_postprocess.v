`timescale 1ns/1ps

module simd_postprocess (

    input wire [127:0] accumulator_in,
    input wire [127:0] bias_in,

    input wire [127:0] multiplier_in,
    input wire [23:0] shift_in,

    input wire [3:0] relu_enable,

    output reg [31:0] output_data

);

    function [7:0] process_lane;

        input signed [31:0] accumulator;
        input signed [31:0] bias;
        input signed [31:0] multiplier;
        input [5:0] right_shift;
        input relu;

        reg signed [31:0] biased;
        reg signed [63:0] product;

        reg [63:0] magnitude;
        reg [63:0] rounded_magnitude;

        reg signed [63:0] result;

        begin

            // Step 1: Bias addition.
            biased = accumulator + bias;

            // Step 2: Fixed-point multiplication.
            product = $signed(biased) * $signed(multiplier);

            // Step 3: Rounding ties away from zero.
            if (right_shift == 0) begin

                result = product;

            end else begin

                if (product < 0)
                    magnitude = -product;
                else
                    magnitude = product;

                rounded_magnitude =
                    (magnitude + (64'd1 << (right_shift - 1)))
                    >> right_shift;

                if (product < 0)
                    result = -$signed(rounded_magnitude);
                else
                    result = $signed(rounded_magnitude);

            end

            // Step 4: Optional ReLU.
            if (relu && result < 0)
                result = 0;

            // Step 5: INT8 saturation.
            if (result > 127)
                process_lane = 8'h7F;

            else if (result < -127)
                process_lane = 8'h81;

            else
                process_lane = result[7:0];

        end

    endfunction

    integer i;

    always @(*) begin

        output_data = 32'd0;

        for (i = 0; i < 4; i = i + 1) begin

            output_data[i*8 +: 8] = process_lane(

                $signed(accumulator_in[i*32 +: 32]),

                $signed(bias_in[i*32 +: 32]),

                $signed(multiplier_in[i*32 +: 32]),

                shift_in[i*6 +: 6],

                relu_enable[i]

            );

        end

    end

endmodule