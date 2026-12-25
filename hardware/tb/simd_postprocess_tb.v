`timescale 1ns/1ps

module simd_postprocess_tb;

    reg [127:0] accumulator_in;
    reg [127:0] bias_in;

    reg [127:0] multiplier_in;
    reg [23:0] shift_in;

    reg [3:0] relu_enable;

    wire [31:0] output_data;

    simd_postprocess dut (

        .accumulator_in(accumulator_in),
        .bias_in(bias_in),

        .multiplier_in(multiplier_in),
        .shift_in(shift_in),

        .relu_enable(relu_enable),

        .output_data(output_data)

    );

    task check_output;

        input [31:0] expected;
        input [255:0] test_name;

        begin

            #2;

            if (output_data !== expected) begin

                $display("FAIL: %0s", test_name);

                $display("Expected: %h", expected);
                $display("Actual:   %h", output_data);

                $fatal;

            end

            $display("PASS: %0s", test_name);

        end

    endtask

    initial begin

        $display("");
        $display("======================================");
        $display("DAY 25: FOUR-LANE SIMD POSTPROCESSING");
        $display("======================================");

        // TEST 1: RESET-LIKE ZERO INPUT

        accumulator_in = 0;
        bias_in = 0;

        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        shift_in = 0;
        relu_enable = 0;

        check_output(
            32'h00000000,
            "Zero input"
        );

        // TEST 2: BIAS ADDITION

        accumulator_in = {
            32'd40, 32'd30, 32'd20, 32'd10
        };

        bias_in = {
            32'd4, 32'd3, 32'd2, 32'd1
        };

        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        shift_in = 0;
        relu_enable = 0;

        check_output(
            32'h2C21160B,
            "Bias addition across four lanes"
        );

        // TEST 3: POSITIVE ROUNDING

        accumulator_in = {
            32'd0, 32'd0, 32'd0, 32'd5
        };

        bias_in = 0;

        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        shift_in = {
            6'd1, 6'd1, 6'd1, 6'd1
        };

        relu_enable = 0;

        check_output(
            32'h00000003,
            "Positive ties-away-from-zero rounding"
        );

        // TEST 4: NEGATIVE ROUNDING

        accumulator_in = {
            32'd0, 32'd0, 32'd0, -32'sd5
        };

        bias_in = 0;

        check_output(
            32'h000000FD,
            "Negative ties-away-from-zero rounding"
        );

        // TEST 5: SATURATION

        accumulator_in = {
            32'd1000, -32'sd1000, 32'd200, -32'sd200
        };

        bias_in = 0;

        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        shift_in = 0;
        relu_enable = 0;

        check_output(
            32'h7F817F81,
            "Positive and negative saturation"
        );

        // TEST 6: RELU

        accumulator_in = {
            32'd20, -32'sd20, 32'd10, -32'sd10
        };

        bias_in = 0;

        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        shift_in = 0;
        relu_enable = 4'b1111;

        check_output(
            32'h14000A00,
            "ReLU across four lanes"
        );

        // TEST 7: MIXED LANE OPERATION

        accumulator_in = {
            32'd300, -32'sd5, 32'd5, -32'sd300
        };

        bias_in = 0;

        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        shift_in = {
            6'd0, 6'd1, 6'd1, 6'd0
        };

        relu_enable = 4'b0101;

        check_output(
            32'h7F000300,
            "Mixed four-lane processing"
        );

        // SUMMARY

        $display("");
        $display("======================================");
        $display("ALL DAY 25 TESTS PASSED");
        $display("======================================");

        $finish;

    end

endmodule
