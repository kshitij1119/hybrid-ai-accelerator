`timescale 1ns/1ps

module systolic_array_accum_tb;

    reg clk;
    reg rst;

    reg weight_load;
    reg weight_commit;
    reg [127:0] weights_in;

    reg [31:0] activation_in;
    reg [127:0] psum_seed;
    reg input_valid;

    wire [127:0] outputs;
    wire output_valid;

    wire [127:0] weights_active_debug;
    wire [127:0] weights_shadow_debug;

    integer timeout;

    systolic_array_accum dut (
        .clk(clk),
        .rst(rst),

        .weight_load(weight_load),
        .weight_commit(weight_commit),
        .weights_in(weights_in),

        .activation_in(activation_in),
        .psum_seed(psum_seed),
        .input_valid(input_valid),

        .outputs(outputs),
        .output_valid(output_valid),

        .weights_active_debug(weights_active_debug),
        .weights_shadow_debug(weights_shadow_debug)
    );

    always #5 clk = ~clk;

    task load_weights;
        input [127:0] w;
        begin
            @(negedge clk);
            weights_in = w;
            weight_load = 1;

            @(negedge clk);
            weight_load = 0;
            weight_commit = 1;

            @(negedge clk);
            weight_commit = 0;
        end
    endtask

    task run_case;
        input [31:0] activation;
        input [127:0] seed;
        input [127:0] expected;

        begin
            @(negedge clk);

            activation_in = activation;
            psum_seed = seed;
            input_valid = 1;

            @(negedge clk);
            input_valid = 0;

            timeout = 0;

            while ((output_valid !== 1'b1) && timeout < 10) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 10) begin
                $display("FAIL: Output timeout");
                $fatal;
            end

            if (outputs !== expected) begin
                $display("FAIL: Accumulation mismatch");
                $display("Activation: %h", activation);
                $display("Seed:       %h", seed);
                $display("Expected:   %h", expected);
                $display("Actual:     %h", outputs);
                $fatal;
            end

            $display("PASS: Activation=%h Result=%h",
                     activation, outputs);

            @(negedge clk);
        end
    endtask

    initial begin

        clk = 0;
        rst = 1;

        weight_load = 0;
        weight_commit = 0;
        weights_in = 0;

        activation_in = 0;
        psum_seed = 0;
        input_valid = 0;

        repeat (3) @(negedge clk);
        rst = 0;

        // ------------------------------------
        // TEST 1: Zero seed, all weights +1
        // Activations: 1, 2, 3, 4
        // Result: 10 per output
        // ------------------------------------

        load_weights({16{8'h01}});

        run_case(
            32'h04030201,
            128'd0,
            {
                32'd10,
                32'd10,
                32'd10,
                32'd10
            }
        );

        // ------------------------------------
        // TEST 2: Nonzero seeds, all weights +1
        // Partial sum = 10
        // ------------------------------------

        run_case(
            32'h04030201,
            {
                32'd40,
                32'd30,
                32'd20,
                32'd10
            },
            {
                32'd50,
                32'd40,
                32'd30,
                32'd20
            }
        );

        // ------------------------------------
        // TEST 3: Negative weights (-2)
        // Activations: -1, 2, -3, 4
        // Partial sum = -4
        // ------------------------------------

        load_weights({16{8'hFE}});

        run_case(
            32'h04FD02FF,
            {
                32'd0,
                -32'sd5,
                -32'sd100,
                32'd100
            },
            {
                -32'sd4,
                -32'sd9,
                -32'sd104,
                32'd96
            }
        );

        // ------------------------------------
        // TEST 4: INT8 boundary values
        // All weights = +127
        // Activations = -128, 127, -128, 127
        // Partial sum = -254
        // ------------------------------------

        load_weights({16{8'h7F}});

        run_case(
            32'h7F807F80,
            {
                32'd100,
                -32'sd1,
                32'd1,
                32'd0
            },
            {
                -32'sd154,
                -32'sd255,
                -32'sd253,
                -32'sd254
            }
        );

        $display("--------------------------------");
        $display("ALL ACCUMULATION TESTS PASSED");
        $display("--------------------------------");

        $finish;

    end

endmodule