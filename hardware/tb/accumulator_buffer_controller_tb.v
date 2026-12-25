`timescale 1ns/1ps

module accumulator_buffer_controller_tb;

    reg clk;
    reg rst;

    reg swap_req;
    reg write_complete;
    reg drain_complete;

    wire compute_bank;
    wire drain_bank;

    wire swap_ack;
    wire [31:0] swap_count;

    accumulator_buffer_controller dut (

        .clk(clk),
        .rst(rst),

        .swap_req(swap_req),
        .write_complete(write_complete),
        .drain_complete(drain_complete),

        .compute_bank(compute_bank),
        .drain_bank(drain_bank),

        .swap_ack(swap_ack),
        .swap_count(swap_count)

    );

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    task check_banks;

        input expected_compute;
        input expected_drain;

        begin

            #1;

            if (
                compute_bank !== expected_compute ||
                drain_bank !== expected_drain
            ) begin

                $display("FAIL: Incorrect bank ownership");

                $display(
                    "Compute=%b Drain=%b Expected=%b/%b",
                    compute_bank,
                    drain_bank,
                    expected_compute,
                    expected_drain
                );

                $fatal;

            end

        end

    endtask

    initial begin

        rst = 1;

        swap_req = 0;
        write_complete = 0;
        drain_complete = 0;

        $display("");
        $display("======================================");
        $display("DAY 24: ACCUMULATOR BANK CONTROLLER");
        $display("======================================");

        repeat (2) @(negedge clk);

        rst = 0;

        // TEST 1: RESET

        check_banks(0, 1);

        $display("TEST 1 PASS: Initial bank ownership");

        // TEST 2: REQUEST WITH INCOMPLETE WRITE

        @(negedge clk);

        swap_req = 1;
        write_complete = 0;
        drain_complete = 1;

        repeat (2) begin

            @(posedge clk);
            #1;

            if (compute_bank !== 0 || swap_ack !== 0)
                $fatal(1, "TEST 2 FAIL");

        end

        $display("TEST 2 PASS: Swap waits for write completion");

        // TEST 3: WRITE COMPLETE, DRAIN STILL ACTIVE

        @(negedge clk);

        write_complete = 1;
        drain_complete = 0;

        repeat (2) begin

            @(posedge clk);
            #1;

            if (compute_bank !== 0 || swap_ack !== 0)
                $fatal(1, "TEST 3 FAIL");

        end

        $display("TEST 3 PASS: Swap waits for drain completion");

        // TEST 4: BOTH OPERATIONS COMPLETE

        @(negedge clk);

        drain_complete = 1;

        @(posedge clk);
        #1;

        if (
            compute_bank !== 1 ||
            drain_bank !== 0 ||
            swap_ack !== 1 ||
            swap_count !== 1
        ) begin

            $display("TEST 4 FAIL: First safe swap");
            $fatal;

        end

        $display("TEST 4 PASS: First safe swap");

        // TEST 5: HELD REQUEST MUST NOT REPEAT

        repeat (4) begin

            @(posedge clk);
            #1;

            if (
                compute_bank !== 1 ||
                swap_ack !== 0 ||
                swap_count !== 1
            ) begin

                $display("TEST 5 FAIL: Repeated swap");
                $fatal;

            end

        end

        $display("TEST 5 PASS: No repeated swaps");

        // TEST 6: REARM AND SECOND SWAP

        @(negedge clk);

        swap_req = 0;

        @(posedge clk);
        #1;

        @(negedge clk);

        swap_req = 1;

        @(posedge clk);
        #1;

        if (
            compute_bank !== 0 ||
            drain_bank !== 1 ||
            swap_ack !== 1 ||
            swap_count !== 2
        ) begin

            $display("TEST 6 FAIL: Second safe swap");
            $fatal;

        end

        $display("TEST 6 PASS: Second safe swap");

        // TEST 7: SECOND REQUEST HELD HIGH

        repeat (3) begin

            @(posedge clk);
            #1;

            if (
                compute_bank !== 0 ||
                swap_ack !== 0 ||
                swap_count !== 2
            ) begin

                $display("TEST 7 FAIL: Repeated second swap");
                $fatal;

            end

        end

        $display("TEST 7 PASS: Second request executes once");

        // TEST 8: REQUEST REARMING

        @(negedge clk);

        swap_req = 0;

        @(posedge clk);
        #1;

        @(negedge clk);

        swap_req = 1;

        write_complete = 0;
        drain_complete = 1;

        @(posedge clk);
        #1;

        if (
            compute_bank !== 0 ||
            swap_count !== 2
        ) begin

            $display("TEST 8 FAIL: Unexpected swap");
            $fatal;

        end

        $display("TEST 8 PASS: New request waits for completion");

        // SUMMARY

        $display("");
        $display("======================================");
        $display("DAY 24 VERIFICATION SUMMARY");
        $display("======================================");

        $display("Successful swaps: %0d", swap_count);

        $display("======================================");
        $display("ALL DAY 24 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin

        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;

    end

endmodule