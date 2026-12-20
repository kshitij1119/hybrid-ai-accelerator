`timescale 1ns/1ps

module systolic_array_tb;

    reg clk;
    reg rst;

    reg weight_load;
    reg weight_commit;
    reg [127:0] weights_in;

    reg [31:0] activation_in;
    reg input_valid;

    wire [127:0] outputs;
    wire output_valid;

    wire [127:0] weights_active_debug;
    wire [127:0] weights_shadow_debug;

    integer r, c;
    integer cycle_count;

    reg signed [7:0] weight_matrix [0:3][0:3];

    systolic_array dut (
        .clk(clk),
        .rst(rst),

        .weight_load(weight_load),
        .weight_commit(weight_commit),
        .weights_in(weights_in),

        .activation_in(activation_in),
        .input_valid(input_valid),

        .outputs(outputs),
        .output_valid(output_valid),

        .weights_active_debug(weights_active_debug),
        .weights_shadow_debug(weights_shadow_debug)
    );

    // 100 MHz clock: 10 ns period
    always #5 clk = ~clk;


    initial begin

        clk = 0;
        rst = 1;

        weight_load = 0;
        weight_commit = 0;

        weights_in = 0;
        activation_in = 0;
        input_valid = 0;

        cycle_count = 0;

        // --------------------------------
        // TEST 1: Initialize weight matrix
        // --------------------------------

        weight_matrix[0][0] =  1;
        weight_matrix[0][1] =  2;
        weight_matrix[0][2] = -1;
        weight_matrix[0][3] =  3;

        weight_matrix[1][0] =  4;
        weight_matrix[1][1] = -2;
        weight_matrix[1][2] =  2;
        weight_matrix[1][3] =  0;

        weight_matrix[2][0] = -3;
        weight_matrix[2][1] =  1;
        weight_matrix[2][2] =  5;
        weight_matrix[2][3] = -4;

        weight_matrix[3][0] =  2;
        weight_matrix[3][1] =  3;
        weight_matrix[3][2] = -2;
        weight_matrix[3][3] =  1;


        // --------------------------------
        // TEST 2: Reset
        // --------------------------------

        repeat (2) @(posedge clk);
        #1;

        rst = 0;

        @(posedge clk);
        #1;

        $display("TEST 1 PASS: Reset completed");


        // --------------------------------
        // TEST 3: Load shadow weights
        // --------------------------------

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 4; c = c + 1) begin

                weights_in[(r*4+c)*8 +: 8] =
                    weight_matrix[r][c];

            end
        end

        @(negedge clk);
        weight_load = 1;

        @(posedge clk);
        #1;

        weight_load = 0;

        // Check shadow weights
        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 4; c = c + 1) begin

                if (
                    weights_shadow_debug[(r*4+c)*8 +: 8]
                    !== weight_matrix[r][c]
                ) begin

                    $display(
                        "FAIL: Shadow weight mismatch at PE (%0d,%0d)",
                        r, c
                    );

                    $fatal;

                end

            end
        end

        $display("TEST 2 PASS: All 16 shadow weights loaded");


        // --------------------------------
        // TEST 4: Commit active weights
        // --------------------------------

        @(negedge clk);
        weight_commit = 1;

        @(posedge clk);
        #1;

        weight_commit = 0;

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 4; c = c + 1) begin

                if (
                    weights_active_debug[(r*4+c)*8 +: 8]
                    !== weight_matrix[r][c]
                ) begin

                    $display(
                        "FAIL: Active weight mismatch at PE (%0d,%0d)",
                        r, c
                    );

                    $fatal;

                end

            end
        end

        $display("TEST 3 PASS: All 16 active weights committed");


        // --------------------------------
        // TEST 5: Inject activation vector
        // --------------------------------

        // A = [2, -1, 3, 4]
        //
        // Packing:
        // [31:24] = A3
        // [23:16] = A2
        // [15:8]  = A1
        // [7:0]   = A0

        @(negedge clk);

        activation_in = {
            8'sd4,
            8'sd3,
            -8'sd1,
            8'sd2
        };

        input_valid = 1;

        @(posedge clk);
        #1;

        if (output_valid !== 1'b0)
            $fatal(1, "FAIL: Output arrived too early");

        $display("Cycle 0: Activation injected");


        // Stop accepting new transactions.
        @(negedge clk);
        input_valid = 0;


        // --------------------------------
        // TEST 6: Verify pipeline latency
        // --------------------------------

        repeat (2) begin

            @(posedge clk);
            #1;

            if (output_valid !== 1'b0)
                $fatal(1, "FAIL: Output arrived before expected latency");

            cycle_count = cycle_count + 1;

        end

        $display("TEST 4 PASS: No premature output");


        // --------------------------------
        // TEST 7: Verify final array output
        // --------------------------------

        @(posedge clk);
        #1;

        if (output_valid !== 1'b1)
            $fatal(1, "FAIL: Output valid missing at expected cycle");


        // Expected matrix-vector result:
        //
        // Column 0 = -3
        // Column 1 = 21
        // Column 2 = 3
        // Column 3 = -2

        if ($signed(outputs[31:0]) !== -32'sd3)
            $fatal(1, "FAIL: Output column 0 incorrect");

        if ($signed(outputs[63:32]) !== 32'sd21)
            $fatal(1, "FAIL: Output column 1 incorrect");

        if ($signed(outputs[95:64]) !== 32'sd3)
            $fatal(1, "FAIL: Output column 2 incorrect");

        if ($signed(outputs[127:96]) !== -32'sd2)
            $fatal(1, "FAIL: Output column 3 incorrect");

        $display("TEST 5 PASS: Four-column matrix computation correct");

        $display("Output vector: [%0d, %0d, %0d, %0d]",
            $signed(outputs[31:0]),
            $signed(outputs[63:32]),
            $signed(outputs[95:64]),
            $signed(outputs[127:96])
        );


        // --------------------------------
        // TEST 8: Verify all output valid signals
        // --------------------------------

        if (
            dut.valid[3][0] !== dut.valid[3][1] ||
            dut.valid[3][1] !== dut.valid[3][2] ||
            dut.valid[3][2] !== dut.valid[3][3]
        )
            $fatal(1, "FAIL: Bottom-row valid signals are misaligned");

        $display("TEST 6 PASS: All four output lanes are aligned");


        // --------------------------------
        // TEST 9: Verify output hold
        // --------------------------------

        @(posedge clk);
        #1;

        if (output_valid !== 1'b0)
            $fatal(1, "FAIL: Output valid should return low");

        if ($signed(outputs[31:0]) !== -32'sd3)
            $fatal(1, "FAIL: Output data did not hold");

        if ($signed(outputs[63:32]) !== 32'sd21)
            $fatal(1, "FAIL: Output data did not hold");

        $display("TEST 7 PASS: Output data holds when invalid");




        // --------------------------------
        // TEST 10: Back-to-back transactions
        // --------------------------------

        // Transaction 1:
        // A1 = [2, -1, 3, 4]
        //
        // Expected output = [-3, 21, 3, -2]

        @(negedge clk);

        activation_in = {
            8'sd4,
            8'sd3,
            -8'sd1,
            8'sd2
        };

        input_valid = 1;

        @(posedge clk);
        #1;

        // Transaction 2:
        // A2 = [1, 2, 0, -1]
        //
        // Expected output = [7, -5, 5, 2]

        @(negedge clk);

        activation_in = {
            -8'sd1,
            8'sd0,
            8'sd2,
            8'sd1
        };

        @(posedge clk);
        #1;

        // Stop accepting new transactions.
        @(negedge clk);
        input_valid = 0;

        // First transaction reaches bottom row.

        // One cycle after the second transaction enters,
        // the first transaction has not reached the output yet.

        @(posedge clk);
        #1;

        if (output_valid !== 1'b0)
        $fatal(1, "FAIL: Unexpected early output");

        // First transaction should now reach the bottom row.
        @(posedge clk);
        #1;

        if (output_valid !== 1'b1)
            $fatal(1, "FAIL: First back-to-back output missing");

        if ($signed(outputs[31:0]) !== -32'sd3 ||
            $signed(outputs[63:32]) !== 32'sd21 ||
            $signed(outputs[95:64]) !== 32'sd3 ||
            $signed(outputs[127:96]) !== -32'sd2)
            $fatal(1, "FAIL: First back-to-back result incorrect");

        $display("TEST 9 PASS: First back-to-back transaction");


        // Second transaction reaches bottom row.
        @(posedge clk);
        #1;

        if (output_valid !== 1'b1)
            $fatal(1, "FAIL: Second back-to-back output missing");

        if ($signed(outputs[31:0]) !== 32'sd7 ||
            $signed(outputs[63:32]) !== -32'sd5 ||
            $signed(outputs[95:64]) !== 32'sd5 ||
            $signed(outputs[127:96]) !== 32'sd2)
            $fatal(1, "FAIL: Second back-to-back result incorrect");

        $display("TEST 10 PASS: Second back-to-back transaction");

        $display("Back-to-back streaming verified");



        // --------------------------------
        // TEST 10: Reset array
        // --------------------------------

        @(negedge clk);
        rst = 1;

        @(posedge clk);
        #1;

        if (output_valid !== 1'b0)
            $fatal(1, "FAIL: Reset did not clear valid");

        if (outputs !== 128'd0)
            $fatal(1, "FAIL: Reset did not clear outputs");

        $display("TEST 8 PASS: Array reset verified");


        $display("----------------------------------");
        $display("ALL SYSTOLIC ARRAY TESTS PASSED");
        $display("----------------------------------");

        $finish;

    end

endmodule