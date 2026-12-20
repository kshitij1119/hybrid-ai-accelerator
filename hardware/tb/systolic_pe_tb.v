`timescale 1ns/1ps

module systolic_pe_tb;

    reg clk;
    reg rst;

    reg weight_load;
    reg weight_commit;
    reg signed [7:0] weight_in;

    reg signed [7:0] activation_in;
    reg signed [31:0] psum_in;
    reg valid_in;

    wire signed [31:0] psum_out;
    wire valid_out;

    wire signed [7:0] weight_active;
    wire signed [7:0] weight_shadow;

    systolic_pe dut (
        .clk(clk),
        .rst(rst),

        .weight_load(weight_load),
        .weight_commit(weight_commit),
        .weight_in(weight_in),

        .activation_in(activation_in),
        .psum_in(psum_in),
        .valid_in(valid_in),

        .psum_out(psum_out),
        .valid_out(valid_out),

        .weight_active(weight_active),
        .weight_shadow(weight_shadow)
    );

    always #5 clk = ~clk;

    task check_output;
        input signed [31:0] expected;
        begin
            if (psum_out !== expected || valid_out !== 1'b1) begin
                $display("FAIL: Expected %0d, Got %0d, Valid=%b",
                         expected, psum_out, valid_out);
                $fatal(1);
            end
            else begin
                $display("PASS: PSUM = %0d", psum_out);
            end
        end
    endtask

    initial begin

        clk = 0;
        rst = 1;

        weight_load = 0;
        weight_commit = 0;
        weight_in = 0;

        activation_in = 0;
        psum_in = 0;
        valid_in = 0;

        // RESET
        @(posedge clk);
        #1;

        if (psum_out !== 0 || valid_out !== 0)
            $fatal(1, "RESET FAILED");

        $display("RESET: PASS");

        // RELEASE RESET
        @(negedge clk);
        rst = 0;

        // LOAD SHADOW WEIGHT = 3
        weight_load = 1;
        weight_in = 3;

        @(posedge clk);
        #1;

        if (weight_shadow !== 3 || weight_active !== 0)
            $fatal(1, "SHADOW LOAD FAILED");

        $display("SHADOW LOAD: PASS");

        // COMMIT WEIGHT
        @(negedge clk);
        weight_load = 0;
        weight_commit = 1;

        @(posedge clk);
        #1;

        if (weight_active !== 3)
            $fatal(1, "WEIGHT COMMIT FAILED");

        $display("WEIGHT COMMIT: PASS");

        // TEST 1: 12 * 3 + 100 = 136
        @(negedge clk);
        weight_commit = 0;
        activation_in = 12;
        psum_in = 100;
        valid_in = 1;

        @(posedge clk);
        #1;

        check_output(136);

        // TEST 2: -7 * 3 + 136 = 115
        @(negedge clk);
        activation_in = -7;
        psum_in = 136;

        @(posedge clk);
        #1;

        check_output(115);

        // TEST 3: CHANGE WEIGHT TO -2
        @(negedge clk);
        valid_in = 0;
        weight_load = 1;
        weight_in = -2;

        @(posedge clk);
        #1;

        if (weight_shadow !== -2 || weight_active !== 3)
            $fatal(1, "WEIGHT ISOLATION FAILED");

        $display("WEIGHT ISOLATION: PASS");

        @(negedge clk);
        weight_load = 0;
        weight_commit = 1;

        @(posedge clk);
        #1;

        if (weight_active !== -2)
            $fatal(1, "SECOND COMMIT FAILED");

        $display("SECOND COMMIT: PASS");

        // TEST 4: 25 * -2 + 10 = -40
        @(negedge clk);
        weight_commit = 0;
        activation_in = 25;
        psum_in = 10;
        valid_in = 1;

        @(posedge clk);
        #1;

        check_output(-40);

        // TEST 5: -128 * -128 = 16384
        @(negedge clk);
        activation_in = -128;
        psum_in = 0;

        // -128 is the activation; weight is still -2.
        // Expected: 256, not 16384.
        @(posedge clk);
        #1;

        check_output(256);

        // INVALID INPUT: OUTPUT MUST HOLD
        @(negedge clk);
        valid_in = 0;
        activation_in = 50;
        psum_in = 999;

        @(posedge clk);
        #1;

        if (psum_out !== 256 || valid_out !== 0)
            $fatal(1, "INVALID CYCLE HOLD FAILED");

        $display("INVALID CYCLE HOLD: PASS");

        // RESET AGAIN
        @(negedge clk);
        rst = 1;

        @(posedge clk);
        #1;

        if (psum_out !== 0 || valid_out !== 0 ||
            weight_active !== 0 || weight_shadow !== 0)
            $fatal(1, "FINAL RESET FAILED");

        $display("FINAL RESET: PASS");

        $display("--------------------------------");
        $display("ALL SYSTOLIC PE TESTS PASSED");
        $display("--------------------------------");

        $finish;

    end

endmodule