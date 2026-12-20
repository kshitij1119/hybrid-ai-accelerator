`timescale 1ns/1ps

module systolic_array_stress_tb;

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
    integer accepted_count;
    integer received_count;

    integer expected [0:511];
    integer accepted_cycle [0:127];

    integer i;
    integer c;
    integer row;
    integer transaction;

    integer signed expected_value;

    reg [127:0] test_weights;
    reg [31:0] test_activation;

    integer signed activation_value;
    integer signed weight_value;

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

    // 10 ns clock period.
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Independent four-element dot-product reference.
    function integer calculate_expected;

        input [31:0] activation;
        input [127:0] weights;
        input integer column;

        integer r;
        integer signed sum;

        reg signed [7:0] a;
        reg signed [7:0] w;

        begin

            sum = 0;

            for (r = 0; r < 4; r = r + 1) begin

                a = activation[r*8 +: 8];

                w = weights[(r*4+column)*8 +: 8];

                sum = sum + (a * w);

            end

            calculate_expected = sum;

        end

    endfunction

    // Load and commit weights.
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

    // Scoreboard.
    always @(posedge clk) begin

        if (rst) begin

            cycle_count = 0;
            accepted_count = 0;
            received_count = 0;

        end else begin

            cycle_count = cycle_count + 1;

            if (input_valid) begin

                if (accepted_count >= 128) begin
                    $display("FAIL: Too many input transactions");
                    $fatal;
                end

                accepted_cycle[accepted_count] = cycle_count;

                accepted_count = accepted_count + 1;

            end

            #1;

            if (output_valid) begin

                if (received_count >= accepted_count) begin
                    $display("FAIL: Unexpected output");
                    $fatal;
                end

                if ((cycle_count -
                    accepted_cycle[received_count]) != 3) begin

                    $display("FAIL: Incorrect pipeline latency");
                    $fatal;

                end

                for (c = 0; c < 4; c = c + 1) begin

                    if ($signed(outputs[c*32 +: 32]) !==
                        expected[received_count*4+c]) begin

                        $display(
                            "FAIL: Transaction %0d Lane %0d Expected=%0d Actual=%0d",
                            received_count,
                            c,
                            expected[received_count*4+c],
                            $signed(outputs[c*32 +: 32])
                        );

                        $fatal;

                    end

                end

                received_count = received_count + 1;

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
        accepted_count = 0;
        received_count = 0;

        $display("");
        $display("======================================");
        $display("DAY 18: SYSTOLIC ARRAY STRESS TEST");
        $display("======================================");

        // --------------------------------
        // TEST 1: RESET
        // --------------------------------

        repeat (3) @(negedge clk);

        rst = 0;

        $display("TEST 1 PASS: Reset");

        // --------------------------------
        // TEST 2: LOAD 16 DIFFERENT WEIGHTS
        // --------------------------------

        test_weights = 0;

        for (i = 0; i < 16; i = i + 1) begin

            weight_value = ((i * 7 + 3) % 31) - 15;

            test_weights[i*8 +: 8] = weight_value;

        end

        load_weights(test_weights);

        if (weights_active_debug !== test_weights) begin

            $display("FAIL: Weight configuration mismatch");
            $fatal;

        end

        $display("TEST 2 PASS: Sixteen signed weights loaded and committed");

        // --------------------------------
        // TEST 3: 128 TRANSACTIONS
        // --------------------------------

        $display("");
        $display("Starting 128 stress-test transactions...");

        for (transaction = 0; transaction < 128;
             transaction = transaction + 1) begin

            test_activation = 0;

            // Generate four different signed INT8 values.
            for (row = 0; row < 4; row = row + 1) begin

                activation_value =
                    ((transaction * 37 + row * 53 + 19) % 256) - 128;

                test_activation[row*8 +: 8] =
                    activation_value;

            end

            // Independently calculate all four expected outputs.
            for (c = 0; c < 4; c = c + 1) begin

                expected[transaction*4+c] =
                    calculate_expected(
                        test_activation,
                        test_weights,
                        c
                    );

            end

            @(negedge clk);

            activation_in = test_activation;
            input_valid = 1;

        end

        // Stop accepting new inputs.
        @(negedge clk);

        input_valid = 0;

        // Drain pipeline.
        repeat (6) @(negedge clk);

        // --------------------------------
        // TEST 4: SCOREBOARD SUMMARY
        // --------------------------------

        if (accepted_count != 128) begin

            $display(
                "FAIL: Expected 128 accepted transactions, got %0d",
                accepted_count
            );

            $fatal;

        end

        if (received_count != 128) begin

            $display(
                "FAIL: Expected 128 outputs, got %0d",
                received_count
            );

            $fatal;

        end

        if (accepted_count != received_count) begin

            $display("FAIL: Input/output count mismatch");
            $fatal;

        end

        $display("TEST 3 PASS: 128 transactions accepted");

        $display("TEST 4 PASS: All 512 output values matched");

        $display("TEST 5 PASS: No dropped or duplicated transactions");

        $display("TEST 6 PASS: Output ordering and latency verified");

        // --------------------------------
        // FINAL RESULT
        // --------------------------------

        $display("");
        $display("======================================");
        $display("DAY 18 VERIFICATION SUMMARY");
        $display("======================================");

        $display("Transactions accepted: %0d", accepted_count);
        $display("Transactions received: %0d", received_count);
        $display("Output values verified: %0d", received_count * 4);

        $display("======================================");
        $display("ALL DAY 18 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin

        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;

    end

endmodule