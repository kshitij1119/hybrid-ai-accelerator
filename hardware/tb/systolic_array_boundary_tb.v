`timescale 1ns/1ps

module systolic_array_boundary_tb;

    // =================================================
    // 1. SIGNALS
    // =================================================

    reg clk = 0;
    reg rst = 1;

    reg weight_load = 0;
    reg weight_commit = 0;
    reg [127:0] weights_in = 0;

    reg [31:0] activation_in = 0;
    reg input_valid = 0;

    wire [127:0] outputs;
    wire output_valid;

    wire [127:0] weights_active_debug;
    wire [127:0] weights_shadow_debug;

    integer sent;
    integer received;
    integer expected_value;
    integer cycle;

    // =================================================
    // 2. DUT
    // =================================================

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

    always #5 clk = ~clk;

    // =================================================
    // 3. HELPER TASKS
    // =================================================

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

    task send_activation;
        input [31:0] a;
        begin
            @(negedge clk);
            activation_in = a;
            input_valid = 1;

            @(negedge clk);
            input_valid = 0;
        end
    endtask

    // =================================================
    // 4. MAIN TEST
    // =================================================

    initial begin

        $display("");
        $display("======================================");
        $display("DAY 16: SYSTOLIC ARRAY VERIFICATION");
        $display("======================================");

        // Initial reset
        repeat (2) @(negedge clk);
        rst = 0;

        // -------------------------------------------------
        // TEST 1: INT8 MINIMUM (-128)
        // -------------------------------------------------

        load_weights({16{8'h80}});
        send_activation({4{8'h80}});

        wait(output_valid);
        #1;

        if (
            $signed(outputs[31:0]) !== 32'sd65536 ||
            $signed(outputs[63:32]) !== 32'sd65536 ||
            $signed(outputs[95:64]) !== 32'sd65536 ||
            $signed(outputs[127:96]) !== 32'sd65536
        ) begin
            $display("FAIL: INT8 minimum boundary");
            $fatal;
        end

        $display("TEST 1 PASS: -128 x -128");

        // -------------------------------------------------
        // TEST 2: INT8 MAXIMUM (+127)
        // -------------------------------------------------

        @(negedge clk);
        rst = 1;

        repeat (2) @(negedge clk);
        rst = 0;

        load_weights({16{8'h7F}});
        send_activation({4{8'h7F}});

        wait(output_valid);
        #1;

        if (
            $signed(outputs[31:0]) !== 32'sd64516 ||
            $signed(outputs[63:32]) !== 32'sd64516 ||
            $signed(outputs[95:64]) !== 32'sd64516 ||
            $signed(outputs[127:96]) !== 32'sd64516
        ) begin
            $display("FAIL: INT8 maximum boundary");
            $fatal;
        end

        $display("TEST 2 PASS: +127 x +127");

        // -------------------------------------------------
        // TEST 3: VALID-GAP HANDLING
        // -------------------------------------------------

        @(negedge clk);
        rst = 1;

        repeat (2) @(negedge clk);
        rst = 0;

        load_weights({16{8'h01}});

        send_activation({8'd4, 8'd3, 8'd2, 8'd1});

        wait(output_valid);
        #1;

        if (
            $signed(outputs[31:0]) !== 32'sd10 ||
            $signed(outputs[63:32]) !== 32'sd10 ||
            $signed(outputs[95:64]) !== 32'sd10 ||
            $signed(outputs[127:96]) !== 32'sd10
        ) begin
            $display("FAIL: First valid-gap transaction");
            $fatal;
        end

        $display("TEST 3A PASS: First transaction");

        // Allow registered valid to clear.
        @(posedge clk);
        #1;

        repeat (5) begin
            @(posedge clk);
            #1;

            if (output_valid !== 1'b0) begin
                $display("FAIL: Unexpected valid during idle");
                $fatal;
            end

            if (outputs !== {4{32'd10}}) begin
                $display("FAIL: Output changed during idle");
                $fatal;
            end
        end

        $display("TEST 3B PASS: Five idle cycles");

        send_activation({8'd8, 8'd7, 8'd6, 8'd5});

        wait(output_valid);
        #1;

        if (
            $signed(outputs[31:0]) !== 32'sd26 ||
            $signed(outputs[63:32]) !== 32'sd26 ||
            $signed(outputs[95:64]) !== 32'sd26 ||
            $signed(outputs[127:96]) !== 32'sd26
        ) begin
            $display("FAIL: Second valid-gap transaction");
            $fatal;
        end

        $display("TEST 3C PASS: Transaction after idle gap");

        // -------------------------------------------------
        // TEST 4: EIGHT BACK-TO-BACK TRANSACTIONS
        // -------------------------------------------------

        @(negedge clk);
        rst = 1;

        repeat (2) @(negedge clk);
        rst = 0;

        load_weights({16{8'h01}});

        received = 0;

        $display("");
        $display("Starting eight consecutive transactions...");

        for (sent = 0; sent < 8; sent = sent + 1) begin

            @(negedge clk);

            activation_in = {
                8'(sent + 1),
                8'(sent + 1),
                8'(sent + 1),
                8'(sent + 1)
            };

            input_valid = 1;

            @(posedge clk);
            #1;

            if (output_valid) begin

                expected_value = 4 * (received + 1);

                if (
                    $signed(outputs[31:0]) !== expected_value ||
                    $signed(outputs[63:32]) !== expected_value ||
                    $signed(outputs[95:64]) !== expected_value ||
                    $signed(outputs[127:96]) !== expected_value
                ) begin
                    $display("FAIL: Stream output %0d", received);
                    $fatal;
                end

                received = received + 1;
            end
        end

        @(negedge clk);
        input_valid = 0;

        for (cycle = 0; cycle < 5; cycle = cycle + 1) begin

            @(posedge clk);
            #1;

            if (output_valid) begin

                expected_value = 4 * (received + 1);

                if (
                    $signed(outputs[31:0]) !== expected_value ||
                    $signed(outputs[63:32]) !== expected_value ||
                    $signed(outputs[95:64]) !== expected_value ||
                    $signed(outputs[127:96]) !== expected_value
                ) begin
                    $display("FAIL: Stream output %0d", received);
                    $fatal;
                end

                received = received + 1;
            end
        end

        if (received != 8) begin
            $display("FAIL: Expected 8 outputs, got %0d", received);
            $fatal;
        end

        $display("TEST 4 PASS: Eight consecutive transactions");
        $display("TEST 4 PASS: No dropped transactions");
        $display("TEST 4 PASS: Output ordering preserved");

        // -------------------------------------------------
        // TEST 5: RESET DURING COMPUTATION
        // -------------------------------------------------

        $display("");
        $display("Starting reset-during-computation test...");

        @(negedge clk);
        activation_in = {8'd4, 8'd3, 8'd2, 8'd1};
        input_valid = 1;

        // Transaction accepted at next positive edge.
        @(negedge clk);
        input_valid = 0;

        // Assert synchronous reset before completion.
        rst = 1;

        @(posedge clk);
        #1;

        if (output_valid !== 1'b0 || outputs !== 128'd0) begin
            $display("FAIL: Reset did not clear array outputs");
            $fatal;
        end

        @(negedge clk);
        @(posedge clk);
        #1;

        rst = 0;

        repeat (5) begin
            @(posedge clk);
            #1;

            if (output_valid !== 1'b0) begin
                $display("FAIL: Stale output after reset");
                $fatal;
            end
        end

        $display("TEST 5 PASS: Reset during active computation");
        $display("TEST 5 PASS: In-flight transaction flushed");
        $display("TEST 5 PASS: No stale output after reset");

        // -------------------------------------------------
        // TEST 6: WEIGHT SHADOW/ACTIVE ISOLATION
        // -------------------------------------------------

        $display("");
        $display("Starting weight isolation test...");

        // Test 5 reset cleared all weights.
        // Establish a known active weight of 1.
        load_weights({16{8'h01}});

        if (weights_active_debug !== {16{8'h01}}) begin
            $display("FAIL: Initial active weights incorrect");
            $fatal;
        end

        // Load 2 into shadow registers.
        @(negedge clk);
        weights_in = {16{8'h02}};
        weight_load = 1;

        @(posedge clk);
        #1;

        if (weights_shadow_debug !== {16{8'h02}}) begin
            $display("FAIL: Shadow weights not loaded");
            $fatal;
        end

        if (weights_active_debug !== {16{8'h01}}) begin
            $display("FAIL: Active weights changed during shadow load");
            $fatal;
        end

        $display("TEST 6A PASS: Shadow load isolation");

        @(negedge clk);
        weight_load = 0;
        weight_commit = 1;

        @(posedge clk);
        #1;

        if (weights_active_debug !== {16{8'h02}}) begin
            $display("FAIL: Active weights not committed");
            $fatal;
        end

        $display("TEST 6B PASS: Weight commit");

        @(negedge clk);
        weight_commit = 0;

        send_activation({8'd4, 8'd3, 8'd2, 8'd1});

        wait(output_valid);
        #1;

        if (
            $signed(outputs[31:0]) !== 32'sd20 ||
            $signed(outputs[63:32]) !== 32'sd20 ||
            $signed(outputs[95:64]) !== 32'sd20 ||
            $signed(outputs[127:96]) !== 32'sd20
        ) begin
            $display("FAIL: Computation did not use committed weights");
            $fatal;
        end

        $display("TEST 6C PASS: New weights used in computation");

        // -------------------------------------------------
        // FINAL RESULT
        // -------------------------------------------------

        $display("");
        $display("======================================");
        $display("ALL DAY 16 TESTS PASSED");
        $display("======================================");

        $finish;

    end

endmodule