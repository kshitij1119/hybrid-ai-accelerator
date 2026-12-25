`timescale 1ns/1ps

module accelerator_k_tile_python_reference_tb;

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
    reg [7:0] k_tiles_total = 3;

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

    reg [31:0] activation_vectors [0:2];
    reg [127:0] expected_vectors [0:0];

    integer i;
    integer timeout;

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

    // ----------------------------------------
    // Reset
    // ----------------------------------------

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

    // ----------------------------------------
    // Write activation
    // ----------------------------------------

    task write_activation;
        input [1:0] addr;
        input [31:0] data;
    begin
        @(negedge clk);

        act_wr_en = 1;
        act_wr_bank = 0;
        act_wr_addr = addr;
        act_wr_data = data;

        @(negedge clk);

        act_wr_en = 0;
    end
    endtask

    // ----------------------------------------
    // Write weight bank
    // ----------------------------------------

    task write_weight_bank;
        input bank;
        input [31:0] data;
        integer j;
    begin
        for (j = 0; j < 4; j = j + 1) begin

            @(negedge clk);

            weight_wr_en = 1;
            weight_wr_bank = bank;
            weight_wr_addr = j;
            weight_wr_data = data;

            @(negedge clk);

            weight_wr_en = 0;
        end
    end
    endtask

    // ----------------------------------------
    // Start accelerator
    // ----------------------------------------

    task start_job;
    begin
        @(negedge clk);

        start = 1;

        @(negedge clk);

        start = 0;

        wait(busy);
    end
    endtask

    // ----------------------------------------
    // Submit K tile
    // ----------------------------------------

    task submit_k_tile;
        input [1:0] act_addr;
        input weight_bank;
    begin

        selected_act_bank = 0;
        selected_act_addr = act_addr;
        selected_weight_bank = weight_bank;

        wait(tile_ready);

        @(negedge clk);

        tile_submit = 1;

        @(negedge clk);

        tile_submit = 0;

        wait(!tile_ready);
    end
    endtask

    // ----------------------------------------
    // Wait for result
    // ----------------------------------------

    task wait_result;
    begin

        timeout = 0;

        while (!result_valid && timeout < 3000) begin
            @(negedge clk);
            timeout = timeout + 1;
        end

        if (timeout >= 3000) begin
            $display("FAIL: Accelerator timeout");
            $fatal;
        end
    end
    endtask

    // ----------------------------------------
    // Main
    // ----------------------------------------

    initial begin

        $display("========================================");
        $display("DAY 30E: PYTHON VS RTL");
        $display("========================================");

        $readmemh(
            "hardware/test_vectors/day30e/activations.hex",
            activation_vectors
        );

        $readmemh(
            "hardware/test_vectors/day30e/expected.hex",
            expected_vectors
        );

        reset_dut();

        // Load activation vectors.
        for (i = 0; i < 3; i = i + 1)
            write_activation(i, activation_vectors[i]);

        // Weight bank 0 = +3.
        write_weight_bank(0, 32'h03030303);

        // Weight bank 1 = -2.
        write_weight_bank(1, 32'hFEFEFEFE);

        $display("PASS: Python activation vectors loaded");
        $display("PASS: Signed weight banks loaded");

        // Configure job.
        acc_bank = 0;
        acc_base_addr = 0;
        k_tiles_total = 3;

        start_job();

        // Tile 0: activation address 0, weight +3.
        submit_k_tile(0, 0);

        // Tile 1: activation address 1, weight -2.
        submit_k_tile(1, 1);

        // Tile 2: activation address 2, weight +3.
        submit_k_tile(2, 0);

        wait_result();

        $display("----------------------------------------");
        $display("RTL accumulator: %h", accumulator_results);
        $display("Python expected: %h", expected_vectors[0]);
        $display("RTL SIMD output: %h", simd_results);
        $display("----------------------------------------");

        if (accumulator_results !== expected_vectors[0]) begin
            $display("FAIL: Python/RTL accumulator mismatch");
            $fatal;
        end

        $display("PASS: INT32 accumulator matches Python");

        if (simd_results !== 32'h2E2E2E2E) begin
            $display("FAIL: SIMD output mismatch");
            $fatal;
        end

        $display("PASS: SIMD output matches Python");

        if (error || !done || !result_valid || busy) begin
            $display("FAIL: Final status mismatch");
            $fatal;
        end

        $display("PASS: Completion and error status");

        $display("========================================");
        $display("ALL DAY 30E TESTS PASSED");
        $display("========================================");

        $finish;
    end

endmodule