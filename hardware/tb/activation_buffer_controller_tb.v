`timescale 1ns/1ps

module activation_buffer_controller_tb;

    reg clk;
    reg rst;

    reg swap_req;
    reg fill_complete;
    reg compute_done;

    wire active_bank;
    wire fill_bank;

    wire swap_ack;

    wire [31:0] swap_count;

    integer successful_swaps;

    activation_buffer_controller dut (

        .clk(clk),
        .rst(rst),

        .swap_req(swap_req),
        .fill_complete(fill_complete),
        .compute_done(compute_done),

        .active_bank(active_bank),
        .fill_bank(fill_bank),

        .swap_ack(swap_ack),

        .swap_count(swap_count)

    );

    // 10 ns clock.
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    task check_banks;

        input expected_active;
        input expected_fill;

        begin

            #1;

            if (active_bank !== expected_active ||
                fill_bank !== expected_fill) begin

                $display(
                    "FAIL: Active=%b Fill=%b Expected Active=%b Fill=%b",
                    active_bank,
                    fill_bank,
                    expected_active,
                    expected_fill
                );

                $fatal;

            end

        end

    endtask

    task request_swap;

        begin

            @(negedge clk);

            swap_req = 1'b1;

            @(negedge clk);

            swap_req = 1'b0;

            #1;

        end

    endtask

    initial begin

        rst = 1'b1;

        swap_req = 0;
        fill_complete = 0;
        compute_done = 0;

        successful_swaps = 0;

        $display("");
        $display("======================================");
        $display("DAY 20: DOUBLE BUFFER CONTROLLER");
        $display("======================================");

        // --------------------------------
        // TEST 1: RESET
        // --------------------------------

        repeat (2) @(negedge clk);

        rst = 0;

        check_banks(0, 1);

        $display("TEST 1 PASS: Initial bank ownership");

        // --------------------------------
        // TEST 2: INCOMPLETE FILL
        // --------------------------------

        fill_complete = 0;
        compute_done = 1;

        request_swap();

        check_banks(0, 1);

        if (swap_ack !== 0) begin
            $display("FAIL: Swap occurred before fill completed");
            $fatal;
        end

        $display("TEST 2 PASS: Swap blocked during incomplete fill");

        // --------------------------------
        // TEST 3: ACTIVE COMPUTATION
        // --------------------------------

        fill_complete = 1;
        compute_done = 0;

        request_swap();

        check_banks(0, 1);

        if (swap_ack !== 0) begin
            $display("FAIL: Swap occurred during computation");
            $fatal;
        end

        $display("TEST 3 PASS: Swap blocked during computation");

        // --------------------------------
        // TEST 4: SAFE SWAP
        // --------------------------------

        fill_complete = 1;
        compute_done = 1;

        request_swap();

        check_banks(1, 0);

        if (swap_ack !== 1) begin
            $display("FAIL: Swap acknowledgement missing");
            $fatal;
        end

        successful_swaps = successful_swaps + 1;

        $display("TEST 4 PASS: First safe bank swap");

        // --------------------------------
        // TEST 5: ACKNOWLEDGEMENT PULSE
        // --------------------------------

        @(posedge clk);

        #1;

        if (swap_ack !== 0) begin
            $display("FAIL: Acknowledgement did not clear");
            $fatal;
        end

        $display("TEST 5 PASS: Single-cycle acknowledgement");

        // --------------------------------
        // TEST 6: SECOND SAFE SWAP
        // --------------------------------

        request_swap();

        check_banks(0, 1);

        if (swap_ack !== 1) begin
            $display("FAIL: Second swap acknowledgement missing");
            $fatal;
        end

        successful_swaps = successful_swaps + 1;

        $display("TEST 6 PASS: Second bank swap");

        // --------------------------------
        // TEST 7: SWAP COUNTER
        // --------------------------------

        if (swap_count !== 2) begin
            $display("FAIL: Incorrect swap counter");
            $fatal;
        end

        $display("TEST 7 PASS: Swap counter");

        // --------------------------------
        // TEST 8: REQUEST WITHOUT PERMISSION
        // --------------------------------

        fill_complete = 0;
        compute_done = 0;

        request_swap();

        check_banks(0, 1);

        if (swap_count !== 2) begin
            $display("FAIL: Invalid request changed counter");
            $fatal;
        end

        $display("TEST 8 PASS: Invalid request rejected");

        // --------------------------------
        // FINAL SUMMARY
        // --------------------------------

        $display("");
        $display("======================================");
        $display("DAY 20 VERIFICATION SUMMARY");
        $display("======================================");

        $display("Successful swaps: %0d", swap_count);

        $display("======================================");
        $display("ALL DAY 20 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin

        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;

    end

endmodule