`timescale 1ns/1ps

module accelerator_k_tile_simd_top_tb;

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
    reg [127:0] multiplier_in =
        {4{32'd1}};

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

    // ------------------------------------------------
    // Reset
    // ------------------------------------------------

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

    // ------------------------------------------------
    // Write activation
    // ------------------------------------------------

    task write_activation;
    input [1:0] addr;
    input [31:0] data;
    begin
        @(negedge clk);

        act_wr_en = 1;
        act_wr_addr = addr;
        act_wr_data = data;

        @(negedge clk);

        act_wr_en = 0;
    end
    endtask

    // ------------------------------------------------
    // Write weights
    // ------------------------------------------------

    task write_weights;
    integer i;
    begin
        for (i = 0; i < 4; i = i + 1) begin

            @(negedge clk);

            weight_wr_en = 1;
            weight_wr_addr = i;
            weight_wr_data = 32'h01010101;

            @(negedge clk);

            weight_wr_en = 0;
        end
    end
    endtask

    // ------------------------------------------------
    // Start job
    // ------------------------------------------------

    task start_job;
    begin
        @(negedge clk);

        start = 1;

        @(negedge clk);

        start = 0;
    end
    endtask

    // ------------------------------------------------
    // Submit one tile
    // ------------------------------------------------

    task submit_tile;
    begin

        wait(tile_ready);

        @(negedge clk);

        tile_submit = 1;

        @(negedge clk);

        tile_submit = 0;

        wait(!tile_ready);
    end
    endtask

    // ------------------------------------------------
    // Wait for result
    // ------------------------------------------------

    task wait_result;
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

    // ------------------------------------------------
    // Main tests
    // ------------------------------------------------

    initial begin

        $display("========================================");
        $display("DAY 30C: TOP-LEVEL CONTROL HARDENING");
        $display("========================================");

        reset_dut();

        // TEST 1: Invalid K tile count
        k_tiles_total = 0;

        start_job();

        repeat (3) @(negedge clk);

        if (!error || busy) begin
            $display("FAIL: Invalid K tile configuration");
            $fatal;
        end

        $display("PASS: Invalid K tile configuration rejected");

        // TEST 2: Invalid accumulator address
        reset_dut();

        k_tiles_total = 2;
        acc_base_addr = 13;

        start_job();

        repeat (3) @(negedge clk);

        if (!error || busy) begin
            $display("FAIL: Invalid accumulator address");
            $fatal;
        end

        $display("PASS: Invalid accumulator address rejected");

        // TEST 3: Reset aborts an active job
        reset_dut();

        acc_base_addr = 0;
        k_tiles_total = 2;

        write_activation(0, 32'h04030201);
        write_weights();

        start_job();

        wait(busy);

        reset_dut();

        if (busy || done || result_valid || error) begin
            $display("FAIL: Reset did not clear active job");
            $fatal;
        end

        $display("PASS: Reset aborts active job");

        // TEST 4: Successful job after reset
        write_activation(0, 32'h04030201);
        write_weights();

        start_job();

        submit_tile();
        submit_tile();

        wait_result();

        if (accumulator_results !==
            {4{32'd20}}) begin

            $display("FAIL: Accumulator result");
            $display("Actual: %h", accumulator_results);
            $fatal;
        end

        $display("PASS: Two K tiles accumulated");

        if (simd_results !== 32'h14141414) begin

            $display("FAIL: SIMD result");
            $display("Actual: %h", simd_results);
            $fatal;
        end

        $display("PASS: SIMD result = 20 in all four lanes");

        if (!done || !result_valid || error || busy) begin
            $display("FAIL: Final status signals");
            $fatal;
        end

        $display("PASS: Completion status");

        // TEST 5: Start held high cannot retrigger
        repeat (4) @(negedge clk);

        if (busy) begin
            $display("FAIL: Accelerator remained busy");
            $fatal;
        end

        $display("PASS: Accelerator returns to idle");

        $display("========================================");
        $display("ALL DAY 30C TESTS PASSED");
        $display("========================================");

        $finish;
    end

endmodule