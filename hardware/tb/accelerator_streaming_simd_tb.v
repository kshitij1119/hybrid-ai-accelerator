`timescale 1ns/1ps

module accelerator_streaming_simd_tb;

    reg clk = 0;
    reg rst = 1;

    always #5 clk = ~clk;

    reg start = 0;
    reg acc_bank = 0;
    reg [3:0] acc_base_addr = 0;
    reg [7:0] k_tiles_total = 16;

    reg tile_valid = 0;
    reg [127:0] tile_weights = 0;
    reg [31:0] tile_activation = 0;

    reg [127:0] bias_in = 0;
    reg [127:0] multiplier_in = {4{32'd1}};
    reg [23:0] shift_in = 0;
    reg [3:0] relu_enable = 0;

    wire tile_ready;
    wire busy;
    wire done;
    wire result_valid;
    wire error;

    wire [127:0] accumulator_results;
    wire [31:0] simd_results;

    accelerator_streaming_simd_top dut (
        .clk(clk),
        .rst(rst),

        .start(start),
        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .tile_valid(tile_valid),
        .tile_ready(tile_ready),
        .tile_weights(tile_weights),
        .tile_activation(tile_activation),

        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),

        .busy(busy),
        .done(done),
        .result_valid(result_valid),
        .error(error),

        .accumulator_results(accumulator_results),
        .simd_results(simd_results)
    );

    // ------------------------------------------
    // Reset
    // ------------------------------------------

    task reset_dut;
    begin
        rst = 1;
        start = 0;
        tile_valid = 0;

        repeat (4) @(negedge clk);

        rst = 0;

        repeat (2) @(negedge clk);
    end
    endtask

    // ------------------------------------------
    // Start job
    // ------------------------------------------

    task start_job;
    begin
        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        wait(busy);
    end
    endtask

    // ------------------------------------------
    // Submit one streaming K tile
    // ------------------------------------------

    task submit_tile;
        input [127:0] weights;
        input [31:0] activation;
    begin

        wait(tile_ready);

        @(negedge clk);

        tile_weights = weights;
        tile_activation = activation;
        tile_valid = 1;

        @(negedge clk);

        tile_valid = 0;

        wait(!tile_ready);

    end
    endtask

    // ------------------------------------------
    // Main
    // ------------------------------------------

    integer i;
    integer timeout;

    initial begin

        $display("========================================");
        $display("STREAMING K-TILE ACCELERATOR TEST");
        $display("========================================");

        reset_dut();

        // Four activation rows = 1.
        // All sixteen weights = 1.
        // Every tile contributes four to each output.

        start_job();

        for (i = 0; i < 16; i = i + 1) begin

            submit_tile(
                {16{8'h01}},
                32'h01010101
            );

            $display(
                "Submitted K tile %0d / 16",
                i + 1
            );

        end

        // Wait for completion.

        timeout = 0;

        while (!result_valid && timeout < 2000) begin
            @(negedge clk);
            timeout = timeout + 1;
        end

        if (timeout >= 2000) begin
            $display("FAIL: Completion timeout");
            $fatal(1);
        end

        // Each tile contributes 4.
        // Sixteen tiles contribute 64.

        if (accumulator_results !== {4{32'd64}}) begin

            $display("FAIL: Accumulator mismatch");
            $display("Expected: %h", {4{32'd64}});
            $display("Actual:   %h", accumulator_results);

            $fatal(1);

        end

        if (simd_results !== 32'h40404040) begin

            $display("FAIL: SIMD mismatch");
            $display("Expected: 40404040");
            $display("Actual:   %h", simd_results);

            $fatal(1);

        end

        if (error || !done || busy) begin

            $display("FAIL: Status mismatch");
            $fatal(1);

        end

        $display("----------------------------------------");
        $display("PASS: 16 streamed K tiles");
        $display("PASS: INT32 accumulation = 64 per lane");
        $display("PASS: SIMD output = 64 per lane");
        $display("PASS: Job completion");
        $display("PASS: No accelerator errors");
        $display("----------------------------------------");

        $display("ALL STREAMING TESTS PASSED");

        $finish;

    end

endmodule