`timescale 1ns/1ps

module systolic_array_timing_tb;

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

    integer cycle_count;
    integer write_idx;
    integer read_idx;
    integer output_count;

    integer expected [0:255];
    integer accepted_cycle [0:255];

    integer i;
    integer c;
    integer baseline_outputs;

    integer signed test_expected;

    reg [31:0] test_activation;
    reg [127:0] test_weights;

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

    // Clock: 10 ns period.
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Independent expected-result calculation.
    function integer calculate_expected;
        input [31:0] activation;
        input [127:0] weights;
        input integer column;

        integer row;
        integer signed sum;

        reg signed [7:0] a;
        reg signed [7:0] w;

        begin
            sum = 0;

            for (row = 0; row < 4; row = row + 1) begin

                a = activation[row*8 +: 8];

                w = weights[(row*4+column)*8 +: 8];

                sum = sum + (a * w);

            end

            calculate_expected = sum;
        end
    endfunction

    // Load and commit all 16 PE weights.
    task load_weights;
        input [127:0] w;

        begin

            @(negedge clk);

            weights_in = w;
            weight_load = 1;

            @(negedge clk);

            weight_load = 0;
            weight_commit = 1;

            @(negedge clk);

            weight_commit = 0;

        end
    endtask

    // Cycle-level scoreboard.
    always @(posedge clk) begin

        if (rst) begin

            cycle_count = 0;
            write_idx = 0;
            read_idx = 0;
            output_count = 0;

        end else begin

            cycle_count = cycle_count + 1;

            // Record every accepted input transaction.
            if (input_valid) begin

                if (write_idx >= 256) begin
                    $display("FAIL: Scoreboard capacity exceeded");
                    $fatal;
                end

                for (c = 0; c < 4; c = c + 1) begin
                    expected[write_idx*4+c] =
                        calculate_expected(
                            activation_in,
                            weights_active_debug,
                            c
                        );
                end

                accepted_cycle[write_idx] = cycle_count;

                write_idx = write_idx + 1;

            end

            // Sample outputs after nonblocking assignments settle.
            #1;

            if (output_valid) begin

                if (read_idx >= write_idx) begin
                    $display("FAIL: Unexpected output");
                    $fatal;
                end

                // Check exact pipeline latency.
                if ((cycle_count - accepted_cycle[read_idx]) != 3) begin

                    $display(
                        "FAIL: Latency mismatch. Accepted=%0d Output=%0d",
                        accepted_cycle[read_idx],
                        cycle_count
                    );

                    $fatal;

                end

                // Check all four output lanes.
                for (c = 0; c < 4; c = c + 1) begin

                    if ($signed(outputs[c*32 +: 32]) !==
                        expected[read_idx*4+c]) begin

                        $display(
                            "FAIL: Transaction %0d Lane %0d Expected=%0d Actual=%0d",
                            read_idx,
                            c,
                            expected[read_idx*4+c],
                            $signed(outputs[c*32 +: 32])
                        );

                        $fatal;

                    end

                end

                output_count = output_count + 1;
                read_idx = read_idx + 1;

            end

        end

    end

    initial begin

        rst = 1;

        weight_load = 0;
        weight_commit = 0;

        weights_in = 0;
        activation_in = 0;
        input_valid = 0;

        cycle_count = 0;
        write_idx = 0;
        read_idx = 0;
        output_count = 0;

        $display("");
        $display("======================================");
        $display("DAY 17: TIMING AND THROUGHPUT TEST");
        $display("======================================");

        // --------------------------------
        // TEST 1: RESET
        // --------------------------------

        repeat (3) @(negedge clk);

        rst = 0;

        $display("TEST 1 PASS: Reset completed");

        // --------------------------------
        // Configure different weights
        // for each row and column.
        // --------------------------------

        test_weights = 0;

        for (i = 0; i < 16; i = i + 1) begin
            test_weights[i*8 +: 8] = (i % 4) + 1;
        end

        load_weights(test_weights);

        // --------------------------------
        // TEST 2: ISOLATED TRANSACTION
        // --------------------------------

        test_activation = {
            8'd5,
            8'd4,
            8'd3,
            8'd2
        };

        @(negedge clk);

        activation_in = test_activation;
        input_valid = 1;

        @(negedge clk);

        input_valid = 0;

        // Wait for output and pipeline drain.
        repeat (5) @(negedge clk);

        if (output_count != 1) begin
            $display("FAIL: Isolated transaction count incorrect");
            $fatal;
        end

        $display("TEST 2 PASS: Isolated transaction latency");
        $display("TEST 2 PASS: All four output lanes correct");

        // --------------------------------
        // TEST 3: PIPELINE IDLE GAP
        // --------------------------------

        baseline_outputs = output_count;

        repeat (5) begin

            @(negedge clk);

            if (output_valid !== 0) begin
                $display("FAIL: Unexpected valid during idle");
                $fatal;
            end

        end

        if (output_count != baseline_outputs) begin
            $display("FAIL: Unexpected idle output");
            $fatal;
        end

        $display("TEST 3 PASS: Pipeline idle-gap behavior");

        // --------------------------------
        // TEST 4: CONTINUOUS TRANSACTIONS
        // --------------------------------

        baseline_outputs = output_count;

        $display("");
        $display("Starting 12 consecutive transactions...");

        for (i = 0; i < 12; i = i + 1) begin

            @(negedge clk);

            activation_in = {
                8'(i+4),
                8'(i+3),
                8'(i+2),
                8'(i+1)
            };

            input_valid = 1;

        end

        @(negedge clk);

        input_valid = 0;

        // Allow pipeline to drain.
        repeat (6) @(negedge clk);

        if ((output_count - baseline_outputs) != 12) begin

            $display(
                "FAIL: Expected 12 outputs, received %0d",
                output_count - baseline_outputs
            );

            $fatal;

        end

        if (write_idx != read_idx) begin
            $display("FAIL: Transactions remain unprocessed");
            $fatal;
        end

        $display("TEST 4 PASS: Twelve consecutive transactions");
        $display("TEST 4 PASS: No dropped or duplicated outputs");
        $display("TEST 4 PASS: Transaction ordering preserved");
        $display("TEST 4 PASS: One output per cycle after pipeline fill");

        // --------------------------------
        // FINAL RESULT
        // --------------------------------

        $display("");
        $display("======================================");
        $display("DAY 17 VERIFICATION SUMMARY");
        $display("======================================");

        $display("Total inputs accepted: %0d", write_idx);
        $display("Total outputs received: %0d", output_count);

        $display("======================================");
        $display("ALL DAY 17 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin
        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;
    end

endmodule