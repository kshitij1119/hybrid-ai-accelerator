
`timescale 1ns/1ps

module mnist_first_layer_requant_tb;

    reg [127:0] accumulator_in;
    reg [127:0] bias_in;
    reg [127:0] multiplier_in;
    reg [23:0] shift_in;
    reg [3:0] relu_enable;

    wire [31:0] output_data;

    reg [127:0] accumulator_mem [0:15];
    reg [127:0] bias_mem [0:15];
    reg [127:0] multiplier_mem [0:15];
    reg [23:0] shift_mem [0:15];
    reg [31:0] expected_mem [0:15];

    integer group_idx;
    integer lane;
    integer passed;
    integer failed;

    reg signed [7:0] actual_lane;
    reg signed [7:0] expected_lane;

    simd_postprocess dut (
        .accumulator_in(accumulator_in),
        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),
        .output_data(output_data)
    );

    initial begin

        $display("========================================");
        $display("MNIST FIRST LAYER SIMD REQUANTIZATION");
        $display("========================================");

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/requant_accumulator.hex",
            accumulator_mem
        );

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/requant_bias.hex",
            bias_mem
        );

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/requant_multiplier.hex",
            multiplier_mem
        );

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/requant_shift.hex",
            shift_mem
        );

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/requant_expected.hex",
            expected_mem
        );

        passed = 0;
        failed = 0;

        relu_enable = 4'b1111;

        for (group_idx = 0; group_idx < 16;
             group_idx = group_idx + 1) begin

            accumulator_in = accumulator_mem[group_idx];
            bias_in = bias_mem[group_idx];
            multiplier_in = multiplier_mem[group_idx];
            shift_in = shift_mem[group_idx];

            #10;

            $display("");
            $display(
                "Processing SIMD group %0d / 16",
                group_idx + 1
            );

            for (lane = 0; lane < 4; lane = lane + 1) begin

                actual_lane =
                    output_data[lane*8 +: 8];

                expected_lane =
                    expected_mem[group_idx][lane*8 +: 8];

                if (actual_lane === expected_lane) begin

                    passed = passed + 1;

                    $display(
                        "PASS: Neuron %0d | INT8 = %0d",
                        group_idx*4 + lane,
                        actual_lane
                    );

                end else begin

                    failed = failed + 1;

                    $display(
                        "FAIL: Neuron %0d | Hardware = %0d | Expected = %0d",
                        group_idx*4 + lane,
                        actual_lane,
                        expected_lane
                    );

                end

            end

        end

        $display("");
        $display("========================================");
        $display("REQUANTIZATION SUMMARY");
        $display("========================================");

        $display("Output neurons checked: 64");
        $display("Passed:                 %0d", passed);
        $display("Failed:                 %0d", failed);

        if (failed == 0) begin
            $display("RESULT: FIRST LAYER REQUANTIZATION VERIFIED");
        end else begin
            $display("RESULT: FIRST LAYER REQUANTIZATION FAILED");
        end

        $display("========================================");

        if (failed != 0)
            $fatal(1, "Requantization verification failed");

        $finish;

    end

endmodule
