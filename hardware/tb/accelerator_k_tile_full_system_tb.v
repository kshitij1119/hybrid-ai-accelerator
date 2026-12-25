`timescale 1ns/1ps

module accelerator_k_tile_full_system_tb;

    reg clk = 0;
    reg rst = 1;

    always #5 clk = ~clk;

    reg act_wr_en = 0;
    reg act_wr_bank = 0;
    reg [1:0] act_wr_addr = 0;
    reg [31:0] act_wr_data = 0;

    reg weight_wr_en = 0;
    reg weight_wr_bank = 0;
    reg [1:0] weight_wr_addr = 0;
    reg [31:0] weight_wr_data = 0;

    reg start = 0;
    reg acc_bank = 0;
    reg [3:0] acc_base_addr = 0;
    reg [7:0] k_tiles_total = 2;

    reg tile_submit = 0;
    reg selected_act_bank = 0;
    reg [1:0] selected_act_addr = 0;
    reg selected_weight_bank = 0;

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

    accelerator_k_tile_simd_top dut (
        .clk(clk),
        .rst(rst),

        .act_wr_en(act_wr_en),
        .act_wr_bank(act_wr_bank),
        .act_wr_addr(act_wr_addr),
        .act_wr_data(act_wr_data),

        .weight_wr_en(weight_wr_en),
        .weight_wr_bank(weight_wr_bank),
        .weight_wr_addr(weight_wr_addr),
        .weight_wr_data(weight_wr_data),

        .start(start),
        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .tile_submit(tile_submit),
        .selected_act_bank(selected_act_bank),
        .selected_act_addr(selected_act_addr),
        .selected_weight_bank(selected_weight_bank),

        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),

        .tile_ready(tile_ready),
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
        tile_submit = 0;

        repeat (4) @(negedge clk);

        rst = 0;

        repeat (2) @(negedge clk);
    end
    endtask

    // ------------------------------------------
    // Write activation
    // ------------------------------------------

    task write_activation;
        input bank;
        input [1:0] addr;
        input [31:0] data;
    begin
        @(negedge clk);

        act_wr_en = 1;
        act_wr_bank = bank;
        act_wr_addr = addr;
        act_wr_data = data;

        @(negedge clk);

        act_wr_en = 0;
    end
    endtask

    // ------------------------------------------
    // Write all four weight words
    // ------------------------------------------

    task write_weights;
        input bank;
        integer i;
    begin
        for (i = 0; i < 4; i = i + 1) begin

            @(negedge clk);

            weight_wr_en = 1;
            weight_wr_bank = bank;
            weight_wr_addr = i;
            weight_wr_data = 32'h01010101;

            @(negedge clk);

            weight_wr_en = 0;
        end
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
    // Submit one tile
    // ------------------------------------------

    task submit_one_tile;
    begin
        wait(tile_ready);

        @(negedge clk);

        tile_submit = 1;

        @(negedge clk);

        tile_submit = 0;

        wait(!tile_ready);
    end
    endtask

    // ------------------------------------------
    // Submit N tiles
    // ------------------------------------------

    task submit_tiles;
        input integer count;
        integer i;
    begin
        for (i = 0; i < count; i = i + 1)
            submit_one_tile();
    end
    endtask

    // ------------------------------------------
    // Wait for completion
    // ------------------------------------------

    task wait_completion;
        integer timeout;
    begin
        timeout = 0;

        while (!result_valid && timeout < 3000) begin
            @(negedge clk);
            timeout = timeout + 1;
        end

        if (timeout >= 3000) begin
            $display("FAIL: Completion timeout");
            $fatal;
        end
    end
    endtask

    // ------------------------------------------
    // Main
    // ------------------------------------------

    initial begin

        $display("========================================");
        $display("DAY 30D: FULL-SYSTEM VERIFICATION");
        $display("========================================");

        reset_dut();

        // Prepare both activation banks
        write_activation(0, 0, 32'h04030201);
        write_activation(1, 0, 32'h04030201);

        // Prepare both weight banks
        write_weights(0);
        write_weights(1);

        $display("PASS: Both activation banks loaded");
        $display("PASS: Both weight banks loaded");

        // ======================================
        // JOB 1: Bank 0, two K tiles
        // ======================================

        acc_bank = 0;
        acc_base_addr = 0;
        k_tiles_total = 2;

        selected_act_bank = 0;
        selected_act_addr = 0;
        selected_weight_bank = 0;

        start_job();

        submit_tiles(2);

        wait_completion();

        if (accumulator_results !==
            {4{32'd20}}) begin

            $display("FAIL: Job 1 accumulator");
            $display("Actual: %h", accumulator_results);
            $fatal;
        end

        if (simd_results !== 32'h14141414) begin
            $display("FAIL: Job 1 SIMD result");
            $fatal;
        end

        if (error || !done || busy) begin
            $display("FAIL: Job 1 status");
            $fatal;
        end

        $display("PASS: Job 1 - two K tiles, bank 0");
        $display("PASS: Job 1 - INT32 result = 20");
        $display("PASS: Job 1 - SIMD output = 20");

        // ======================================
        // JOB 2: Bank 1, three K tiles
        // ======================================

        acc_bank = 1;
        acc_base_addr = 0;
        k_tiles_total = 3;

        selected_act_bank = 1;
        selected_act_addr = 0;
        selected_weight_bank = 1;

        start_job();

        submit_tiles(3);

        wait_completion();

        if (accumulator_results !==
            {4{32'd30}}) begin

            $display("FAIL: Job 2 accumulator");
            $display("Actual: %h", accumulator_results);
            $fatal;
        end

        if (simd_results !== 32'h1E1E1E1E) begin
            $display("FAIL: Job 2 SIMD result");
            $fatal;
        end

        if (error || !done || busy) begin
            $display("FAIL: Job 2 status");
            $fatal;
        end

        $display("PASS: Job 2 - three K tiles, bank 1");
        $display("PASS: Job 2 - INT32 result = 30");
        $display("PASS: Job 2 - SIMD output = 30");

        // ======================================
        // FINAL STATUS
        // ======================================

        repeat (3) @(negedge clk);

        if (busy || error) begin
            $display("FAIL: Final idle/error status");
            $fatal;
        end

        $display("PASS: Back-to-back jobs");
        $display("PASS: Final idle state");
        $display("========================================");
        $display("ALL DAY 30D TESTS PASSED");
        $display("========================================");

        $finish;
    end

endmodule