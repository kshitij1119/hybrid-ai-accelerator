`timescale 1ns/1ps

module weight_buffer_controller_tb;

    reg clk;
    reg rst;

    reg swap_req;
    reg fill_complete;
    reg compute_done;

    wire active_bank;
    wire fill_bank;
    wire swap_ack;

    wire [31:0] swap_count;

    weight_buffer_controller dut (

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

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    task check_banks;

        input expected_active;
        input expected_fill;

        begin

            #1;

            if (
                active_bank !== expected_active ||
                fill_bank !== expected_fill
            ) begin

                $display("FAIL: Incorrect bank ownership");

                $display(
                    "Active=%b Fill=%b Expected=%b/%b",
                    active_bank,
                    fill_bank,
                    expected_active,
                    expected_fill
                );

                $fatal;

            end

        end

    endtask

    task check_no_swap;

        input expected_active;

        begin

            @(posedge clk);
            #1;

            if (active_bank !== expected_active) begin
                $display("FAIL: Unexpected bank swap");
                $fatal;
            end

            if (swap_ack !== 0) begin
                $display("FAIL: Unexpected acknowledgement");
                $fatal;
            end

        end

    endtask

    initial begin

        rst = 1;

        swap_req = 0;
        fill_complete = 0;
        compute_done = 0;

        $display("");
        $display("======================================");
        $display("DAY 22: WEIGHT BUFFER CONTROLLER");
        $display("======================================");

        repeat (2) @(negedge clk);

        rst = 0;

        // TEST 1: RESET

        check_banks(0, 1);

        $display("TEST 1 PASS: Initial bank ownership");

        // TEST 2: REQUEST WHILE FILL INCOMPLETE

        @(negedge clk);

        swap_req = 1;
        fill_complete = 0;
        compute_done = 1;

        repeat (2) begin
            check_no_swap(0);
        end

        $display("TEST 2 PASS: Pending request waits for fill");

        // TEST 3: FILL COMPLETE BUT COMPUTATION ACTIVE

        @(negedge clk);

        fill_complete = 1;
        compute_done = 0;

        repeat (2) begin
            check_no_swap(0);
        end

        $display("TEST 3 PASS: Swap blocked during computation");

        // TEST 4: BOTH CONDITIONS SATISFIED

        @(negedge clk);

        compute_done = 1;

        @(posedge clk);
        #1;

        if (active_bank !== 1 ||
            fill_bank !== 0 ||
            swap_ack !== 1) begin

            $display("FAIL: First safe swap");
            $fatal;

        end

        if (swap_count !== 1) begin
            $display("FAIL: First swap counter");
            $fatal;
        end

        $display("TEST 4 PASS: Pending request executed");

        // TEST 5: REQUEST HELD HIGH

        repeat (4) begin

            @(posedge clk);
            #1;

            if (swap_ack !== 0 ||
                active_bank !== 1 ||
                swap_count !== 1) begin

                $display("FAIL: Repeated swap while request held");
                $fatal;

            end

        end

        $display("TEST 5 PASS: No repeated swaps");

        // TEST 6: REQUEST REARMING

        @(negedge clk);

        swap_req = 0;

        @(posedge clk);
        #1;

        @(negedge clk);

        swap_req = 1;

        @(posedge clk);
        #1;

        if (active_bank !== 0 ||
            swap_ack !== 1 ||
            swap_count !== 2) begin

            $display("FAIL: Second request was not accepted");
            $fatal;

        end

        $display("TEST 6 PASS: Controller rearms after request LOW");

        // TEST 7: SECOND REQUEST HELD HIGH

        repeat (3) begin

            @(posedge clk);
            #1;

            if (active_bank !== 0 ||
                swap_ack !== 0 ||
                swap_count !== 2) begin

                $display("FAIL: Second request repeated");
                $fatal;

            end

        end

        $display("TEST 7 PASS: Second request executes only once");

        // TEST 8: REQUEST REQUIRES REARMING

        // Keep request HIGH and change completion signals.
        fill_complete = 0;
        compute_done = 0;

        repeat (2) begin

            @(posedge clk);
            #1;

            if (active_bank !== 0 ||
                swap_count !== 2) begin

                $display("FAIL: Unexpected third swap");
                $fatal;

            end

        end

        $display("TEST 8 PASS: No unauthorized third swap");

        // SUMMARY

        $display("");
        $display("======================================");
        $display("DAY 22 VERIFICATION SUMMARY");
        $display("======================================");

        $display("Successful swaps: %0d", swap_count);

        $display("======================================");
        $display("ALL DAY 22 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin

        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;

    end

endmodule