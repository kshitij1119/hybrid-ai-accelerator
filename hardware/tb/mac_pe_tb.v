`timescale 1ns/1ps

module mac_pe_tb;

    reg clk;
    reg rst;

    reg acc_clear;
    reg bias_load;

    reg weight_load;
    reg weight_commit;

    reg mac_en;

    reg signed [7:0] activation;
    reg signed [7:0] weight_in;

    reg signed [31:0] bias;

    wire signed [7:0] weight_active;
    wire signed [7:0] weight_shadow;

    wire signed [31:0] accumulator;
    wire valid_out;

    // DUT
    mac_pe dut (

        .clk(clk),
        .rst(rst),

        .acc_clear(acc_clear),
        .bias_load(bias_load),

        .weight_load(weight_load),
        .weight_commit(weight_commit),

        .mac_en(mac_en),

        .activation(activation),
        .weight_in(weight_in),
        .bias(bias),

        .weight_active(weight_active),
        .weight_shadow(weight_shadow),

        .accumulator(accumulator),
        .valid_out(valid_out)

    );

    // Clock: 10 ns
    always #5 clk = ~clk;

    initial begin

        clk = 0;
        rst = 1;

        acc_clear = 0;
        bias_load = 0;

        weight_load = 0;
        weight_commit = 0;

        mac_en = 0;

        activation = 0;
        weight_in = 0;
        bias = 0;

        // RESET
        @(posedge clk);
        #1;

        if (accumulator !== 0 ||
            weight_active !== 0 ||
            weight_shadow !== 0)
            $fatal(1, "RESET FAILED");

        $display("RESET: PASS");

        // LOAD BIAS = 100
        @(negedge clk);

        rst = 0;
        bias_load = 1;
        bias = 100;

        @(posedge clk);
        #1;

        if (accumulator !== 100)
            $fatal(1, "BIAS LOAD FAILED");

        $display("BIAS LOAD: PASS");

        // LOAD SHADOW WEIGHT = 3
        @(negedge clk);

        bias_load = 0;
        weight_load = 1;
        weight_in = 3;

        @(posedge clk);
        #1;

        if (weight_shadow !== 3)
            $fatal(1, "SHADOW LOAD FAILED");

        if (weight_active !== 0)
            $fatal(1, "ACTIVE WEIGHT CHANGED DURING LOAD");

        $display("SHADOW WEIGHT LOAD: PASS");

        // COMMIT WEIGHT
        @(negedge clk);

        weight_load = 0;
        weight_commit = 1;

        @(posedge clk);
        #1;

        if (weight_active !== 3)
            $fatal(1, "WEIGHT COMMIT FAILED");

        $display("WEIGHT COMMIT: PASS");

        // MAC 1: 12 * 3 + 100 = 136
        @(negedge clk);

        weight_commit = 0;
        mac_en = 1;
        activation = 12;

        @(posedge clk);
        #1;

        if (accumulator !== 136)
            $fatal(1, "MAC 1 FAILED");

        $display("MAC 1: PASS | ACC = %0d", accumulator);

        // MAC 2: -7 * 3
        @(negedge clk);

        activation = -7;

        @(posedge clk);
        #1;

        if (accumulator !== 115)
            $fatal(1, "MAC 2 FAILED");

        $display("MAC 2: PASS | ACC = %0d", accumulator);

        // Load next weight = 5
        @(negedge clk);

        mac_en = 0;
        weight_load = 1;
        weight_in = 5;

        @(posedge clk);
        #1;

        if (weight_shadow !== 5 || weight_active !== 3)
            $fatal(1, "SHADOW ISOLATION FAILED");

        $display("SHADOW/ACTIVE ISOLATION: PASS");

        // Commit next weight
        @(negedge clk);

        weight_load = 0;
        weight_commit = 1;

        @(posedge clk);
        #1;

        if (weight_active !== 5)
            $fatal(1, "SECOND COMMIT FAILED");

        $display("SECOND WEIGHT COMMIT: PASS");

        // MAC 3: 25 * -2 is tested separately below.
        // First load -2.
        @(negedge clk);

        weight_commit = 0;
        weight_load = 1;
        weight_in = -2;

        @(posedge clk);
        #1;

        @(negedge clk);

        weight_load = 0;
        weight_commit = 1;

        @(posedge clk);
        #1;

        if (weight_active !== -2)
            $fatal(1, "NEGATIVE WEIGHT COMMIT FAILED");

        // MAC 3: 25 * -2
        @(negedge clk);

        weight_commit = 0;
        mac_en = 1;
        activation = 25;

        @(posedge clk);
        #1;

        if (accumulator !== 65)
            $fatal(1, "MAC 3 FAILED");

        $display("MAC 3: PASS | ACC = %0d", accumulator);

        // Load weight 4
        @(negedge clk);

        mac_en = 0;
        weight_load = 1;
        weight_in = 4;

        @(posedge clk);
        #1;

        @(negedge clk);

        weight_load = 0;
        weight_commit = 1;

        @(posedge clk);
        #1;

        // MAC 4: -16 * 4
        @(negedge clk);

        weight_commit = 0;
        mac_en = 1;
        activation = -16;

        @(posedge clk);
        #1;

        if (accumulator !== 1)
            $fatal(1, "MAC 4 FAILED");

        $display("MAC 4: PASS | ACC = %0d", accumulator);

        // Final result should be 1:
        // 100 + 36 - 21 - 50 - 64 = 1

        // ACCUMULATOR CLEAR
        @(negedge clk);

        mac_en = 0;
        acc_clear = 1;

        @(posedge clk);
        #1;

        if (accumulator !== 0)
            $fatal(1, "ACCUMULATOR CLEAR FAILED");

        $display("ACCUMULATOR CLEAR: PASS");

        $display("--------------------------------");
        $display("ALL DAY 14 MAC PE TESTS PASSED");
        $display("--------------------------------");

        $finish;

    end

endmodule