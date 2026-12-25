
`timescale 1ns/1ps

module simd_accumulator_integration_tb;

    reg clk, rst;

    reg wr_en, wr_bank;
    reg [3:0] wr_addr;
    reg signed [31:0] wr_data;

    reg start, rd_bank;
    reg [3:0] base_addr;

    reg [127:0] bias_in;
    reg [127:0] multiplier_in;
    reg [23:0] shift_in;
    reg [3:0] relu_enable;

    wire busy;
    wire result_valid;
    wire request_error;
    wire write_blocked;
    wire [31:0] output_data;

    integer errors;

    simd_accumulator_integration dut (

        .clk(clk),
        .rst(rst),

        .wr_en(wr_en),
        .wr_bank(wr_bank),
        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .start(start),
        .rd_bank(rd_bank),
        .base_addr(base_addr),

        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),

        .busy(busy),
        .result_valid(result_valid),
        .request_error(request_error),
        .write_blocked(write_blocked),

        .output_data(output_data)

    );

    always #5 clk = ~clk;

    task write_value;
        input bank;
        input [3:0] address;
        input signed [31:0] value;

        begin
            @(negedge clk);
            wr_en = 1;
            wr_bank = bank;
            wr_addr = address;
            wr_data = value;

            @(negedge clk);
            wr_en = 0;
        end
    endtask

    task launch;
        input bank;
        input [3:0] address;

        begin
            @(negedge clk);
            rd_bank = bank;
            base_addr = address;
            start = 1;

            @(negedge clk);
            start = 0;
        end
    endtask

    task wait_result;
        input [31:0] expected;

        integer timeout;

        begin
            timeout = 0;

            while (!result_valid && timeout < 20) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (!result_valid) begin
                $display("FAIL: Result timeout");
                errors = errors + 1;
            end
            else if (output_data !== expected) begin
                $display("FAIL: Expected %h Actual %h",
                         expected, output_data);
                errors = errors + 1;
            end
            else begin
                $display("PASS: Output %h", output_data);
            end
        end
    endtask

    initial begin

        clk = 0;
        rst = 1;

        wr_en = 0;
        wr_bank = 0;
        wr_addr = 0;
        wr_data = 0;

        start = 0;
        rd_bank = 0;
        base_addr = 0;

        bias_in = 0;
        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };
        shift_in = 0;
        relu_enable = 0;

        errors = 0;

        repeat (3) @(negedge clk);
        rst = 0;

        // ------------------------------------
        // Initialize both banks
        // ------------------------------------

        write_value(0, 0, 10);
        write_value(0, 1, 20);
        write_value(0, 2, 30);
        write_value(0, 3, 40);

        write_value(1, 0, 50);
        write_value(1, 1, 60);
        write_value(1, 2, 70);
        write_value(1, 3, 80);

        // ------------------------------------
        // TEST 1: Normal operation
        // ------------------------------------

        launch(0, 0);
        wait_result(32'h281E140A);

        $display("PASS: Normal processing");

        // ------------------------------------
        // TEST 2: Invalid address
        // ------------------------------------

        @(negedge clk);
        base_addr = 13;
        start = 1;

        @(negedge clk);
        start = 0;

        if (request_error)
            $display("PASS: Invalid address rejected");
        else begin
            $display("FAIL: Invalid address accepted");
            errors = errors + 1;
        end

        // ------------------------------------
        // TEST 3: Start while busy
        // ------------------------------------

        launch(0, 0);

        // Allow the request to enter the controller.
        @(negedge clk);

        start = 1;

        @(negedge clk);
        start = 0;

        if (request_error)
            $display("PASS: Busy request rejected");
        else begin
            $display("FAIL: Busy request not rejected");
            errors = errors + 1;
        end

        wait_result(32'h281E140A);

        // ------------------------------------
        // TEST 4: Write protection
        // ------------------------------------

        launch(0, 0);

        @(negedge clk);

        wr_en = 1;
        wr_bank = 0;
        wr_addr = 0;
        wr_data = 999;

        @(negedge clk);

        wr_en = 0;

        if (write_blocked)
            $display("PASS: Active bank write blocked");
        else begin
            $display("FAIL: Active bank write not blocked");
            errors = errors + 1;
        end

        wait_result(32'h281E140A);

        // ------------------------------------
        // TEST 5: Other bank remains writable
        // ------------------------------------

        launch(0, 0);

        @(negedge clk);

        wr_en = 1;
        wr_bank = 1;
        wr_addr = 4;
        wr_data = 1234;

        @(negedge clk);

        wr_en = 0;

        if (!write_blocked)
            $display("PASS: Inactive bank write allowed");
        else begin
            $display("FAIL: Inactive bank write blocked");
            errors = errors + 1;
        end

        wait_result(32'h281E140A);

        // ------------------------------------
        // TEST 6: Reset during active request
        // ------------------------------------

        launch(0, 0);

        @(negedge clk);
        rst = 1;

        @(negedge clk);
        rst = 0;

        if (!busy && !result_valid)
            $display("PASS: Reset aborts active transaction");
        else begin
            $display("FAIL: Reset did not clear controller");
            errors = errors + 1;
        end

        // ------------------------------------
        // TEST 7: Recovery after reset
        // ------------------------------------

        launch(1, 0);
        wait_result(32'h50463C32);

        $display("PASS: Recovery after reset");

        // ------------------------------------
        // SUMMARY
        // ------------------------------------

        $display("");
        $display("======================================");
        $display("DAY 28 HARDENING RESULTS");
        $display("======================================");

        if (errors == 0)
            $display("ALL DAY 28 TESTS PASSED");
        else begin
            $display("FAILED TESTS: %0d", errors);
            $fatal(1);
        end

        $finish;

    end

endmodule