
`timescale 1ns/1ps

module simd_postprocess_mnist_tb;

    reg [127:0] accumulator_in;
    reg [127:0] bias_in;
    reg [127:0] multiplier_in;
    reg [23:0] shift_in;
    reg [3:0] relu_enable;

    wire [31:0] output_data;

    reg [31:0] acc_mem [0:447];
    reg [31:0] mult_mem [0:447];
    reg [31:0] shift_mem [0:447];
    reg [7:0] expected_mem [0:447];

    integer i;
    integer lane;
    integer errors;
    integer total_tests;

    simd_postprocess dut (
        .accumulator_in(accumulator_in),
        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),
        .output_data(output_data)
    );

    task run_layer;
        input integer test_count;
        input integer use_relu;

        integer base;
        integer index;

        begin

            errors = 0;

            for (base = 0; base < test_count; base = base + 4) begin

                accumulator_in = 128'd0;
                bias_in = 128'd0;
                multiplier_in = 128'd0;
                shift_in = 24'd0;

                relu_enable = use_relu ? 4'b1111 : 4'b0000;

                for (lane = 0; lane < 4; lane = lane + 1) begin

                    index = base + lane;

                    if (index < test_count) begin

                        accumulator_in[lane*32 +: 32] =
                            acc_mem[index];

                        multiplier_in[lane*32 +: 32] =
                            mult_mem[index];

                        shift_in[lane*6 +: 6] =
                            shift_mem[index][5:0];

                    end

                end

                #2;

                for (lane = 0; lane < 4; lane = lane + 1) begin

                    index = base + lane;

                    if (index < test_count) begin

                        total_tests = total_tests + 1;

                        if (output_data[lane*8 +: 8] !==
                            expected_mem[index]) begin

                            errors = errors + 1;

                            if (errors <= 10) begin
                                $display(
                                    "FAIL: Case %0d Lane %0d Expected=%h Actual=%h",
                                    index,
                                    lane,
                                    expected_mem[index],
                                    output_data[lane*8 +: 8]
                                );
                            end

                        end

                    end

                end

            end

            if (errors == 0)
                $display("PASS: All %0d cases matched.", test_count);
            else
                $display("FAIL: %0d mismatches in %0d cases.",
                         errors, test_count);

        end
    endtask


    initial begin

        accumulator_in = 0;
        bias_in = 0;
        multiplier_in = 0;
        shift_in = 0;
        relu_enable = 0;

        errors = 0;
        total_tests = 0;

        $display("");
        $display("======================================");
        $display("DAY 26: MNIST BIT-EXACT SIMD TESTING");
        $display("======================================");

        // --------------------------------
        // LAYER 1
        // --------------------------------

        $display("");
        $display("Loading Layer 1 vectors...");

        $readmemh(
            "hardware/test_vectors/requantization/layer1_accumulator.hex",
            acc_mem
        );

        $readmemh(
            "hardware/test_vectors/requantization/layer1_multiplier.hex",
            mult_mem
        );

        $readmemh(
            "hardware/test_vectors/requantization/layer1_shift.hex",
            shift_mem
        );

        $readmemh(
            "hardware/test_vectors/requantization/layer1_expected.hex",
            expected_mem
        );

        run_layer(448, 1);

        // --------------------------------
        // LAYER 2
        // --------------------------------

        $display("");
        $display("Loading Layer 2 vectors...");

        $readmemh(
            "hardware/test_vectors/requantization/layer2_accumulator.hex",
            acc_mem
        );

        $readmemh(
            "hardware/test_vectors/requantization/layer2_multiplier.hex",
            mult_mem
        );

        $readmemh(
            "hardware/test_vectors/requantization/layer2_shift.hex",
            shift_mem
        );

        $readmemh(
            "hardware/test_vectors/requantization/layer2_expected.hex",
            expected_mem
        );

        run_layer(70, 0);

        // --------------------------------
        // SUMMARY
        // --------------------------------

        $display("");
        $display("======================================");
        $display("DAY 26 RESULTS");
        $display("======================================");

        $display("Total cases checked: %0d", total_tests);

        if (total_tests == 518 && errors == 0) begin
            $display("PASS: ZERO NUMERICAL MISMATCHES");
            $display("ALL DAY 26 TESTS PASSED");
        end
        else begin
            $display("FAIL: NUMERICAL VERIFICATION FAILED");
            $fatal(1);
        end

        $finish;

    end

endmodule
