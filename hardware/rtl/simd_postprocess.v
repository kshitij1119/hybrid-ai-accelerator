`timescale 1ns/1ps

// ============================================================
// COMBINATIONAL SIMD REFERENCE
// ============================================================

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
            biased = accumulator + bias;
            product = $signed(biased) * $signed(multiplier);

            if (right_shift == 0) begin
                result = product;
            end else begin

                if (product < 0)
                    magnitude = -product;
                else
                    magnitude = product;

                rounded_magnitude =
                    (magnitude +
                    (64'd1 << (right_shift - 1)))
                    >> right_shift;

                if (product < 0)
                    result = -$signed(rounded_magnitude);
                else
                    result = $signed(rounded_magnitude);
            end

            if (relu && result < 0)
                result = 0;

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


// ============================================================
// SEVEN-STAGE PIPELINED SIMD POSTPROCESSOR
// ============================================================

module simd_postprocess_pipeline (
    input wire clk,
    input wire rst,

    input wire in_valid,

    input wire [127:0] accumulator_in,
    input wire [127:0] bias_in,
    input wire [127:0] multiplier_in,
    input wire [23:0] shift_in,
    input wire [3:0] relu_enable,

    output reg out_valid,
    output reg [31:0] output_data
);

    // ========================================================
    // VALID PIPELINE
    // ========================================================

    reg valid_s1;
    reg valid_s2a;
    reg valid_s2;
    reg valid_s3;
    reg valid_s4;
    reg valid_s5;
    reg valid_s6;

    // ========================================================
    // STAGE 1: BIAS ADDITION
    // ========================================================

    reg signed [31:0] biased_s1 [0:3];
    reg signed [31:0] multiplier_s1 [0:3];

    reg [5:0] shift_s1 [0:3];
    reg relu_s1 [0:3];

    // ========================================================
    // STAGE 2: SIGNED MULTIPLICATION (2-STAGE DSP MREG + PREG)
    // ========================================================

    reg signed [63:0] product_mreg_s2 [0:3];
    reg [5:0] shift_s2a [0:3];
    reg relu_s2a [0:3];

    reg signed [63:0] product_s2 [0:3];

    reg [5:0] shift_s2 [0:3];
    reg relu_s2 [0:3];

    // ========================================================
    // STAGE 3: ABSOLUTE VALUE
    // ========================================================

    reg [63:0] magnitude_s3 [0:3];
    reg negative_s3 [0:3];

    reg [5:0] shift_s3 [0:3];
    reg relu_s3 [0:3];

    // ========================================================
    // STAGE 4: ROUNDING BIAS ADDITION
    // ========================================================

    reg [63:0] rounded_magnitude_s4 [0:3];

    reg negative_s4 [0:3];
    reg [5:0] shift_s4 [0:3];
    reg relu_s4 [0:3];

    // ========================================================
    // STAGE 5: VARIABLE RIGHT SHIFT
    // ========================================================

    reg [63:0] shifted_magnitude_s5 [0:3];

    reg negative_s5 [0:3];
    reg relu_s5 [0:3];

    // ========================================================
    // STAGE 6: SIGN RESTORATION
    // ========================================================

    reg signed [63:0] signed_result_s6 [0:3];

    reg relu_s6 [0:3];

    // ========================================================
    // STAGE 7: RELU AND SATURATION
    // ========================================================

    function [7:0] saturate;
        input signed [63:0] value;
        input relu;

        reg signed [63:0] result;

        begin
            result = value;

            if (relu && result < 0)
                result = 0;

            if (result > 127)
                saturate = 8'h7F;
            else if (result < -127)
                saturate = 8'h81;
            else
                saturate = result[7:0];
        end
    endfunction

    integer i;

    // ========================================================
    // PIPELINE IMPLEMENTATION
    // ========================================================

    always @(posedge clk) begin

        if (rst) begin

            valid_s1 <= 0;
            valid_s2a <= 0;
            valid_s2 <= 0;
            valid_s3 <= 0;
            valid_s4 <= 0;
            valid_s5 <= 0;
            valid_s6 <= 0;

            out_valid <= 0;
            output_data <= 0;

            for (i = 0; i < 4; i = i + 1) begin

                biased_s1[i] <= 0;
                multiplier_s1[i] <= 0;
                shift_s1[i] <= 0;
                relu_s1[i] <= 0;

                product_mreg_s2[i] <= 0;
                shift_s2a[i] <= 0;
                relu_s2a[i] <= 0;

                product_s2[i] <= 0;
                shift_s2[i] <= 0;
                relu_s2[i] <= 0;

                magnitude_s3[i] <= 0;
                negative_s3[i] <= 0;
                shift_s3[i] <= 0;
                relu_s3[i] <= 0;

                rounded_magnitude_s4[i] <= 0;
                negative_s4[i] <= 0;
                shift_s4[i] <= 0;
                relu_s4[i] <= 0;

                shifted_magnitude_s5[i] <= 0;
                negative_s5[i] <= 0;
                relu_s5[i] <= 0;

                signed_result_s6[i] <= 0;
                relu_s6[i] <= 0;

            end

        end else begin

            // ------------------------------------------------
            // VALID PROPAGATION
            // ------------------------------------------------

            valid_s1 <= in_valid;
            valid_s2a <= valid_s1;
            valid_s2 <= valid_s2a;
            valid_s3 <= valid_s2;
            valid_s4 <= valid_s3;
            valid_s5 <= valid_s4;
            valid_s6 <= valid_s5;

            out_valid <= valid_s6;

            // =================================================
            // STAGE 1: BIAS ADDITION
            // =================================================

            if (in_valid) begin

                for (i = 0; i < 4; i = i + 1) begin

                    biased_s1[i] <=
                        $signed(accumulator_in[i*32 +: 32]) +
                        $signed(bias_in[i*32 +: 32]);

                    multiplier_s1[i] <=
                        $signed(multiplier_in[i*32 +: 32]);

                    shift_s1[i] <= shift_in[i*6 +: 6];
                    relu_s1[i] <= relu_enable[i];

                end

            end

            // =================================================
            // STAGE 2A: SIGNED MULTIPLICATION (DSP MREG STAGE)
            // =================================================

            for (i = 0; i < 4; i = i + 1) begin

                product_mreg_s2[i] <=
                    $signed({{32{biased_s1[i][31]}},
                              biased_s1[i]}) *
                    $signed({{32{multiplier_s1[i][31]}},
                              multiplier_s1[i]});

                shift_s2a[i] <= shift_s1[i];
                relu_s2a[i] <= relu_s1[i];

            end

            // =================================================
            // STAGE 2B: MULTIPLY OUTPUT PIPELINE (DSP PREG STAGE)
            // =================================================

            for (i = 0; i < 4; i = i + 1) begin

                product_s2[i] <= product_mreg_s2[i];
                shift_s2[i] <= shift_s2a[i];
                relu_s2[i] <= relu_s2a[i];

            end

            // =================================================
            // STAGE 3: ABSOLUTE VALUE AND SIGN EXTRACTION
            // =================================================

            if (valid_s2) begin

                for (i = 0; i < 4; i = i + 1) begin

                    negative_s3[i] <= product_s2[i][63];

                    if (product_s2[i][63])
                        magnitude_s3[i] <= -product_s2[i];
                    else
                        magnitude_s3[i] <= product_s2[i];

                    shift_s3[i] <= shift_s2[i];
                    relu_s3[i] <= relu_s2[i];

                end

            end

            // =================================================
            // STAGE 4: ROUNDING BIAS ADDITION
            // =================================================

            if (valid_s3) begin

                for (i = 0; i < 4; i = i + 1) begin

                    if (shift_s3[i] == 0) begin

                        rounded_magnitude_s4[i] <=
                            magnitude_s3[i];

                    end else begin

                        rounded_magnitude_s4[i] <=
                            magnitude_s3[i] +
                            (64'd1 << (shift_s3[i] - 1));

                    end

                    negative_s4[i] <= negative_s3[i];
                    shift_s4[i] <= shift_s3[i];
                    relu_s4[i] <= relu_s3[i];

                end

            end

            // =================================================
            // STAGE 5: VARIABLE RIGHT SHIFT
            // =================================================

            if (valid_s4) begin

                for (i = 0; i < 4; i = i + 1) begin

                    if (shift_s4[i] == 0)
                        shifted_magnitude_s5[i] <=
                            rounded_magnitude_s4[i];
                    else
                        shifted_magnitude_s5[i] <=
                            rounded_magnitude_s4[i] >> shift_s4[i];

                    negative_s5[i] <= negative_s4[i];
                    relu_s5[i] <= relu_s4[i];

                end

            end

            // =================================================
            // STAGE 6: SIGN RESTORATION
            // =================================================

            if (valid_s5) begin

                for (i = 0; i < 4; i = i + 1) begin

                    if (negative_s5[i])
                        signed_result_s6[i] <=
                            -$signed(shifted_magnitude_s5[i]);
                    else
                        signed_result_s6[i] <=
                            $signed(shifted_magnitude_s5[i]);

                    relu_s6[i] <= relu_s5[i];

                end

            end

            // =================================================
            // STAGE 7: RELU AND SATURATION
            // =================================================

            if (valid_s6) begin

                for (i = 0; i < 4; i = i + 1) begin

                    output_data[i*8 +: 8] <=
                        saturate(
                            signed_result_s6[i],
                            relu_s6[i]
                        );

                end

            end

        end

    end

endmodule