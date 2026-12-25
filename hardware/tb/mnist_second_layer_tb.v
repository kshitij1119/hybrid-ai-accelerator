
`timescale 1ns/1ps

module mnist_second_layer_tb;

    reg clk = 0;
    reg rst = 1;

    reg start = 0;
    reg acc_bank = 0;
    reg [3:0] acc_base_addr = 0;
    reg [7:0] k_tiles_total = 16;

    reg tile_valid = 0;
    wire tile_ready;
    reg [127:0] tile_weights = 0;
    reg [31:0] tile_activation = 0;

    reg [127:0] bias_in = 0;
    reg [127:0] multiplier_in = 0;
    reg [23:0] shift_in = 0;
    reg [3:0] relu_enable = 0;

    wire busy;
    wire done;
    wire result_valid;
    wire error;

    wire [127:0] accumulator_results;
    wire [31:0] simd_results;

    reg [31:0] expected_acc [0:3];
    reg [31:0] activation_mem [0:15];
    reg [127:0] weight_mem [0:15];

    reg [127:0] bias_mem [0:0];
    reg [127:0] multiplier_mem [0:0];
    reg [23:0] shift_mem [0:0];
    reg [31:0] expected_output_mem [0:0];

    reg [31:0] expected_output;

    integer tile;
    integer lane;
    integer passed;
    integer failed;

    reg [8*256-1:0] filename;

    accelerator_streaming_simd_top dut (
        .clk(clk),
        .rst(rst),

        .start(start),
        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .tile_valid(tile_valid),
        .tile_ready(tile_ready),
        .tile_weights(tile_weights),
        .tile_activation(tile_activation),

        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),

        .busy(busy),
        .done(done),
        .result_valid(result_valid),
        .error(error),

        .accumulator_results(accumulator_results),
        .simd_results(simd_results)
    );

    always #5 clk = ~clk;


    // Load all vectors for one output group.
    task load_group_files;
        input integer group_number;
        begin

            $sformat(filename,
                "hardware/test_vectors/mnist_second_layer/group_%0d_activations.hex",
                group_number);
            $readmemh(filename, activation_mem);

            $sformat(filename,
                "hardware/test_vectors/mnist_second_layer/group_%0d_weights.hex",
                group_number);
            $readmemh(filename, weight_mem);

            $sformat(filename,
                "hardware/test_vectors/mnist_second_layer/group_%0d_expected_acc.hex",
                group_number);
            $readmemh(filename, expected_acc);

            $sformat(filename,
                "hardware/test_vectors/mnist_second_layer/group_%0d_bias.hex",
                group_number);
            $readmemh(filename, bias_mem);
            bias_in = bias_mem[0];

            $sformat(filename,
                "hardware/test_vectors/mnist_second_layer/group_%0d_multiplier.hex",
                group_number);
            $readmemh(filename, multiplier_mem);
            multiplier_in = multiplier_mem[0];

            $sformat(filename,
                "hardware/test_vectors/mnist_second_layer/group_%0d_shift.hex",
                group_number);
            $readmemh(filename, shift_mem);
            shift_in = shift_mem[0];

            $sformat(filename,
                "hardware/test_vectors/mnist_second_layer/group_%0d_expected_output.hex",
                group_number);
            $readmemh(filename, expected_output_mem);
            expected_output = expected_output_mem[0];

            // Check that the input vectors were loaded.
            if ((^activation_mem[0] === 1'bx) ||
                (^weight_mem[0] === 1'bx) ||
                (^expected_acc[0] === 1'bx) ||
                (^bias_in === 1'bx) ||
                (^multiplier_in === 1'bx) ||
                (^shift_in === 1'bx) ||
                (^expected_output === 1'bx)) begin

                $display("FATAL: Vector loading failed for group %0d",
                         group_number);
                $finish;
            end

            $display("PASS: Group %0d vectors loaded", group_number);

        end
    endtask


    task run_group;
        input integer group_number;
        begin

            $display("");
            $display("----------------------------------------");
            $display("SECOND LAYER OUTPUT GROUP %0d", group_number);
            $display("----------------------------------------");

            load_group_files(group_number);

            acc_base_addr = group_number * 4;
            k_tiles_total = 16;
            relu_enable = 0;

            // Start job.
            @(negedge clk);
            start = 1;

            @(negedge clk);
            start = 0;

            // Submit all 16 K tiles.
            for (tile = 0; tile < 16; tile = tile + 1) begin

                wait(tile_ready);

                @(negedge clk);
                tile_activation = activation_mem[tile];
                tile_weights = weight_mem[tile];
                tile_valid = 1;

                @(negedge clk);
                tile_valid = 0;

            end

            // Wait for job completion.
            wait(done);
            #1;

            $display("DEBUG accumulator = %h", accumulator_results);
            $display("DEBUG SIMD        = %h", simd_results);

            if (error) begin
                $display("FAIL: Hardware error in group %0d",
                         group_number);
                failed = failed + 1;
            end
            else begin
                $display("PASS: Group %0d completed", group_number);
                passed = passed + 1;
            end

            // Check raw INT32 accumulators.
            for (lane = 0; lane < 4; lane = lane + 1) begin

                if ((^accumulator_results[lane*32 +: 32] === 1'bx) ||
                    (^expected_acc[lane] === 1'bx) ||
                    (accumulator_results[lane*32 +: 32]
                        !== expected_acc[lane])) begin

                    $display(
                        "FAIL: Group %0d lane %0d accumulator expected=%h actual=%h",
                        group_number,
                        lane,
                        expected_acc[lane],
                        accumulator_results[lane*32 +: 32]
                    );

                    failed = failed + 1;
                end
                else begin

                    $display(
                        "PASS: Group %0d lane %0d accumulator = %0d",
                        group_number,
                        lane,
                        $signed(accumulator_results[lane*32 +: 32])
                    );

                    passed = passed + 1;
                end

            end

            // Check SIMD output.
            if ((^simd_results === 1'bx) ||
                (simd_results !== expected_output)) begin

                $display(
                    "FAIL: Group %0d SIMD expected=%h actual=%h",
                    group_number,
                    expected_output,
                    simd_results
                );

                failed = failed + 1;
            end
            else begin

                $display(
                    "PASS: Group %0d SIMD output = %h",
                    group_number,
                    simd_results
                );

                passed = passed + 1;
            end

        end
    endtask


    initial begin

        passed = 0;
        failed = 0;

        $display("========================================");
        $display("SECOND-LAYER MNIST HARDWARE TEST");
        $display("========================================");

        repeat (5) @(negedge clk);
        rst = 0;

        run_group(0);
        run_group(1);
        run_group(2);

        $display("");
        $display("========================================");
        $display("SECOND-LAYER TEST SUMMARY");
        $display("========================================");

        $display("Checks passed: %0d", passed);
        $display("Checks failed: %0d", failed);

        if (failed == 0)
            $display("RESULT: SECOND LAYER VERIFIED");
        else
            $display("RESULT: SECOND LAYER FAILED");

        $display("========================================");

        #20;
        $finish;

    end


    initial begin
        #2000000;
        $display("FATAL: Simulation timeout");
        $finish;
    end

endmodule