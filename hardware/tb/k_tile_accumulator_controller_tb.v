`timescale 1ns/1ps

module k_tile_accumulator_controller_tb;

    reg clk, rst;
    reg start, bank;
    reg [3:0] base_addr;
    reg [7:0] k_tiles_total;

    reg tile_valid;
    wire tile_ready;

    reg [127:0] tile_weights;
    reg [31:0] tile_activation;

    wire busy, done, error;
    wire [127:0] final_results;

    integer timeout;

    k_tile_accumulator_controller dut (
        .clk(clk),
        .rst(rst),
        .start(start),
        .bank(bank),
        .base_addr(base_addr),
        .k_tiles_total(k_tiles_total),
        .tile_valid(tile_valid),
        .tile_ready(tile_ready),
        .tile_weights(tile_weights),
        .tile_activation(tile_activation),
        .busy(busy),
        .done(done),
        .error(error),
        .final_results(final_results)
    );

    always #5 clk = ~clk;

    // ---------------------------------------
    // Send one K tile
    // ---------------------------------------
    task send_tile;
        input [31:0] activation;
        input [127:0] weights;
        begin
            timeout = 0;

            while (tile_ready !== 1'b1 && timeout < 100) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 100) begin
                $display("FAIL: Tile ready timeout");
                $fatal;
            end

            @(negedge clk);
            tile_activation = activation;
            tile_weights = weights;
            tile_valid = 1'b1;

            @(negedge clk);
            tile_valid = 1'b0;
        end
    endtask

    // ---------------------------------------
    // Wait for job completion
    // ---------------------------------------
    task wait_done;
        begin
            timeout = 0;

            while (done !== 1'b1 && timeout < 200) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 200) begin
                $display("FAIL: Job completion timeout");
                $fatal;
            end

            if (error) begin
                $display("FAIL: Unexpected controller error");
                $fatal;
            end
        end
    endtask

    // ---------------------------------------
    // Start a job
    // ---------------------------------------
    task start_job;
        input selected_bank;
        input [3:0] selected_base;
        input [7:0] tile_count;
        begin
            @(negedge clk);

            bank = selected_bank;
            base_addr = selected_base;
            k_tiles_total = tile_count;
            start = 1'b1;

            @(negedge clk);
            start = 1'b0;
        end
    endtask

    // ---------------------------------------
    // Verify final result
    // ---------------------------------------
    task check_result;
        input [31:0] expected;
        input [255:0] test_name;
        begin
            if (final_results !== {
                expected, expected, expected, expected
            }) begin
                $display("FAIL: %0s", test_name);
                $display("Expected: %h",
                    {expected, expected, expected, expected});
                $display("Actual:   %h", final_results);
                $fatal;
            end

            $display("PASS: %0s", test_name);
        end
    endtask

    initial begin

        clk = 0;
        rst = 1;

        start = 0;
        bank = 0;
        base_addr = 0;
        k_tiles_total = 1;

        tile_valid = 0;
        tile_weights = 0;
        tile_activation = 0;

        repeat (3) @(negedge clk);
        rst = 0;

        // =====================================
        // TEST 1: Three K tiles
        // =====================================

        start_job(0, 0, 3);

        send_tile(32'h04030201, {16{8'h01}}); // 10
        send_tile(32'h08070605, {16{8'h01}}); // 26
        send_tile(32'h0C0B0A09, {16{8'h01}}); // 42

        wait_done();

        // 10 + 26 + 42 = 78
        check_result(32'd78, "Three K-tile accumulation");

        // =====================================
        // TEST 2: First tile overwrites stale data
        // =====================================

        start_job(0, 0, 1);

        send_tile(32'h04030201, {16{8'h01}});

        wait_done();

        // Previous contents were 78.
        // First tile must overwrite them with 10.
        check_result(32'd10, "First tile overwrites stale accumulator");

        // =====================================
        // TEST 3: Nonzero accumulator address
        // =====================================

        start_job(0, 4, 2);

        send_tile(32'h04030201, {16{8'h01}});
        send_tile(32'h08070605, {16{8'h01}});

        wait_done();

        check_result(32'd36, "Nonzero accumulator base address");

        // =====================================
        // TEST 4: Invalid address
        // =====================================

        @(negedge clk);

        base_addr = 13;
        k_tiles_total = 1;
        start = 1;

        @(negedge clk);
        start = 0;

        if (error !== 1'b1) begin
            $display("FAIL: Invalid address not rejected");
            $fatal;
        end

        $display("PASS: Invalid accumulator address rejected");

        // =====================================
        // TEST 5: Reset during active job
        // =====================================

        start_job(0, 0, 3);

        // Wait until controller accepts job.
        timeout = 0;

        while (tile_ready !== 1'b1 && timeout < 100) begin
            @(negedge clk);
            timeout = timeout + 1;
        end

        if (timeout >= 100) begin
            $display("FAIL: Could not enter tile wait state");
            $fatal;
        end

        // Reset before sending a tile.
        @(negedge clk);
        rst = 1;

        repeat (2) @(negedge clk);
        rst = 0;

        @(negedge clk);

        if (busy !== 1'b0 || done !== 1'b0) begin
            $display("FAIL: Reset did not clear controller status");
            $fatal;
        end

        $display("PASS: Reset aborts active operation");

        // =====================================
        // TEST 6: Bank isolation
        // =====================================

        // Bank 0 result = 10 + 26 = 36
        start_job(0, 0, 2);

        send_tile(32'h04030201, {16{8'h01}});
        send_tile(32'h08070605, {16{8'h01}});

        wait_done();
        check_result(32'd36, "Bank 0 accumulation");

        // Bank 1 result = 20 + 52 = 72
        start_job(1, 0, 2);

        send_tile(32'h08060402, {16{8'h01}});
        send_tile(32'h100E0C0A, {16{8'h01}});

        wait_done();
        check_result(32'd72, "Bank 1 accumulation");

        // =====================================
        // TEST 7: Recovery and back-to-back jobs
        // =====================================

        start_job(0, 8, 1);

        send_tile(32'h04030201, {16{8'h01}});

        wait_done();
        check_result(32'd10, "Recovery after reset");

        start_job(0, 8, 1);

        send_tile(32'h08070605, {16{8'h01}});

        wait_done();
        check_result(32'd26, "Back-to-back job");

        // =====================================

        $display("");
        $display("======================================");
        $display("ALL DAY 29 PART 3C TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin
        #50000;
        $display("FAIL: Global simulation timeout");
        $fatal;
    end

endmodule