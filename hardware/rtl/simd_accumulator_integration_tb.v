
`timescale 1ns/1ps

module simd_accumulator_integration_tb;

    reg clk;
    reg rst;

    reg wr_en;
    reg wr_bank;
    reg [3:0] wr_addr;
    reg signed [31:0] wr_data;

    reg start;
    reg rd_bank;
    reg [3:0] base_addr;

    reg [127:0] bias_in;
    reg [127:0] multiplier_in;
    reg [23:0] shift_in;
    reg [3:0] relu_enable;

    wire busy;
    wire result_valid;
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

    task launch_and_check;

        input bank;
        input [3:0] address;
        input [31:0] expected;

        begin

            @(negedge clk);

            rd_bank = bank;
            base_addr = address;

            start = 1;

            @(negedge clk);

            start = 0;

            wait(result_valid == 1);

            #1;

            if (output_data !== expected) begin

                $display(
                    "FAIL: Expected %h Actual %h",
                    expected,
                    output_data
                );

                errors = errors + 1;

            end else begin

                $display(
                    "PASS: Bank %0d Base %0d Output %h",
                    bank,
                    address,
                    output_data
                );

            end

            @(negedge clk);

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

        // Multiplier = 1 in all lanes.
        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        // No shift.
        shift_in = 0;

        // No ReLU.
        relu_enable = 0;

        errors = 0;

        repeat(3) @(negedge clk);

        rst = 0;

        // -----------------------------------------
        // TEST 1: Populate bank 0
        // -----------------------------------------

        write_value(0, 0, 10);
        write_value(0, 1, 20);
        write_value(0, 2, 30);
        write_value(0, 3, 40);

        // -----------------------------------------
        // TEST 2: Populate bank 1
        // -----------------------------------------

        write_value(1, 0, 50);
        write_value(1, 1, 60);
        write_value(1, 2, 70);
        write_value(1, 3, 80);

        // -----------------------------------------
        // TEST 3: Bank 0 processing
        // -----------------------------------------

        launch_and_check(
            0, 0, 32'h281E140A
        );

        // -----------------------------------------
        // TEST 4: Bank 1 processing
        // -----------------------------------------

        launch_and_check(
            1, 0, 32'h50463C32
        );

        // -----------------------------------------
        // TEST 5: Consecutive processing
        // -----------------------------------------

        launch_and_check(
            0, 0, 32'h281E140A
        );

        // -----------------------------------------
        // TEST 6: Different base address
        // -----------------------------------------

        write_value(0, 4, 5);
        write_value(0, 5, 15);
        write_value(0, 6, 25);
        write_value(0, 7, 35);

        launch_and_check(
            0, 4, 32'h23190F05
        );

        // -----------------------------------------
        // SUMMARY
        // -----------------------------------------

        $display("");
        $display("======================================");
        $display("DAY 27 INTEGRATION RESULTS");
        $display("======================================");

        if (errors == 0) begin

            $display("ALL DAY 27 TESTS PASSED");

        end else begin

            $display("FAILED TESTS: %0d", errors);

            $fatal(1);

        end

        $finish;

    end

endmodule