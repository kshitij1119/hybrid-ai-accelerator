`timescale 1ns/1ps

module simd_postprocess_pipeline_tb;

    reg clk = 0;
    reg rst = 1;

    always #5 clk = ~clk;

    reg in_valid = 0;

    reg [127:0] accumulator_in = 0;
    reg [127:0] bias_in = 0;
    reg [127:0] multiplier_in = 0;
    reg [23:0] shift_in = 0;
    reg [3:0] relu_enable = 0;

    wire [31:0] reference_output;
    wire [31:0] pipeline_output;
    wire out_valid;

    integer write_ptr = 0;
    integer read_ptr = 0;
    integer passed = 0;
    integer failed = 0;
    integer i;
    integer lane;

    reg [31:0] expected_mem [0:255];

    // --------------------------------------------------------
    // COMBINATIONAL GOLDEN REFERENCE
    // --------------------------------------------------------

    simd_postprocess reference (
        .accumulator_in(accumulator_in),
        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),
        .output_data(reference_output)
    );

    // --------------------------------------------------------
    // PIPELINED IMPLEMENTATION
    // --------------------------------------------------------

    simd_postprocess_pipeline dut (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .accumulator_in(accumulator_in),
        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),
        .out_valid(out_valid),
        .output_data(pipeline_output)
    );

    // --------------------------------------------------------
    // SCOREBOARD
    // --------------------------------------------------------

    always @(posedge clk) begin
        #1;

        if (rst) begin
            read_ptr = 0;
            write_ptr = 0;
        end
        else if (out_valid) begin

            if (read_ptr >= write_ptr) begin
                $display("FAIL: Unexpected pipeline output");
                failed = failed + 1;
            end
            else if (pipeline_output !== expected_mem[read_ptr]) begin

                $display(
                    "FAIL: Transaction %0d expected=%h actual=%h",
                    read_ptr,
                    expected_mem[read_ptr],
                    pipeline_output
                );

                failed = failed + 1;

            end
            else begin
                passed = passed + 1;
            end

            read_ptr = read_ptr + 1;

        end
    end

    // --------------------------------------------------------
    // TRANSACTION GENERATOR
    // --------------------------------------------------------

    task send_transaction;

        input [127:0] acc;
        input [127:0] bias;
        input [127:0] mult;
        input [23:0] shifts;
        input [3:0] relu;

        begin

            @(negedge clk);

            accumulator_in = acc;
            bias_in = bias;
            multiplier_in = mult;
            shift_in = shifts;
            relu_enable = relu;
            in_valid = 1;

            #1;

            expected_mem[write_ptr] = reference_output;
            write_ptr = write_ptr + 1;

        end

    endtask

    // --------------------------------------------------------
    // TEST SEQUENCE
    // --------------------------------------------------------

    initial begin

        $display("========================================");
        $display("SIMD PIPELINE EQUIVALENCE TEST");
        $display("========================================");

        repeat (3) @(negedge clk);
        rst = 0;

        // ----------------------------------------------------
        // TEST 1: Positive values
        // ----------------------------------------------------

        $display("TEST 1: Positive arithmetic");

        send_transaction(
            {4{32'd10}},
            {4{32'd2}},
            {4{32'd3}},
            24'd0,
            4'b0000
        );

        // ----------------------------------------------------
        // TEST 2: Negative values
        // ----------------------------------------------------

        $display("TEST 2: Negative arithmetic");

        send_transaction(
            {4{-32'sd20}},
            {4{32'd5}},
            {4{32'd3}},
            {4{6'd2}},
            4'b0000
        );

        // ----------------------------------------------------
        // TEST 3: Positive and negative lanes
        // ----------------------------------------------------

        $display("TEST 3: Independent SIMD lanes");

        send_transaction(
            {32'd100, -32'sd100, 32'd50, -32'sd50},
            {128'd0},
            {32'd2, 32'd2, 32'd3, 32'd3},
            {4{6'd1}},
            4'b0000
        );

        // ----------------------------------------------------
        // TEST 4: ReLU
        // ----------------------------------------------------

        $display("TEST 4: ReLU");

        send_transaction(
            {32'd10, -32'sd10, 32'd20, -32'sd20},
            128'd0,
            {4{32'd4}},
            {4{6'd2}},
            4'b1111
        );

        // ----------------------------------------------------
        // TEST 5: Saturation
        // ----------------------------------------------------

        $display("TEST 5: Saturation");

        send_transaction(
            {4{32'd100000}},
            128'd0,
            {4{32'd100000}},
            {4{6'd20}},
            4'b0000
        );

        // ----------------------------------------------------
        // TEST 6: Shift boundaries
        // ----------------------------------------------------

        $display("TEST 6: Shift boundaries");

        send_transaction(
            {4{32'd123456}},
            128'd0,
            {4{32'd123}},
            {6'd0, 6'd1, 6'd31, 6'd63},
            4'b0000
        );

        // ----------------------------------------------------
        // TEST 7: Back-to-back transactions
        // ----------------------------------------------------

        $display("TEST 7: Back-to-back transactions");

        for (i = 0; i < 20; i = i + 1) begin

            send_transaction(
                {4{32'(i * 17 - 100)}},
                {4{32'd7}},
                {4{32'd3}},
                {4{6'd2}},
                4'b0000
            );

        end

        // ----------------------------------------------------
        // TEST 8: Randomized transactions
        // ----------------------------------------------------

        $display("TEST 8: Randomized arithmetic");

        for (i = 0; i < 100; i = i + 1) begin

            send_transaction(
                {$random, $random, $random, $random},
                {$random, $random, $random, $random},
                {$random, $random, $random, $random},
                {4{$random}},
                $random
            );

        end

        // Stop input and drain pipeline.
        @(negedge clk);
        in_valid = 0;

        repeat (12) @(negedge clk);

        #2;

        $display("----------------------------------------");
        $display("Checks passed: %0d", passed);
        $display("Checks failed: %0d", failed);
        $display("----------------------------------------");

        if (failed == 0 && passed == write_ptr)
            $display("RESULT: SIMD PIPELINE VERIFIED");
        else
            $display("RESULT: SIMD PIPELINE FAILED");

        $finish;

    end

endmodule