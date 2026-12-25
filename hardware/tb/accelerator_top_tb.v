`timescale 1ns/1ps

module accelerator_top_tb;

    reg clk;
    reg rst;

    reg act_wr_en;
    reg act_wr_bank;
    reg [1:0] act_wr_addr;
    reg [31:0] act_wr_data;

    reg weight_wr_en;
    reg weight_wr_bank;
    reg [1:0] weight_wr_addr;
    reg [31:0] weight_wr_data;

    reg start;
    reg act_bank;
    reg weight_bank;
    reg [1:0] act_addr;

    reg acc_bank;
    reg [3:0] acc_base_addr;

    reg [127:0] bias_in;
    reg [127:0] multiplier_in;
    reg [23:0] shift_in;
    reg [3:0] relu_enable;

    reg acc_rd_en;
    reg acc_rd_bank;
    reg [3:0] acc_rd_addr;

    wire signed [31:0] acc_rd_data;
    wire acc_rd_valid;

    wire busy;
    wire done;
    wire error;

    wire [127:0] accumulator_results;
    wire [31:0] simd_results;
    wire [127:0] weights_active_debug;

    accelerator_top dut (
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
        .act_bank(act_bank),
        .weight_bank(weight_bank),
        .act_addr(act_addr),

        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),

        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),

        .acc_rd_en(acc_rd_en),
        .acc_rd_bank(acc_rd_bank),
        .acc_rd_addr(acc_rd_addr),
        .acc_rd_data(acc_rd_data),
        .acc_rd_valid(acc_rd_valid),

        .busy(busy),
        .done(done),
        .error(error),

        .accumulator_results(accumulator_results),
        .simd_results(simd_results),
        .weights_active_debug(weights_active_debug)
    );

    always #5 clk = ~clk;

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

    task write_weight;
        input [1:0] addr;
        input [31:0] data;
        begin
            @(negedge clk);
            weight_wr_en = 1;
            weight_wr_addr = addr;
            weight_wr_data = data;

            @(negedge clk);
            weight_wr_en = 0;
        end
    endtask

    integer timeout;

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
        act_bank = 0;
        weight_bank = 0;
        act_addr = 0;

        acc_bank = 0;
        acc_base_addr = 0;

        bias_in = 0;

        // Multiplier = 1, shift = 0.
        multiplier_in = {
            32'd1, 32'd1, 32'd1, 32'd1
        };

        shift_in = 0;
        relu_enable = 0;

        acc_rd_en = 0;
        acc_rd_bank = 0;
        acc_rd_addr = 0;

        repeat (4) @(negedge clk);
        rst = 0;

        // ----------------------------------------
        // Four activation bytes: 1, 2, 3, 4
        // ----------------------------------------

        write_activation(0, 32'h04030201);

        // ----------------------------------------
        // All 16 weights = 1
        // ----------------------------------------

        write_weight(0, 32'h01010101);
        write_weight(1, 32'h01010101);
        write_weight(2, 32'h01010101);
        write_weight(3, 32'h01010101);

        // ----------------------------------------
        // Start computation
        // ----------------------------------------

        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        // ----------------------------------------
        // Wait for completion
        // ----------------------------------------

        timeout = 0;

        while (!done && timeout < 100) begin
            @(negedge clk);
            timeout = timeout + 1;
        end

        if (!done) begin
            $display("FAIL: Timeout");
            $finish;
        end

        if (error) begin
            $display("FAIL: Controller error");
            $finish;
        end

        // Each column should calculate:
        // 1*1 + 2*1 + 3*1 + 4*1 = 10

        if (accumulator_results !== {
            32'd10, 32'd10, 32'd10, 32'd10
        }) begin

            $display("FAIL: Incorrect systolic results");
            $display("Actual: %h", accumulator_results);
            $finish;

        end

        if (simd_results !== 32'h0A0A0A0A) begin

            $display("FAIL: SIMD output mismatch");
            $display("Actual: %h", simd_results);
            $finish;

        end

        $display("--------------------------------");
        $display("PASS: Accelerator tile execution");
        $display("PASS: Four systolic outputs");
        $display("PASS: SIMD processing");
        $display("Accumulator: %h", accumulator_results);
        $display("SIMD output: %h", simd_results);
        $display("--------------------------------");

        $finish;

    end

endmodule
