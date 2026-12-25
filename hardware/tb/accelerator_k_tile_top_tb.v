
`timescale 1ns/1ps

module accelerator_k_tile_top_tb;

    reg clk, rst;

    reg act_wr_en;
    reg act_wr_bank;
    reg [1:0] act_wr_addr;
    reg [31:0] act_wr_data;

    reg weight_wr_en;
    reg weight_wr_bank;
    reg [1:0] weight_wr_addr;
    reg [31:0] weight_wr_data;

    reg start;
    reg acc_bank;
    reg [3:0] acc_base_addr;
    reg [7:0] k_tiles_total;

    reg tile_submit;
    reg selected_act_bank;
    reg [1:0] selected_act_addr;
    reg selected_weight_bank;

    wire tile_ready;
    wire busy, done, error;
    wire [127:0] final_results;

    integer timeout;
    integer i;

    accelerator_k_tile_top dut (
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

        .tile_ready(tile_ready),

        .busy(busy),
        .done(done),
        .error(error),

        .final_results(final_results)
    );

    always #5 clk = ~clk;

    // -----------------------------------------
    // Write activation buffer
    // -----------------------------------------

    task write_activation;
        input [1:0] address;
        input [31:0] data;
        begin
            @(negedge clk);
            act_wr_en = 1;
            act_wr_bank = 0;
            act_wr_addr = address;
            act_wr_data = data;

            @(negedge clk);
            act_wr_en = 0;
        end
    endtask

    // -----------------------------------------
    // Write weight buffer
    // -----------------------------------------

    task write_weight;
        input [1:0] address;
        input [31:0] data;
        begin
            @(negedge clk);
            weight_wr_en = 1;
            weight_wr_bank = 0;
            weight_wr_addr = address;
            weight_wr_data = data;

            @(negedge clk);
            weight_wr_en = 0;
        end
    endtask

    // -----------------------------------------
    // Load all four weight words
    // -----------------------------------------

    task load_weights;
        input [31:0] word_data;
        begin
            for (i = 0; i < 4; i = i + 1)
                write_weight(i[1:0], word_data);
        end
    endtask

    // -----------------------------------------
    // Start accelerator job
    // -----------------------------------------

    task start_job;
        begin
            @(negedge clk);

            start = 1;

            @(negedge clk);
            start = 0;
        end
    endtask

    // -----------------------------------------
    // Submit one tile
    // -----------------------------------------

    task submit_tile;
        input [31:0] activation;
        begin

            write_activation(0, activation);

            timeout = 0;

            while (tile_ready !== 1'b1 && timeout < 200) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 200) begin
                $display("FAIL: Tile-ready timeout");
                $fatal;
            end

            @(negedge clk);
            tile_submit = 1;

            @(negedge clk);
            tile_submit = 0;

        end
    endtask

    // -----------------------------------------
    // Wait for completion
    // -----------------------------------------

    task wait_done;
        begin
            timeout = 0;

            while (done !== 1'b1 && timeout < 500) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 500) begin
                $display("FAIL: Completion timeout");
                $fatal;
            end

            if (error) begin
                $display("FAIL: Unexpected error");
                $fatal;
            end
        end
    endtask

    // -----------------------------------------
    // Check result
    // -----------------------------------------

    task check_result;
        input [31:0] expected;
        begin
            if (final_results !== {
                expected, expected, expected, expected
            }) begin
                $display("FAIL: Result mismatch");
                $display("Expected: %h",
                    {expected, expected, expected, expected});
                $display("Actual:   %h", final_results);
                $fatal;
            end

            $display("PASS: Result = %0d for all four outputs",
                     expected);
        end
    endtask

    // =========================================
    // MAIN TEST
    // =========================================

    initial begin

        clk = 0;
        rst = 1;

        act_wr_en = 0;
        act_wr_bank = 0;
        act_wr_addr = 0;
        act_wr_data = 0;

        weight_wr_en = 0;
        weight_wr_bank = 0;
        weight_wr_addr = 0;
        weight_wr_data = 0;

        start = 0;
        acc_bank = 0;
        acc_base_addr = 0;
        k_tiles_total = 2;

        tile_submit = 0;
        selected_act_bank = 0;
        selected_act_addr = 0;
        selected_weight_bank = 0;

        repeat (3) @(negedge clk);
        rst = 0;

        // TEST 1: Load weight buffer

        load_weights(32'h01010101);

        $display("PASS: Weight buffer loading");

        // TEST 2: Start job

        start_job();

        // TEST 3: First K tile
        // Activation = [1,2,3,4]
        // Expected contribution = 10

        submit_tile(32'h04030201);

        $display("PASS: First activation tile submitted");

        // TEST 4: Second K tile
        // Activation = [5,6,7,8]
        // Expected contribution = 26

        submit_tile(32'h08070605);

        $display("PASS: Second activation tile submitted");

        // TEST 5: Final accumulation

        wait_done();

        check_result(32'd36);

        $display("PASS: Accelerator completion");

        // TEST 6: Error status

        if (error !== 1'b0) begin
            $display("FAIL: Unexpected error flag");
            $fatal;
        end

        $display("PASS: No integration errors");

        $display("");
        $display("========================================");
        $display("ALL DAY 30A INTEGRATION TESTS PASSED");
        $display("========================================");

        $finish;

    end

    initial begin
        #100000;
        $display("FAIL: Global simulation timeout");
        $fatal;
    end

endmodule